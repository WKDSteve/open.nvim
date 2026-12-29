---@module 'open.util'
---@brief Shared low-level utilities for open.nvim.
---@description
--- Provides:
---   run_detached        — spawn a detached process (vim.system or jobstart fallback)
---   url_encode          — percent-encode a string for URL usage
---   find_exec           — return the first executable found from a candidate list
---   cmd_escape_unquoted — shield a cmd.exe argument from its unquoted-context
---                         special characters (see function doc)

local M = {}

-- ---------------------------------------------------------------------------
-- Target path
-- ---------------------------------------------------------------------------

---The path a handler works on: the one the context found on disk, else the text with `~` and variables expanded.
---A text that names a file (a buffer, the cwd, a resolved `path=`) is that name already.
---
---expand_path, not vim.fn.expand: the text is a visual selection, <cWORD>, or the verbatim `:Open` scope argument,
---and vim.fn.expand() runs a backtick span through &shell as command substitution besides treating
---`%`/`#`/`<cfile>` as Vim specials (SEC-34).
---@param ctx OpenNvim.Context
---@return string
function M.target_path(ctx)
  if ctx.path or ctx.names_file then return ctx.path or ctx.text end
  return require("lib.nvim.cross.fs.expand_path")(ctx.text)
end

---The path a context names when nothing is there: no URI of any scheme (`mailto:`, `ssh:`; one letter is a drive),
---not found by the context and not on disk. nil otherwise. explorer.exe, which the system opener is on Windows,
---answers such a path with an unrelated folder window.
---@param ctx OpenNvim.Context
---@return string|nil
function M.missing_path(ctx)
  if ctx.is_url or ctx.path then return nil end
  if ctx.text:match("^%a[%w+.-]+:") or ctx.text:match("^www%.") then return nil end
  local path = M.target_path(ctx)
  if vim.uv.fs_lstat(path) then return nil end
  return path
end

---Whether lib.nvim asks about a `file:` address. One that does not opens it without a word.
---@return boolean
function M.can_ask()
  return type(require("lib.nvim.uri").as_file) == "function"
end

---A web or mail address, which is opened without a word: `http://`, `https://`, `mailto:`, and `www.` with nothing
---but a host in front of the first `/`.
---@param text string
---@return boolean
local function is_web(text)
  local lower = text:lower()
  if lower:find("^https?://") or lower:find("^mailto:") then return true end
  if lower:find("\\", 1, true) then return false end
  -- `..` as a step of its own only: "v1...v2" is a name like any other
  for _, step in ipairs({ "/%.%.$", "/%.%.[/?#]" }) do
    if lower:find(step) then return false end
  end
  -- a `:` after the host starts a port; "www.a:b@host" would be a user name in front of another host
  for _, tail in ipairs({ "$", "[/?#]", ":%d+$", ":%d+[/?#]" }) do
    if lower:find("^www%.[%w._-]+" .. tail) then return true end
  end
  return false
end

---An address of any scheme as it is written in a document: `ssh://host`, `postgres://…`, `mailto:`. It goes to the
---browser or the system as it stands, and is never a search.
---@param text string
---@return boolean
function M.is_link(text)
  return text:find("^%a[%w+.-]+://%S") ~= nil or text:lower():find("^mailto:%S") ~= nil
end

---`text` as it may be shown in a message: the user name and password of an address become `***`. What differs from
---`text` holds such a thing.
---@param text string
---@return string
function M.redact(text)
  -- `scheme://user:pass@host`, a `/` in the password included, and `scheme://token@host`
  local shown = text:gsub("(://)([^%s/@]*:)([^%s]-@)", function(scheme, _, rest)
    -- `host:8080/@scope` is a port and a path: nothing to hide
    if rest:find("^%d+/") then return nil end
    return scheme .. "***@"
  end)
  shown = shown:gsub("(://)[^/%s?#]+@", "%1***@")
  -- `user:pass@host.tld`, written without a scheme
  shown = shown:gsub(
    "([^%s:/@\"'=]+)(:[^%s/@]+@)([%w%-]+%.[%w%.%-]*%a%a)",
    function(user, secret, host)
      if user:lower() == "mailto" then return user .. secret .. host end
      return "***@" .. host
    end
  )
  return shown
end

---Whether the system would route `text` by a scheme (`shell:`, `url:`, `ftp:`; one letter is a drive) or as a `www.`
---address. Blanks and quotes in front of it change nothing about that.
---@param text string
---@return boolean
local function is_address(text)
  local bare = text:gsub("^[%s%c\"'<]+", ""):lower()
  return bare:find("^%a[%w+.-]+:") ~= nil or bare:find("^www%.") ~= nil
end

