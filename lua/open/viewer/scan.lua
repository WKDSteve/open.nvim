---@module 'open.viewer.scan'
---@brief Extract link-like targets (URLs, markdown links, file paths) from lines.
---@description
--- The extraction half of `:Open viewer`. Given `Lib.Harvest.Source` records
--- it produces `OpenNvim.Viewer.Link` entries with enough provenance to jump
--- back to (file, line, column) or hand the target to `registry.dispatch`.
---
--- Recognizes three syntactic kinds:
---   - `mdlink` — `[text](target)`, reported with its target, not its label
---   - `url`    — a bare `scheme://…` or `www.…` run
---   - `path`   — a filesystem-looking token that actually exists on disk
---
--- and one semantic flag, `is_url`, which is what callers filter on: a
--- markdown link to `https://…` is a `mdlink` *and* a URL, while one to
--- `../notes.md` is a `mdlink` that is not. Keeping the two separate is what
--- lets `:UrlView` mean "everything openable in a browser" without also
--- meaning "everything written with brackets".
---
--- A URL already covered by a markdown link is not reported twice: the
--- markdown pass records the byte spans it consumed and the bare-URL pass
--- skips anything inside one. Without that, every `[docs](https://…)` would
--- produce two entries pointing at the same place.
---
--- Relative markdown targets are resolved against the directory of the file
--- they were found in, not the cwd — `[x](../../lua/init.lua)` inside
--- `docs/notes/startup.md` has to become an absolute path, or opening it from
--- a results list gathered elsewhere would fail.

local M = {}

-- Conservative bare-URL run. Trailing sentence punctuation is stripped
-- afterwards rather than excluded here, so "see https://x.dev." still yields
-- the full host while dropping the period.
--
-- Every byte of a character beyond ASCII belongs to it: `https://müller.de/Köln` must not become `https://m`, which is
-- another host. So do brackets and braces (`?a[0]=1`, `[::1]`, `/{id}`).
local URL_CHARS = "[%w%-%_%.%/%?%%=&~#@:+,;!$'*()%[%]{}\128-\255]+"
local URL_PATTERN = "%a[%w+.-]*://" .. URL_CHARS
local WWW_PATTERN = "www%." .. URL_CHARS
local PATH_PATTERN = "([%w%._%-~/\\:$\128-\255]+)"

-- Spaces, quotes and punctuation beyond ASCII, by their UTF-8 bytes: prose goes on there without a blank.
local UNICODE_BREAKS = {
  "\194[\160\171\187]", -- no-break space, « »
  "\226\128[\128-\139\148\152\154-\159\168\169\175\185\186]", -- spaces, em dash, quotes but ’, ‹ ›
  "\226\129\159", -- mathematical space
  "\227\128[\128-\132\136-\145]", -- CJK space, comma, full stop and brackets, not the letters 々〆〇
  "\239\187\191", -- byte order mark
  "\239\188[\129\136\137\140\142\154\155\159]", -- full-width ! ( ) , . : ; ?
}

-- ’ … – : part of a link in the middle (`O’Brien`, `Franco–Prussian`), of the sentence at its end.
local UNICODE_TRAILING = { "\226\128\153$", "\226\128\166$", "\226\128\147$" }

