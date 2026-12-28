---@module 'open.office_open'
---@brief Auto-redirect MS Office (and compatible) documents to the system
---       default application instead of loading them as a text buffer.
---@description
--- `.docx`, `.xlsx`, `.pptx` and friends are binary containers — there is
--- nothing useful Neovim can show by reading them as text. This installs a
--- `BufReadCmd` autocmd for the configured extensions that hands the path
--- straight to `lib.nvim.cross.open_default` (the same dispatch the
--- "default" handler uses: `explorer.exe` / `open` / `xdg-open`) and then
--- wipes the placeholder buffer Neovim created for the read.
---
--- `BufReadCmd` is Neovim's own read hook, so this fires no matter how the
--- path was reached — `:e`, `gf`, a picker, or a tree plugin's `<CR>` —
--- unlike the "default" handler, which only runs when `:Open default` is
--- invoked explicitly. Neovim's zipPlugin would read the same files as zip
--- archives; the redirect takes its extensions from it (see below).

local notify = require("lib.nvim.notify").create("[open.office_open]")

local M = {}

local AUGROUP = "OpenNvimOfficeOpen"

---Build the autocmd `pattern` string from a list of bare extensions.
---@internal
---@param extensions string[]
---@return string
local function build_pattern(extensions)
  local parts = {}
  for _, ext in ipairs(extensions) do
    -- autocommand patterns are case-sensitive on Linux, and `REPORT.DOCX` is the same format
    parts[#parts + 1] = "*."
      .. ext:gsub("%a", function(c)
        return "[" .. c:lower() .. c:upper() .. "]"
      end)
  end
  return table.concat(parts, ",")
end

-- Extensions shared with text formats: ROS message files are `.msg` too. A
-- file with one of these is only redirected when it starts with the OLE
-- compound file signature Outlook writes.
local OLE_CHECKED = { msg = true, oft = true }
local OLE_SIGNATURE = "\208\207\017\224\161\177\026\225" -- D0 CF 11 E0 A1 B1 1A E1

---True when `path` must go to the system app. For `.msg`/`.oft` that means
---the first 8 bytes are the OLE signature; a file that cannot be opened keeps
---the plain redirect (the system app reports the error, as before).
---@internal
---@param path string
---@return boolean
local function should_redirect(path)
  local ext = (vim.fn.fnamemodify(path, ":e") or ""):lower()
  if not OLE_CHECKED[ext] then return true end
  local fh = io.open(path, "rb")
  if not fh then return true end
  local head = fh:read(8)
  fh:close()
  return head == OLE_SIGNATURE
end

---`:read ++edit` of the path as it is: neither `$NAME` nor a line break in it means anything here.
---
---nvim_cmd() of Neovim 0.11 takes `++edit` for a part of the name, so there it goes through `:execute` with the escaped
---name. On Windows no escape keeps `:read` from expanding `$NAME` or a pair of backticks (a backslash separates folders
---there), and it would read another file: a copy with a plain name is read instead.
---@internal
---@param path string
local function read_literal(path)
  local mods = { silent = true, keepalt = true }
  if vim.fn.has("nvim-0.12") == 1 then
    vim.api.nvim_cmd({
      cmd = "read",
      args = { "++edit " .. path },
      magic = { file = false, bar = false },
      mods = mods,
    }, {})
    return
  end
  local copy = vim.fn.has("win32") == 1 and vim.fn.tempname() or nil
  if copy then assert(vim.uv.fs_copyfile(path, copy)) end
  local ok, err = pcall(vim.api.nvim_cmd, {
    cmd = "execute",
    args = { vim.fn.string("read ++edit " .. vim.fn.fnameescape(copy or path)) },
    mods = mods,
  }, {})
  if copy then vim.uv.fs_unlink(copy) end
  if not ok then error(err, 0) end
end

---Buffers whose read failed, with the 'buftype' they had.
---@type table<integer, string>
local unread = {}

---Do the read Neovim skipped because a `BufReadCmd` matched: load `path`
---into `buf` as `:edit` would (fileformat/encoding via `++edit`), leave it
---unmodified without an undo step, then fire BufReadPost so filetype
---detection and the user's BufRead autocmds run.
---
---A read that fails leaves an empty buffer under the name of a file that is not empty: it is told, and
---`buftype` "nowrite" keeps `:w!` from emptying the file. The next read that works takes that back.
---@internal
---@param buf integer
---@param path string
local function read_as_text(buf, path)
  local set, get = vim.api.nvim_set_option_value, vim.api.nvim_get_option_value
  local ok, err = pcall(vim.api.nvim_buf_call, buf, function()
    -- The local value (-123456 = "use the global one") is put back as it was.
    local undolevels = get("undolevels", { scope = "local" })
    set("undolevels", -1, { scope = "local" })
    local read, why = pcall(function()
      read_literal(path)
      vim.cmd("silent 1delete _")
    end)
    set("undolevels", undolevels, { scope = "local" })
    if not read then error(why, 0) end
  end)
  set("modified", false, { buf = buf })
  if not ok then
    if unread[buf] == nil then unread[buf] = get("buftype", { buf = buf }) end
    set("buftype", "nowrite", { buf = buf })
    notify.error(("Cannot read %s: %s"):format(path, err))
    return
  end
  if unread[buf] then
    set("buftype", unread[buf], { buf = buf })
    unread[buf] = nil
  end
  vim.api.nvim_exec_autocmds("BufReadPost", { buffer = buf, modeline = true })
end

---The windows made by the running command (`:split report.docx`), until it is over.
---@type table<integer, true>
local new_windows = {}

---Wipe the placeholder `buf` that was read into `win`. Wiping a buffer closes its windows as long as there is another
---one: right for a split made for the document, but beside a tree it took the window the user was writing in. That
---window gets `before` back, the buffer it showed.
---@internal
---@param buf integer
---@param win integer
---@param was_new boolean
---@param before integer
local function wipe_placeholder(buf, win, was_new, before)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  local still_there = vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf
  if still_there and not was_new and #vim.api.nvim_tabpage_list_wins(0) > 1 then
    if before == buf or not vim.api.nvim_buf_is_valid(before) then
      before = vim.api.nvim_create_buf(true, false)
    end
    pcall(vim.api.nvim_win_set_buf, win, before)
  end
  pcall(vim.api.nvim_buf_delete, buf, { force = true })
end

---`BufReadCmd` callback: open externally, then wipe the placeholder buffer.
---A `.msg`/`.oft` without the OLE signature is read as a normal text buffer.
---@internal
---@param args table  autocmd callback args (`{ buf, file, match, ... }`)
local function on_read(args)
  -- `fugitive://…/report.docx`, `zipfile://…`: the buffer belongs to the plugin that reads it, and there is no file
  if args.file:match("^%a[%w+.-]+://") then return end
  local path = vim.fn.fnamemodify(args.file, ":p")
  -- `:edit new.docx`: BufReadCmd fires for a file that is not there too. It stays a new buffer, as without the
  -- redirect (on Windows the opener would show the Documents folder and the buffer would be gone).
  if not vim.uv.fs_stat(path) then
    vim.api.nvim_exec_autocmds("BufNewFile", { buffer = args.buf, modeline = false })
    return
  end
  -- `:vimgrep /x/ **` and bufload() read a file without a window of its own: nobody asked to see it, and a search
  -- through a folder must not start a program for each document in it.
  if vim.fn.win_gettype() == "autocmd" or not should_redirect(path) then
    read_as_text(args.buf, path)
    return
  end
  local ok, err = require("lib.nvim.cross.open_default")(path)
  if ok then
    notify.info("Opened externally: " .. path)
  else
    notify.error(err or ("Cannot determine how to open: " .. path))
  end

  -- BufReadCmd suppressed Neovim's own read, so the buffer is an empty
  -- placeholder. Wipe it so it doesn't linger as a fake "file" in the
  -- buffer/arglist; Neovim falls back to an empty [No Name] buffer if this
  -- was the only one open (e.g. `nvim report.docx` from a shell).
  local win, before = vim.api.nvim_get_current_win(), vim.fn.bufnr("#")
  local was_new = new_windows[win] == true
  vim.schedule(function()
    wipe_placeholder(args.buf, win, was_new, before)
  end)
end

-- Neovim reads .docx, .xlsx, .odt and friends as zip archives with a `BufReadCmd` of its own: zipPlugin up to 0.12
-- (augroup `zip`), `plugin/zip.lua` since 0.13 (augroup `nvim.zip`). Next to the redirect both handlers ran; zipPlugin
-- without `unzip` stops early, so the read failed with "E117: Unknown function: zip#Browse". The redirect takes its
-- extensions from whichever is loaded; every other zip format stays with it, and turning the redirect off gives them
-- back.

---@class OpenNvim.OfficeOpen.ZipReader
---@field group string  augroup of the reader's `BufReadCmd`
---@field loaded string  the `g:` variable the reader sets when it is loaded

---@type OpenNvim.OfficeOpen.ZipReader[]
local readers = {
  { group = "zip", loaded = "loaded_zipPlugin" },
  { group = "nvim.zip", loaded = "loaded_nvim_zip_plugin" },
}

---The reads removed earlier, by augroup and pattern (`"*.docx"`), to put back. `zip` is Vimscript (`true`), the Lua
---reader of 0.13 is put back with its own callback.
---@type table<string, table<string, true|function>>
local taken = {}
---@type integer|nil the SourcePost autocmd that waits for the reader
local waiting = nil

---Put back the reads removed earlier (only while the reader is still there).
---@internal
local function give_back()
  for group, patterns in pairs(taken) do
    if vim.fn.exists("#" .. group) == 1 then
      for pattern, callback in pairs(patterns) do
        if callback == true then
          vim.cmd(('autocmd zip BufReadCmd %s call zip#Browse(expand("<amatch>"))'):format(pattern))
        else
          vim.api.nvim_create_autocmd("BufReadCmd", {
            group = group,
            pattern = pattern,
            desc = "Browse zip archives",
            callback = callback,
          })
        end
      end
    end
  end
  taken = {}
end

---Remove the zip reader's read of each of `patterns`.
---@internal
---@param group string
---@param patterns table<string, true>
local function take(group, patterns)
  local ok, list = pcall(vim.api.nvim_get_autocmds, { group = group, event = "BufReadCmd" })
  if not ok then return end
  for _, au in ipairs(list) do
    -- zipPlugin defines them in Vimscript: they have no id, so they go by group, event and pattern
    if patterns[au.pattern] then
      taken[group] = taken[group] or {}
      if not taken[group][au.pattern] then
        vim.api.nvim_clear_autocmds({ group = group, event = "BufReadCmd", pattern = au.pattern })
        taken[group][au.pattern] = type(au.callback) == "function" and au.callback or true
      end
    end
  end
end

---Take `patterns` from the loaded zip reader. False when none is loaded yet.
---@internal
---@param patterns table<string, true>
---@return boolean
local function take_loaded(patterns)
  local found = false
  for _, reader in ipairs(readers) do
    if vim.g[reader.loaded] ~= nil then
      take(reader.group, patterns)
      found = true
    end
  end
  return found
end

---Install (or, called again, replace) the `BufReadCmd` redirect.
---Idempotent: always clears the augroup first, so re-running `setup()` with
---`enabled = false` or an empty `extensions` list turns the redirect off
---instead of stacking duplicate autocmds.
---@param cfg OpenNvim.OfficeOpen.Config|nil
function M.setup(cfg)
  local autocmd = require("lib.nvim.bindings.autocmd")
  -- Clearing goes through lib as well, not just the creation: it drops the
  -- old records along with the old autocmds, so a re-run does not leave
  -- stale rows in the generated `bindings/autocmd` docs.
  local group = autocmd.group(AUGROUP, true)
  give_back()
  if waiting then
    pcall(vim.api.nvim_del_autocmd, waiting)
    waiting = nil
  end

  if not cfg or not cfg.enabled then return end
  local extensions = cfg.extensions or {}
  if #extensions == 0 then return end

  local patterns = {}
  for _, ext in ipairs(extensions) do
    patterns["*." .. ext] = true
  end
  if not take_loaded(patterns) then
    -- setup() from init.lua runs before plugin/ is sourced: take them once the reader is loaded.
    waiting = vim.api.nvim_create_autocmd("SourcePost", {
      pattern = { "*/plugin/zipPlugin.vim", "*/plugin/zip.lua" },
      desc = "open.nvim: office_open takes its extensions from Neovim's zip reader",
      callback = function()
        -- another plugin's zip.lua is not the reader
        if not take_loaded(patterns) then return end
        waiting = nil
        return true
      end,
    })
  end

  autocmd.create("BufReadCmd", on_read, {
    group = group,
    pattern = build_pattern(extensions),
    desc = "open.nvim: redirect MS Office documents to the system app",
  })
  autocmd.create("WinNew", function()
    local win = vim.api.nvim_get_current_win()
    new_windows[win] = true
    vim.schedule(function()
      new_windows[win] = nil
    end)
  end, {
    group = group,
    desc = "open.nvim: tell a split made for an Office document from a window that was there",
  })
end

return M