---Ask before the system gets an address nobody here can judge: what runs for `shell:` or `ms-settings:` is its own
---decision. For what lib.nvim's `ask_program` does not ask about: all of them with a lib.nvim that passes them through
---(`asks_schemes`), and one with a blank or a quote in front.
---@param address string
---@param open fun(): boolean|nil
---@param warn fun(message: string)
---@return boolean|nil ok  nil while the question is open; false when nobody can be asked
local function ask_address(address, open, warn)
  local shown = vim.fn.strtrans(address)
  if #vim.api.nvim_list_uis() == 0 then
    warn("not opened, nobody can be asked: " .. shown)
    return false
  end
  require("lib.nvim.ui.dialog").yesno(
    ("The system decides what opens this address, and it may start a program:\n%s\nOpen it?"):format(
      shown
    ),
    "open",
    function(answer)
      if answer then open() end
    end,
    { unprompted = true, kind = "warn", title = "Address" }
  )
  return nil
end

---Call `open`, after the questions about what `ctx` names: is it on another computer, and is it a program the system
---would run. A web or mail address is not asked about. A `file:` address and a path are judged by lib.nvim's
---`ask_program`, as is a file on disk that the text of a buffer names. Every other address (`url:`, `shell:`, `ftp:`,
---...) is asked about too, by lib.nvim where it can, else here.
---@param ctx OpenNvim.Context
---@param open fun(): boolean|nil  nil: it has a question of its own open
---@param computer_only boolean|nil  A browser gets it, which shows a file and runs none
---@return boolean|nil ok  what `open` returned; nil while a question is open; false when it is not opened
function M.ask(ctx, open, computer_only)
  local warn = require("lib.nvim.notify").create("[open]").warn
  local ask_program = require("lib.nvim.fs.open.ask_program")
  if ctx.path then
    if not ctx.from_buffer then return open() end
    return ask_program(ctx.path, open, warn)
  end
  if is_web(ctx.text) then return open() end
  local is_program = require("lib.nvim.fs.open.is_program")
  local why = is_program.link(ctx.text)
  if not M.can_ask() then
    if why then
      warn(
        ("not opened, the link %s, and lib.nvim is too old to ask about it: %s"):format(
          why,
          ctx.text
        )
      )
      return false
    end
    if ctx.text:lower():find("^file:") then return open() end
  end
  if why == "contains a control character" then
    warn("not opened, the link contains a control character: " .. vim.fn.strtrans(ctx.text))
    return false
  end
  local file = M.can_ask() and require("lib.nvim.uri").as_file(ctx.text)
  -- `..` behind a `#` or `?`: lib.nvim looks at the text as a path, where Windows drops what stands before the
  -- `..`, and sees another file than the one the address names
  local masked = file and ctx.text:find("[#?].*%.%.") ~= nil
  -- a browser that is started itself shows what it gets
  if (not file or masked) and not computer_only and is_address(ctx.text) then
    -- lib.nvim does not ask again when the caller just has (gopath.nvim)
    local at_start = ctx.text:find("^%a[%w+.-]+:") or ctx.text:find("^www%.")
    if is_program.asks_schemes and at_start and not file then
      return ask_program(ctx.text, open, warn, { host_asked = ctx.host_asked })
    end
    return ask_address(ctx.text, open, warn)
  end
  return ask_program(
    ctx.text,
    open,
    warn,
    { computer_only = computer_only, host_asked = ctx.host_asked }
  )
end

-- ---------------------------------------------------------------------------
-- Process spawning
-- ---------------------------------------------------------------------------

