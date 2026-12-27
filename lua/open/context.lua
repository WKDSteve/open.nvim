---@module 'open.context'
---@brief Resolves the target text (path or URL) for the :Open command.
---@description
--- Two-stage resolution:
---   1. M.gather()  — collects raw, target-agnostic signals from the current
---      editor state: tree-buffer node, <cfile>, <cWORD>, visual selection,
---      current buffer path.
---   2. M.resolve(arg, target, signals) — turns those signals (plus an optional
---      explicit user override) into the final OpenNvim.Context consumed by
---      every handler.
---
--- Explicit override tokens for `arg`:
---   "%"           → current buffer path
---   "cfile"       → <cfile> text under the cursor
---   "cwd"         → Neovim's current working directory
---   "git"         → nearest Git root (walks up from the cwd for a `.git` marker)
---   "path=<path>" → literal path given after "path="
---   anything else → used verbatim as the resolved text
---
--- Default heuristic (no explicit `arg`):
---   1. Tree-buffer node — wins if the current buffer is a tree buffer: netrw,
---      or any explorer registered at `lib.nvim.explorer` (neo-tree, nvim-tree,
---      oil, filetree.nvim's own tree, whatever a plugin adds there).
---   2. Path-oriented targets (filemanager, split, vsplit, tab):
---      <cfile> if it resolves to an existing path on disk, else buffer path (%).
---   3. All other targets (browser, notepad, …):
---      visual selection, else <cWORD>, else buffer path (%).
---@see open.@types

local M = {}

-- ---------------------------------------------------------------------------
-- Per-invocation cache
-- ---------------------------------------------------------------------------

---@type OpenNvim.Signals|nil
local _cached_signals = nil
local _cache_active = false

---Run `fn()` with `M.gather()` memoized for its duration, so any nested
---`M.resolve()` call that gathers its own signals (i.e. is not given a
---pre-gathered `signals` table) reuses the same read of editor state
---instead of re-reading it.
---@param fn fun()
function M.with_cache(fn)
  local was_active = _cache_active
  _cache_active = true
  local ok, err = pcall(fn)
  if not was_active then
    _cache_active = false
    _cached_signals = nil
  end
  if not ok then error(err, 0) end
end

-- ---------------------------------------------------------------------------
-- Debug logging
-- ---------------------------------------------------------------------------

---Log `msg` to :messages when `setup({ debug = true })` is active.
---@internal
---@param msg string
local function debug_log(msg)
  local ok, cfg = pcall(require, "open.config")
  if ok and cfg.is_debug() then require("lib.nvim.notify").create("[open.context]").info(msg) end
end

-- ---------------------------------------------------------------------------
-- URL heuristic
-- ---------------------------------------------------------------------------

---@internal
---@param text string
---@return boolean
local function looks_like_url(text)
  -- schemes and host names have no case
  local lower = text:sub(1, 8):lower()
  return lower:match("^https?://") ~= nil
    or lower:match("^ftp://") ~= nil
    or lower:match("^file://") ~= nil
    or lower:match("^www%.") ~= nil
end

---`url` up to the first `)` it did not open itself.
---@internal
---@param url string
---@return string
local function up_to_foreign_paren(url)
  local depth = 0
  for at, paren in url:gmatch("()([()])") do
    depth = depth + (paren == "(" and 1 or -1)
    if depth < 0 then return url:sub(1, at - 1) end
  end
  return url
end

---The URL a word wraps in quotes, brackets, a markdown link or `href="…"`, without the punctuation around it. nil for
---any other word, also one that merely contains a URL.
---@internal
---@param word string
---@return string|nil
local function wrapped_url(word)
  local start = word:find("%a[%w+.-]*://") or word:find("www%.")
  local mail = word:lower():find("mailto:", 1, true)
  if mail and (not start or mail < start) then start = mail end
  if not start then return nil end
  local prefix, url = word:sub(1, start - 1), word:sub(start)
  if
    not (prefix:match("^[%(%[{<\"'`*_]*$") or prefix:match("%]%(<?$") or prefix:match("=[\"']$"))
  then
    return nil
  end

  -- a `'` ends the URL only when one opened it: `/wiki/O'Brien`
  url = url:match(prefix:sub(-1) == "'" and "^[^%s\"'<>`]+" or '^[^%s"<>`]+') or ""
  url = up_to_foreign_paren(url)
  local opener = { [")"] = "(", ["]"] = "[", ["}"] = "{" }
  while true do
    local last = url:sub(-1)
    local drop = last:match("^[%.,;:!%?'%(]$") ~= nil
      -- `_` and `*` may end a URL (a video id); emphasis around it opened with the same mark
      or ((last == "_" or last == "*") and prefix:find(last, 1, true) ~= nil)
    local open = opener[last]
    if open then
      local _, opened = url:gsub("%" .. open, "")
      local _, closed = url:gsub("%" .. last, "")
      drop = closed > opened
    end
    if not drop then break end
    url = url:sub(1, -2)
  end
  return (looks_like_url(url) or require("open.util").is_link(url)) and url or nil
end

-- ---------------------------------------------------------------------------
-- Existing-path check
-- ---------------------------------------------------------------------------

---`path` as an absolute path (against the current directory). Not `fnamemodify(":p")`, which reads a leading `~`
---as a home directory.
---@internal
---@param path string
---@return string
local function absolute(path)
  if path:match("^[/\\]") or path:match("^%a:[/\\]") then return path end
  return vim.fn.getcwd() .. "/" .. path
end

---Whether `candidate` is an address that no path is looked for behind. Windows takes `..` out of a name by its text
---alone: "file://host/x.exe#/../../README.md" is there as a file, while the system gets the address.
---@internal
---@param candidate string
---@return boolean
local function is_address(candidate)
  local bare = candidate:gsub("^[%s%c\"'<]+", ""):lower()
  if not bare:find("^%a[%w+.-]+:") then return false end
  return bare:find("^file:") ~= nil
    or bare:find("^url:") ~= nil
    or bare:find("://", 1, true) ~= nil
    or bare:find("..", 1, true) ~= nil
end

---Try to resolve `candidate` to an existing path, absolute: the literal name first (a file may be called
---`$HOME.md`), then with `~` and variables expanded, then relative to the current buffer's directory. A relative name
---that the text of a buffer holds (`from_text`) is looked for in that directory before all of this: it is written from
---where the buffer's file is, and the cwd may hold another file of that name.
---@internal
---@param candidate string|nil
---@param as_is boolean|nil  the name is a finished path (a buffer, the cwd, `path=` once resolved): nothing to expand
---@param unasked boolean|nil  nobody asked for this path: one on another computer is not looked at (`open.foreign`)
---@param from_text boolean|nil  the name stands in the text of the current buffer
---@return string|nil
---@return boolean|nil unchecked  true when a path was left out for that
local function resolve_existing_path(candidate, as_is, unasked, from_text)
  if type(candidate) ~= "string" or candidate == "" then return nil end
  if not as_is and is_address(candidate) then return nil end

  local foreign = unasked and require("open.foreign") or nil
  local own = foreign and foreign.own() or {}
  local unchecked
  -- each spelling is asked about as it is looked at: a variable, or the folder in front, can make another computer of it
  local function there(path)
    if foreign and foreign.elsewhere(path, own) then
      unchecked = true
      return false
    end
    return vim.uv.fs_stat(path) ~= nil
  end

  ---The name in the folder of the current buffer's file, when it is there.
  ---@return string|nil
  local function beside()
    -- `:p` looks at the file, too
    local hidden = foreign and foreign.elsewhere(vim.api.nvim_buf_get_name(0), own)
    local bufdir = hidden and "" or vim.fn.expand("%:p:h")
    if bufdir == "" then return nil end
    local sep = package.config:sub(1, 1)
    local joined = bufdir:gsub("[/\\]$", "") .. sep .. candidate
    if there(joined) then return joined end
    return nil
  end

  local beside_first = from_text and not (candidate:find("^[/\\]") or candidate:find("^%a:"))
  if beside_first then
    local found = beside()
    if found then return found end
  end

  -- lib.nvim.cross.fs.expand_path, not vim.fn.expand(): `candidate` is
  -- buffer/user text (<cfile>, the literal `:Open` scope argument, ...), and
  -- vim.fn.expand() runs a backtick span through &shell as command
  -- substitution besides treating `%`/`#`/`<cfile>` as Vim specials
  -- (SEC-34). expand_path only expands `~` and environment variables.
  if there(candidate) then return absolute(candidate) end
  if not as_is then
    local expanded = require("lib.nvim.cross.fs.expand_path")(candidate)
    if expanded ~= "" and not is_address(expanded) and there(expanded) then
      return absolute(expanded)
    end
  end

  -- not relative, so there is nothing to look for behind a folder
  if unchecked then return nil, true end

  if not beside_first then
    local found = beside()
    if found then return found end
  end

  return nil, unchecked
end

-- ---------------------------------------------------------------------------
-- Git root resolution
-- ---------------------------------------------------------------------------

---Resolve the nearest Git root directory (relative to the cwd), if any.
---@internal
---@return string|nil
local function resolve_git_root()
  -- Pure filesystem walk instead of spawning `git rev-parse --show-toplevel`.
  -- The subprocess blocked the UI thread on every :Open resolution; the walk
  -- only issues stat() calls. `.git` matches both the directory and the gitfile
  -- form used by worktrees and submodules. Not vim.fs.find: it puts a variable's
  -- value in for a directory called `$NAME` and walks up from another one.
  local dir = vim.fn.getcwd():gsub("\\", "/") ---@type string|nil
  while dir do
    if vim.uv.fs_stat((dir:gsub("/$", "")) .. "/.git") then return dir end
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent or nil
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- Tree-buffer node resolution
-- ---------------------------------------------------------------------------

---The entry name on one line of a netrw listing, or nil when the line is not an entry.
---
---Supported: the thin list (`name`) and the long list (`name  size  <date>`). The date is
---`strftime(g:netrw_timefmt)`, so its shape depends on the locale: the C locale gives
---`Wed Jan 01 12:00:00 2026`, glibc en_US `Wed 01 Jan 2026 12:00:00 PM UTC`, a German Windows
---`15.10.2026 01:52:17`. Only the C shape can be cut by pattern; for every other one `exists` (a
---predicate on a candidate entry name, true when it names a real file in the listed directory)
---decides which numeric token is the size column. Banner and header lines start with `"` and are
---no entry. The wide and tree styles are not supported: their lines are returned as they stand.
---A stale line (file deleted, listing not refreshed) whose shorter prefix up to a number token
---exists resolves to that neighbour; kept on purpose, see TESTS/context_spec.lua.
---@internal
---@param line string
---@param exists? fun(name: string): boolean
---@return string|nil
local function netrw_entry(line, exists)
  local entry = line:match("^%s*(.-)%s*$")
  if not entry or entry == "" or entry:sub(1, 1) == '"' then return nil end

  if exists then
    if exists(entry) then return entry end -- thin list (or a name that merely looks like a long line)
    -- Longest candidate first: `my file 2.txt  1234 <date>` must not be cut at the `2`.
    local cuts, init = {}, 1
    while #cuts < 16 do
      local s, e = entry:find("%s+%d+%f[%s]", init)
      if not s then break end
      cuts[#cuts + 1] = entry:sub(1, s - 1)
      init = e + 1
    end
    for i = #cuts, 1, -1 do
      if cuts[i] ~= "" and exists(cuts[i]) then return cuts[i] end
    end
  end

  local name = entry:match("^(.-)%s+%d+%s+%a+%s+%a+%s+%d+%s+%d+:%d+:%d+%s+%d+$")
  if name and name ~= "" then return name end
  return entry
end

M._netrw_entry = netrw_entry

---Path under the cursor in a netrw directory-listing buffer.
---@internal
---@return string|nil
local function resolve_netrw_path()
  local buf = vim.api.nvim_get_current_buf()
  local curdir = vim.b[buf] and vim.b[buf].netrw_curdir
  if not curdir or curdir == "" then return nil end

  local sep = package.config:sub(1, 1)
  local base = curdir:gsub("[/\\]$", "")
  local entry = netrw_entry(vim.api.nvim_get_current_line() or "", function(name)
    local p = base .. sep .. name
    return (vim.uv.fs_stat(p) or vim.uv.fs_lstat(p)) ~= nil
  end)
  if not entry then return curdir end

  return base .. sep .. entry
end

---Return the node path if the current buffer is a recognised tree buffer.
---@internal
---@return string|nil
local function resolve_tree_node_path()
  local buf = vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then return nil end
  -- netrw stays here: its listing needs the line parser above (a long listing, a name with
  -- spaces), where lib.nvim.explorer reads `<cfile>`.
  if vim.bo[buf].filetype == "netrw" then return resolve_netrw_path() end
  -- Every other tree answers through the one registry of explorers; a tree plugin that is not
  -- installed, or an adapter that raises, answers nil there.
  local ok, explorer = pcall(require, "lib.nvim.explorer")
  if not ok then return nil end
  local ok_path, path = pcall(explorer.current_path, buf)
  return ok_path and path or nil
end

-- ---------------------------------------------------------------------------
-- Visual selection
-- ---------------------------------------------------------------------------

---The text selected in the running Visual mode, lines joined with a newline. From `v` and the cursor: the `'<` `'>`
---marks are only set when Visual mode is left, so during it they name the previous selection.
---@internal
---@param mode string "v"|"V"|CTRL-V
---@return string
local function visual_text(mode)
  local from, to = vim.fn.getpos("v"), vim.fn.getpos(".")
  if vim.fn.exists("*getregion") == 1 then
    return table.concat(vim.fn.getregion(from, to, { type = mode }), "\n")
  end
  -- Neovim < 0.10
  if from[2] > to[2] or (from[2] == to[2] and from[3] > to[3]) then
    from, to = to, from
  end
  local lines = vim.api.nvim_buf_get_lines(0, from[2] - 1, to[2], false)
  if mode ~= "V" then
    local last = lines[#lines]
    -- up to the end of the character the selection ends on, not its first byte
    local stop = to[3] - 1 + #vim.fn.strcharpart(last:sub(to[3]), 0, 1)
    lines[#lines] = last:sub(1, stop)
    lines[1] = lines[1]:sub(from[3])
  end
  return table.concat(lines, "\n")
end

---`expand()` of a word under the cursor; "" where there is none. It raises (E446) instead of answering on a line
---without a file name.
---@param what string
---@return string
local function at_cursor(what)
  local ok, text = pcall(vim.fn.expand, what)
  return ok and type(text) == "string" and text or ""
end

-- ---------------------------------------------------------------------------
-- Target classification
-- ---------------------------------------------------------------------------

---Targets for which a validated <cfile> path is preferred over cWORD/visual.
---@type table<string, boolean>
local PATH_TARGETS = {
  filemanager = true,
  split = true,
  vsplit = true,
  tab = true,
  terminal = true,
}

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

---Gather raw context signals without making any target-specific decision.
---Memoized for the duration of an enclosing `M.with_cache()` call.
---
---With `unasked` a path on another computer is not looked at, neither here nor in a `resolve()` that gets these signals;
---`signals.unchecked` says that the one under the cursor was left out. For a menu or a preview, where nobody asked to
---open anything yet. Gather again, or call `M.asked(signals)`, once the user did.
---@param opts { unasked?: boolean }|nil
---@return OpenNvim.Signals
function M.gather(opts)
  if _cache_active and _cached_signals then return _cached_signals end

  ---@type OpenNvim.Signals
  local signals = { unasked = opts and opts.unasked or nil }

  signals.tree_path = resolve_tree_node_path()

  local cfile = at_cursor("<cfile>")
  signals.cfile = (cfile ~= "" and cfile) or nil
  signals.cfile_path, signals.unchecked =
    resolve_existing_path(signals.cfile, nil, signals.unasked, true)

  local cword = at_cursor("<cWORD>")
  signals.cword = (cword ~= "" and cword) or nil

  local mode = vim.fn.mode()
  if mode == "v" or mode == "V" or mode == "\22" then
    local ok, sel = pcall(visual_text, mode)
    if ok and sel and sel ~= "" then signals.visual = sel end
  end

  local bufname = vim.api.nvim_buf_get_name(0)
  signals.buffer_path = (bufname ~= "" and bufname) or nil

  debug_log(
    string.format(
      "gather: tree_path=%s cfile=%s cword=%s visual=%s buffer_path=%s",
      tostring(signals.tree_path),
      tostring(signals.cfile),
      tostring(signals.cword),
      tostring(signals.visual),
      tostring(signals.buffer_path)
    )
  )

  if _cache_active then _cached_signals = signals end

  return signals
end

---`signals` once the user chose to open what they name: a path that was not looked at is looked at now.
---@param signals OpenNvim.Signals
---@return OpenNvim.Signals
function M.asked(signals)
  if not signals.unasked then return signals end
  local asked = vim.tbl_extend("force", {}, signals)
  asked.unasked = nil
  if signals.unchecked then
    asked.unchecked = nil
    asked.cfile_path = resolve_existing_path(signals.cfile, nil, nil, true)
  end
  return asked
end

---Choose a handler key when the user gives no explicit target.
---@param signals OpenNvim.Signals
---@return string
function M.default_target(signals)
  local cfg = require("open.config").get()

  if signals.tree_path then return cfg.default_filemanager end

  local probe = signals.cfile or signals.cword or signals.buffer_path or ""
  if looks_like_url(probe) then return cfg.default_browser end

  return cfg.default_filemanager
end

---The handler keys a context calls for, whether they are registered or not.
---@internal
---@param signals OpenNvim.Signals
---@return string[]
local function context_targets(signals)
  local cfg = require("open.config").get()

  if signals.tree_path then return { cfg.default_filemanager } end

  local probe = signals.cfile or signals.cword or signals.buffer_path or ""
  if looks_like_url(probe) then return { cfg.default_browser, "notepad" } end

  if signals.cfile_path then return { cfg.default_filemanager, "split", "vsplit", "tab" } end

  return { cfg.default_filemanager }
end

---Candidate handler keys for a no-explicit-target invocation, used by the
---opt-in `picker` feature (see |open-config|) to offer a choice instead of
---the single automatic pick `default_target()` would make. Only registered
---handlers: one switched off via `opts.handlers` is not offered, so the list
---can be empty.
---@param signals OpenNvim.Signals
---@return string[]
function M.candidate_targets(signals)
  local registry = require("open.registry")
  return vim.tbl_filter(function(key)
    return registry.get(key) ~= nil
  end, context_targets(signals))
end

---The keys the handler picker should offer, nil when there is nothing to choose.
---A single candidate is still offered when the automatic pick is switched off.
---@param signals OpenNvim.Signals
---@return string[]|nil
function M.picker_targets(signals)
  local candidates = M.candidate_targets(signals)
  if #candidates > 1 then return candidates end
  if #candidates == 1 and not require("open.registry").get(M.default_target(signals)) then
    return candidates
  end
  return nil
end

---Resolve what should be opened for `target`.
---@param arg     string|nil             Explicit scope: "%", "cfile", "path=…", or literal.
---@param target  string|nil             Handler key the context is being built for.
---@param signals OpenNvim.Signals|nil   Pre-gathered signals; gathered if omitted.
---@return OpenNvim.Context|nil
function M.resolve(arg, target, signals)
  signals = signals or M.gather()

  local text
  -- the text names a file or folder, whether it exists or not: never something to search the web for
  local names_file
  -- the text under the cursor or the selection says what is opened, not the user or a tree
  local from_buffer = arg == "cfile"

  if arg and arg ~= "" then
    names_file = arg == "%" or arg == "cwd" or arg == "git" or arg:sub(1, 5) == "path="
    if arg == "%" then
      text = signals.buffer_path
    elseif arg == "cfile" then
      text = signals.cfile
    elseif arg == "cwd" then
      text = require("lib.nvim.cross.fs._cwd")()
    elseif arg == "git" then
      text = resolve_git_root()
    elseif arg:sub(1, 5) == "path=" then
      -- a file of exactly that name first, as in resolve_existing_path: `$` and `%` are ordinary characters in one
      -- An address goes out as it stands: the value of a variable a text names must not get into it. One letter is a
      -- drive.
      local literal = arg:sub(6)
      local address = literal:find("^%a[%w+.-]+:") or literal:lower():find("^www%.")
      text = (address or vim.uv.fs_stat(literal)) and literal
        or require("lib.nvim.cross.fs.expand_path")(literal)
    else
      -- Check named scope keywords before falling back to verbatim text.
      local ok_cfg, cfg = pcall(require, "open.config")
      local kw = ok_cfg and cfg.get().keywords and cfg.get().keywords[arg]
      if kw then
        names_file = true
        -- Not `type(kw) == "function" and kw() or expand_path(tostring(kw))`:
        -- when kw() itself returns nil (e.g. pwsh_profile with neither pwsh
        -- nor powershell on PATH), that `and/or` idiom falls through to the
        -- `or` branch and expand_path()s the *stringified function value*
        -- ("function: 0x...") instead of leaving text unresolved.
        --
        -- A function keyword's result is routed through expand_path too
        -- (same as a plain string keyword just below): a resolver like
        -- resolve_gitignore_global reads a path straight out of `git
        -- config`, which may itself be a literal "~/..." that only
        -- expand_path, not a raw string, turns into a real path.
        if type(kw) == "function" then
          -- pcall'd (ERR-01): a resolver may shell out (capture() runs
          -- vim.system():wait()), touch the filesystem, or read the
          -- environment, and a config-supplied one is arbitrary user code.
          -- A throw here degrades to "unresolved", same as the resolver
          -- returning nil, instead of aborting the whole :Open invocation.
          local ok_kw, resolved = pcall(kw)
          if not ok_kw then
            debug_log(
              string.format("resolve: keyword '%s' resolver failed: %s", arg, tostring(resolved))
            )
            resolved = nil
          end
          if resolved then
            text = require("lib.nvim.cross.fs.expand_path")(resolved)
          else
            text = nil
          end
        else
          text = require("lib.nvim.cross.fs.expand_path")(tostring(kw))
        end
      else
        text = arg
      end
    end
  elseif signals.tree_path then
    text, names_file = signals.tree_path, true
  elseif PATH_TARGETS[target] then
    text, names_file = signals.cfile_path or signals.buffer_path, true
    from_buffer = signals.cfile_path ~= nil
  else
    text = signals.visual or signals.cword or signals.buffer_path
    names_file = not signals.visual and not signals.cword
    from_buffer = not names_file
    -- the text editor gets the text as it stands
    if target ~= "notepad" and target ~= "editor" then
      if signals.visual then
        local trimmed = vim.trim(signals.visual)
        if looks_like_url(trimmed) then text = trimmed end
      elseif signals.cword then
        text = wrapped_url(signals.cword) or text
      end
    end
  end

  if not text or text == "" then
    debug_log(
      string.format(
        "resolve: arg=%s target=%s → nothing to open",
        tostring(arg),
        tostring(target)
      )
    )
    return nil
  end

  -- a tree and the buffer itself are open already: only the text of a buffer can name what nobody asked for
  local path = resolve_existing_path(text, names_file, signals.unasked and from_buffer, from_buffer)
  local ctx = {
    text = text,
    is_url = looks_like_url(text),
    is_path = path ~= nil,
    path = path,
    names_file = names_file,
    is_buffer = names_file and text == signals.buffer_path,
    from_buffer = from_buffer,
  }

  debug_log(
    string.format(
      "resolve: arg=%s target=%s → text=%q is_url=%s is_path=%s",
      tostring(arg),
      tostring(target),
      ctx.text,
      tostring(ctx.is_url),
      tostring(ctx.is_path)
    )
  )

  return ctx
end

return M