---`line` with blanks, as many bytes, where a character beyond ASCII ends a link: the columns stay.
---@internal
---@param line string
---@return string
local function blank_breaks(line)
  for _, pattern in ipairs(UNICODE_BREAKS) do
    line = line:gsub(pattern, function(char)
      return (" "):rep(#char)
    end)
  end
  return line
end

local FENCE = "^%s*[`~][`~][`~]"

---Trim leading/trailing whitespace.
---@internal
---@param s string
---@return string
local function trim(s)
  return (s:gsub("^%s*(.-)%s*$", "%1"))
end

---Strip a wrapping `<...>` pair, if present.
---@internal
---@param s string
---@return string
local function strip_angle_brackets(s)
  if s:match("^<.+>$") then return s:sub(2, -2) end
  return s
end

--- Drop trailing punctuation that is almost certainly prose, not part of the
--- URL, the quote or emphasis mark around it included. A closing `)`, `]` or `}`
--- stays when the URL opened it (`…/Foo_(bar)`), else it belongs to `(see https://x)`.
---@internal
---@param s string
---@return string
local function strip_trailing_punct(s)
  -- a closing bracket the URL did not open ends it: `(https://a),(https://b)`
  local depth = { [")"] = 0, ["]"] = 0, ["}"] = 0 }
  local closer = { ["("] = ")", ["["] = "]", ["{"] = "}" }
  for at, char in s:gmatch("()([%(%)%[%]{}])") do
    local close = closer[char]
    if close then
      depth[close] = depth[close] + 1
    else
      depth[char] = depth[char] - 1
      if depth[char] < 0 then
        s = s:sub(1, at - 1)
        break
      end
    end
  end
  local before
  repeat
    before = s
    s = s:gsub("[%.,;:%(%[{>!%?'*]+$", "")
    for _, pattern in ipairs(UNICODE_TRAILING) do
      s = s:gsub(pattern, "")
    end
  until s == before
  return s
end

--- Does `target` name something openable in a browser?
---@param target string|nil
---@return boolean
function M.is_url(target)
  if not target or target == "" then return false end
  return target:match("^%a[%w+.-]*://") ~= nil
    or target:match("^www%.") ~= nil
    -- no `//`, and no file name either
    or target:lower():match("^mailto:") ~= nil
end

--- Is `target` a bare in-document anchor (`#heading`)?
---
--- These are table-of-contents entries. A repo-wide scan turns up hundreds of
--- them and none is openable as a file or a URL, so they are dropped unless
--- explicitly asked for.
---@param target string|nil
---@return boolean
function M.is_anchor(target)
  return target ~= nil and target:match("^#") ~= nil
end

---Whether `tok` is already an absolute path (Unix, Windows-drive, or `~`).
---@internal
---@param tok string
---@return boolean
local function is_absolute(tok)
  return tok:match("^[/\\]") ~= nil or tok:match("^%a:[/\\]") ~= nil or tok:match("^~") ~= nil
end

--- Resolve a relative link target against the directory of its source file.
--- URLs, anchors, and absolute paths pass through unchanged.
---
--- A path on another computer is not looked at (`open.foreign`), as a list of links is not the wish to open one of
--- them. It comes back as it is written, with `true` behind it.
---@param target string
---@param base_dir string|nil
---@param opts { own?: table<string, true>, asked?: boolean }|nil  own: the computers of the user, else those of
---  `base_dir`, the buffer and the cwd; asked: the user chose this link
---@return string
---@return boolean|nil unchecked
function M.resolve(target, base_dir, opts)
  if target == "" or M.is_url(target) or M.is_anchor(target) then return target end
  -- Split a trailing "#anchor" off before touching the filesystem: the
  -- fragment is not part of the filename, and leaving it on would make every
  -- "file.md#section" link resolve to a path that does not exist.
  local path, frag = target:match("^([^#]*)(#.*)$")
  path = path or target
  frag = frag or ""
  if path == "" then return target end

  opts = opts or {}
  local foreign = require("open.foreign")
  local own = opts.own or foreign.own(base_dir)
  ---@param p string
  ---@return string
  ---@return boolean elsewhere
  local function absolute(p)
    if not opts.asked and foreign.elsewhere(p, own) then
      -- `:p` looks at it, too
      return vim.fs.normalize(p, { expand_env = false }), true
    end
    return vim.fs.normalize(vim.fn.fnamemodify(p, ":p"), { expand_env = false }), false
  end

  ---@param p string
  ---@return string|nil
  ---@return boolean|nil elsewhere
  local function full(p)
    if is_absolute(p) then
      -- lib.nvim.cross.fs.expand_path, not vim.fn.expand() (SEC-34): `p`
      -- is a markdown link target parsed out of buffer text, so a backtick
      -- span in it must not run through &shell.
      local expand_path = require("lib.nvim.cross.fs.expand_path")
      return absolute(expand_path(p))
    end
    if not base_dir or base_dir == "" then return nil end
    -- the directory the link was found in is a real name: a `$NAME` in it stays
    return absolute(base_dir .. "/" .. p)
  end

  local abs, unchecked = full(path)
  if not abs then return target end
  if unchecked then return abs .. frag, true end
  -- `my%20notes.md` is how a link spells a space; a file of that very name wins
  if path:find("%%%x%x") and not vim.uv.fs_stat(abs) then
    local decoded, elsewhere = full(require("lib.nvim.uri").decode(path))
    if elsewhere then return abs .. frag, true end
    if decoded and vim.uv.fs_stat(decoded) then abs = decoded end
  end
  return abs .. frag
end

--- Does `tok` look like a filesystem path, and does it exist?
--- Existence is required on purpose: without it, every `a/b` in prose and
--- every `foo.bar` method call would be reported as a path.
---@internal
---@param tok string
---@param base_dir string|nil
---@param own table<string, true>|nil  the computers of the user, see M.resolve
---@return string|nil abs
local function resolve_path(tok, base_dir, own)
  if tok == "" or #tok < 3 then return nil end
  -- Must contain a separator or start with ~ — a bare word is not a path.
  if not (tok:find("[/\\]") or tok:match("^~")) then return nil end
  local candidates = {}
  -- lib.nvim.cross.fs.expand_path, not vim.fn.expand() (SEC-34): `tok` is a
  -- filesystem-looking token scanned out of buffer text, so a backtick span
  -- in it must not run through &shell.
  local expanded = require("lib.nvim.cross.fs.expand_path")(tok)
  ---@param path string
  local function look_for(path)
    if not is_absolute(path) and base_dir then
      candidates[#candidates + 1] = base_dir .. "/" .. path
    end
    candidates[#candidates + 1] = path
  end
  -- the token as it is written first: a file may really be called `$HOME.md`
  look_for(tok)
  if expanded ~= tok then look_for(expanded) end

  local foreign = require("open.foreign")
  own = own or foreign.own(base_dir)
  for _, c in ipairs(candidates) do
    if not foreign.elsewhere(c, own) then
      local p = vim.fn.fnamemodify(c, ":p")
      if vim.fn.filereadable(p) == 1 or vim.fn.isdirectory(p) == 1 then
        return vim.fs.normalize(p, { expand_env = false })
      end
    end
  end
  return nil
end

--- Extract links from a single line.
---@param line string
---@param lnum integer
---@param opts { paths?: boolean, base_dir?: string, own?: table<string, true> }|nil
---@return OpenNvim.Viewer.Link[]
function M.from_line(line, lnum, opts)
  opts = opts or {}
  local out = {}
  if not line or line == "" then return out end

  -- 1) Markdown inline links, recording the spans they consume.
  local covered = {}
  local from = 1
  while true do
    -- `%b()`: the parentheses of `…/Foo_(bar)` belong to the target
    local s, e, text, target = line:find("%[(.-)%](%b())", from)
    if not s then break end
    target = target:sub(2, -2)
    if target and target ~= "" then
      -- `[a](url "title")`
      local bare = trim(target):gsub('%s+"[^"]*"$', ""):gsub("%s+'[^']*'$", "")
      local raw = strip_angle_brackets(bare)
      local resolved, unchecked = M.resolve(raw, opts.base_dir, { own = opts.own })
      out[#out + 1] = {
        display = ("[%s](%s)"):format(text, raw),
        raw_target = raw,
        target = resolved,
        unchecked = unchecked,
        base_dir = unchecked and opts.base_dir or nil,
        text = text,
        kind = "mdlink",
        is_url = M.is_url(raw),
        is_anchor = M.is_anchor(raw),
        lnum = lnum,
        col = s - 1,
      }
    end
    covered[#covered + 1] = { s, e }
    from = e + 1
  end

  ---@param s integer
  ---@return boolean
  local function is_covered(s)
    for _, r in ipairs(covered) do
      if s >= r[1] and s <= r[2] then return true end
    end
    return false
  end

  -- A target in `[…](…)` has its end already; the runs below need one.
  local plain = blank_breaks(line)

  -- 2) Bare URLs outside those spans.
  for _, pat in ipairs({ URL_PATTERN, WWW_PATTERN }) do
    local us = 1
    while true do
      local s, e = plain:find(pat, us)
      if not s then break end
      if not is_covered(s) then
        local url = strip_trailing_punct(plain:sub(s, e))
        if url ~= "" then
          out[#out + 1] = {
            display = url,
            raw_target = url,
            target = url,
            kind = "url",
            is_url = true,
            is_anchor = false,
            lnum = lnum,
            col = s - 1,
          }
          -- the next link may start inside what the pattern ran on to
          e = s + #url - 1
          covered[#covered + 1] = { s, e }
        end
      end
      us = e + 1
    end
  end

  -- 3) Filesystem paths (opt-in — it stats the disk for every candidate).
  if opts.paths then
    local pos = 1
    while true do
      local s, e, tok = plain:find(PATH_PATTERN, pos)
      if not s then break end
      if not is_covered(s) then
        local abs = resolve_path(strip_trailing_punct(tok), opts.base_dir, opts.own)
        if abs then
          out[#out + 1] = {
            display = tok,
            raw_target = tok,
            target = abs,
            kind = "path",
            is_url = false,
            is_anchor = false,
            lnum = lnum,
            col = s - 1,
          }
          covered[#covered + 1] = { s, e }
        end
      end
      pos = e + 1
    end
  end

  return out
end

--- Extract links from one harvest source, skipping fenced code blocks.
---@param src Lib.Harvest.Source
---@param opts { paths?: boolean, code_fences?: boolean, anchors?: boolean }|nil
---@return OpenNvim.Viewer.Link[]
function M.from_source(src, opts)
  opts = opts or {}
  local out = {}
  local base_dir = src.file and vim.fn.fnamemodify(src.file, ":h") or vim.fn.getcwd()
  local own = require("open.foreign").own(base_dir)
  local in_fence = false

  for i, line in ipairs(src.lines) do
    if opts.code_fences ~= false and line:match(FENCE) then
      in_fence = not in_fence
    elseif not in_fence then
      local found = M.from_line(line, src.first + i - 1, {
        paths = opts.paths,
        base_dir = base_dir,
        own = own,
      })
      for _, lk in ipairs(found) do
        if opts.anchors == true or not lk.is_anchor then
          lk.file = src.file
          lk.bufnr = src.bufnr
          out[#out + 1] = lk
        end
      end
    end
  end

  return out
end

--- Extract links from many sources.
---@param sources Lib.Harvest.Source[]
---@param opts { paths?: boolean, code_fences?: boolean, unique?: boolean, anchors?: boolean }|nil
---@return OpenNvim.Viewer.Link[]
function M.from_sources(sources, opts)
  opts = opts or {}
  local out = {}
  local seen = {}

  for _, src in ipairs(sources or {}) do
    for _, lk in ipairs(M.from_source(src, opts)) do
      if opts.unique then
        if not seen[lk.target] then
          seen[lk.target] = true
          out[#out + 1] = lk
        end
      else
        out[#out + 1] = lk
      end
    end
  end

  return out
end

return M