---Spawn a detached process. The parent Neovim session does not wait for it.
---Low-level: reports failure via the second return value instead of
---notifying directly — callers decide whether/how to surface it to the user.
---@param cmd   string[]  Argument vector; first element is the executable.
---@param label string    Human-readable name used in error messages.
---@return boolean success
---@return string|nil err
function M.run_detached(cmd, label)
  if type(cmd) ~= "table" or #cmd == 0 then
    return false, "run_detached: invalid cmd for '" .. label .. "'"
  end

  -- Delegates the Windows/WSL-jobstart vs vim.system(detach) vs
  -- Neovim<0.10-jobstart fallback chain to lib.nvim.cross.run.run_detached
  -- (this module's own version was upstreamed into it).
  local ok, err = require("lib.nvim.cross.run").run_detached(cmd)
  if not ok then return false, "Failed to launch '" .. label .. "': " .. tostring(err) end
  return true
end

-- ---------------------------------------------------------------------------
-- URL encoding
-- ---------------------------------------------------------------------------

---Percent-encode a string so it is safe for use in a URL query.
---@param s string  Raw text
---@return string   URL-encoded text
function M.url_encode(s)
  s = tostring(s)
  s = s:gsub("([^%w%-%.%_%~ ])", function(c)
    return string.format("%%%02X", string.byte(c))
  end)
  local encoded = s:gsub(" ", "+")
  return encoded
end

-- ---------------------------------------------------------------------------
-- Executable resolution
-- ---------------------------------------------------------------------------

---Return the first executable name from the candidate list, or nil.
---@param candidates string[]
---@return string|nil
function M.find_exec(candidates)
  for _, name in ipairs(candidates) do
    if vim.fn.executable(name) == 1 then return name end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Programs of Windows
-- ---------------------------------------------------------------------------

-- Windows looks for a bare program name in the current folder first: a cloned project could bring its own
-- `rundll32.exe` or `git.exe` and have it started.

---The absolute folders of the search path, in its order.
---@return string[]
local function path_folders()
  local dirs = {}
  for dir in (vim.env.PATH or ""):gmatch("[^;]+") do
    dir = dir:gsub('"', "")
    if dir:find("^%a:[/\\]") or dir:find("^[/\\][/\\]") then dirs[#dirs + 1] = dir end
  end
  return dirs
end

---@return string|nil
local function system32()
  local root = vim.env.SystemRoot or vim.env.windir
  return root and (root .. "\\System32") or nil
end

---The full path of the first of `files` that a folder of `dirs` holds.
---@param dirs string[]
---@param files string[]
---@return string|nil
local function first_file(dirs, files)
  for _, dir in ipairs(dirs) do
    for _, file in ipairs(files) do
      local full = dir:gsub("[/\\]+$", "") .. "\\" .. file
      -- lstat: the alias of a store program is a link that stat cannot follow
      local stat = vim.uv.fs_lstat(full)
      if stat and stat.type ~= "directory" then return full end
    end
  end
  return nil
end

---`%ComSpec%`, when `name` asks for cmd.exe: the last way to it where neither `%SystemRoot%` nor the search path leads.
---@param name string
---@return string|nil
local function comspec(name)
  local bare = name:lower():gsub("%.exe$", "")
  local spec = vim.env.ComSpec or vim.env.COMSPEC
  if bare ~= "cmd" or not spec or not spec:lower():find("[/\\]cmd%.exe$") then return nil end
  if not (spec:find("^%a:[/\\]") or spec:find("^[/\\][/\\]")) then return nil end
  return vim.uv.fs_lstat(spec) and spec or nil
end

---`name` as it may be started. Elsewhere than on Windows it is `name` itself. On Windows it is the full path of the
---program in System32 or in an absolute folder of the search path, nil when there is none.
---@param name string  "rundll32.exe", "git", ...
---@return string|nil
function M.system_program(name)
  if vim.fn.has("win32") == 0 then return name end
  local dirs, system = path_folders(), system32()
  if system then table.insert(dirs, 1, system) end
  return first_file(dirs, { name:find("%.%a+$") and name or (name .. ".exe") }) or comspec(name)
end

---The program of the user that the bare `name` stands for on Windows: the first one in an absolute folder of the
---search path, in its order, else one of System32. Never one of the current folder.
---@param name string  "cmd.exe", "pwsh", ...
---@return string|nil
function M.path_program(name)
  local files = { name }
  if not name:find("%.%a+$") then
    files = {}
    for ext in (vim.env.PATHEXT or ".COM;.EXE;.BAT;.CMD"):gmatch("[^;]+") do
      files[#files + 1] = name .. ext:lower()
    end
  end
  local dirs = path_folders()
  dirs[#dirs + 1] = system32()
  return first_file(dirs, files) or comspec(name)
end

---A file of the current folder that `cmd.exe /C start <name>` would run instead of the installed program.
---@param name string
---@return string|nil file
function M.in_current_folder(name)
  for ext in (vim.env.PATHEXT or ".COM;.EXE;.BAT;.CMD"):gmatch("[^;]+") do
    local file = name .. ext:lower()
    if vim.uv.fs_lstat(file) then return file end
  end
  return nil
end

---Whether a search found `path` only because it looks in the current folder.
---@param path string
---@return boolean
local function from_current_folder(path)
  if not (path:find("^%a:[/\\]") or path:find("^[/\\]")) then return true end
  local function spelled(dir)
    return (dir:gsub("\\", "/"):gsub("/+$", ""):lower())
  end
  local dir = spelled(vim.fs.dirname((path:gsub("\\", "/"))))
  if dir ~= spelled(vim.fn.getcwd()) then return false end
  for entry in (vim.env.PATH or ""):gmatch("[^;]+") do
    if spelled((entry:gsub('"', ""))) == dir then return false end
  end
  return true
end

-- ---------------------------------------------------------------------------
-- cmd.exe argument safety
-- ---------------------------------------------------------------------------

--- cmd.exe variables that are not in the environment block.
local CMD_DYNAMIC_VARS = {
  CD = true,
  DATE = true,
  TIME = true,
  RANDOM = true,
  ERRORLEVEL = true,
  CMDEXTVERSION = true,
  CMDCMDLINE = true,
  HIGHESTNUMANODENUMBER = true,
}

---@param name string  # text between two `%`, possibly `VAR:~0,5` / `VAR:a=b`
---@return boolean
local function is_cmd_variable(name)
  name = name:match("^([^:]*)")
  if name == "" then return false end
  return CMD_DYNAMIC_VARS[name:upper()] == true or vim.uv.os_getenv(name) ~= nil
end

---`%` cannot be caret-escaped in a cmd.exe command line, so a `%NAME%` would
---be expanded from the environment. Percent-encode every `%` that is not the
---start of a `%XX` escape; a `%XX` is kept too only when the text up to the
---next `%` is not a variable (`%CD%`, `%DATE%`, `%ABCD%` start with hex
---digits, so they would otherwise survive as `%CD%25`).
---@param s string
---@return string
local function neutralise_percent(s)
  local out, i, n = {}, 1, #s
  while i <= n do
    local c = s:sub(i, i)
    if c ~= "%" then
      out[#out + 1] = c
      i = i + 1
    else
      local hex = s:match("^%x%x", i + 1)
      if not hex then
        out[#out + 1] = "%25"
        i = i + 1
      else
        local j = s:find("%", i + 1, true)
        local is_var = j ~= nil and is_cmd_variable(s:sub(i + 1, j - 1))
        out[#out + 1] = (is_var and "%25" or "%") .. hex
        i = i + 3
      end
    end
  end
  return table.concat(out)
end

--- Escape cmd.exe's unquoted-context special characters (`& | < > ^`) with a
--- caret so an argument (typically a URL) survives `cmd.exe /C start ...`.
--- Needed whenever a `cmd.exe /C start` argv is launched via jobstart()/
--- vim.system(): those build the Win32 command line through libuv's own argv
--- quoting, which only wraps an argument in quotes when it contains
--- whitespace. A URL with no spaces but an unescaped `&` (any link with 2+
--- query params, e.g. "...?id=x&y=z") therefore reaches cmd.exe unquoted, and
--- cmd.exe's own tokenizer treats the bare `&` as a command separator —
--- silently truncating the URL at that point (no error, just the wrong page).
---@param s string
---@return string
function M.cmd_escape_unquoted(s)
  -- A `"` would flip cmd.exe into quoted mode, where the carets below are
  -- taken literally and `&` runs a command; it is a plain `%22` in a URL.
  s = s:gsub('"', "%%22")
  s = neutralise_percent(s)
  -- With a space in it the argument is quoted when the command line is built, and a caret is literal in quotes.
  s = s:gsub("[%s%c]", function(c)
    return ("%%%02X"):format(c:byte())
  end)
  return (s:gsub("([&|<>^])", "^%1"))
end

--- Install locations of the named browsers below a Program Files / local
--- app-data root, keyed by the token `cmd.exe /C start` knows them by.
local WIN_BROWSER_PATHS = {
  chrome = { "Google\\Chrome\\Application\\chrome.exe" },
  chromium = { "Chromium\\Application\\chrome.exe" },
  firefox = { "Mozilla Firefox\\firefox.exe" },
  msedge = { "Microsoft\\Edge\\Application\\msedge.exe" },
  brave = { "BraveSoftware\\Brave-Browser\\Application\\brave.exe" },
  opera = { "Programs\\Opera\\opera.exe", "Opera\\opera.exe" },
}

--- Resolve a named browser to its executable on Windows (PATH first, then the
--- default install locations), so it can be launched with the URL as a plain
--- argv element -- no cmd.exe in between that would re-tokenize it or expand
--- `%VAR%` in it.
---@param token string  "chrome"|"chromium"|"firefox"|"msedge"|"brave"|"opera"
---@return string|nil exe  # absolute path, or nil when not found
function M.find_windows_browser(token)
  -- only a real .exe: a .cmd/.bat shim cannot be spawned without a shell
  local on_path = vim.fn.exepath(token)
  if on_path:lower():sub(-4) == ".exe" and not from_current_folder(on_path) then return on_path end

  local rels = WIN_BROWSER_PATHS[token]
  if not rels then return nil end
  for _, var in ipairs({ "ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA" }) do
    local root = vim.uv.os_getenv(var)
    if root and root ~= "" then
      for _, rel in ipairs(rels) do
        local candidate = root .. "\\" .. rel
        if vim.fn.executable(candidate) == 1 then return candidate end
      end
    end
  end
  return nil
end

return M
