---@module 'open.handlers.terminal'
---@brief Handler that opens a terminal split in a target's directory.
---@description
--- Registered handler: terminal.
---   :Open terminal          → terminal in the current buffer's directory
---   :Open terminal cfile    → terminal in <cfile>'s parent directory
--- URL contexts are rejected. A path context that is a file resolves to its
--- parent directory; a directory context is used as-is.

local notify = require("lib.nvim.notify").create("[open.terminal]")
local target_path = require("open.util").target_path

local M = {}

---Resolve and validate a directory from the context.
---@internal
---@param ctx OpenNvim.Context
---@return string|nil, string|nil
local function resolve_dir(ctx)
  if ctx.is_url then return nil, "Text looks like a URL, not a local path" end

  local expanded = target_path(ctx)
  if expanded == "" then return nil, "Cannot expand path: " .. ctx.text end

  local stat = vim.uv.fs_stat(expanded)
  if not stat then return nil, "Path does not exist: " .. expanded end

  if stat.type == "directory" then return expanded end
  return vim.fn.fnamemodify(expanded, ":h")
end

---Make `dir` the current directory of the window.
---@internal
---@param dir string
local function window_dir(dir)
  if dir:find("$", 1, true) then
    -- `:lcd` puts a variable's value in for `$NAME`, escaped or not. libuv takes the name as it is, and `:lcd .` keeps
    -- it for this window. The first `:lcd .` lets Neovim remember the directory the other windows go back to.
    vim.cmd("lcd .")
    assert(vim.uv.chdir(dir))
    vim.cmd("lcd .")
    return
  end
  vim.api.nvim_cmd({ cmd = "lcd", args = { dir }, magic = { file = false, bar = false } }, {})
end

---`'shell'` with its program named by its full path, nil where it can stay as it is. Windows looks for a bare name in
---the current folder first, which is the target's folder when `:terminal` starts: a `cmd.exe` lying there would run.
---@internal
---@return string|nil shell
---@return string|nil err
local function pinned_shell()
  if vim.fn.has("win32") == 0 then return nil end
  local name, args = vim.o.shell:match('^%s*"([^"]*)"(.*)$')
  if not name then
    name, args = vim.o.shell:match("^%s*(%S*)(.*)$")
  end
  if name == "" or name:find("^%a:[/\\]") or name:find("^[/\\]") then return nil end
  local full = require("open.util").path_program(name)
  if not full then return nil, "'shell' is in no folder of the search path: " .. name end
  -- forward slashes: `:terminal` puts the words of 'shell' into a double-quoted string
  return '"' .. full:gsub("\\", "/") .. '"' .. args
end

---`:terminal`, with `shell` as 'shell' for the start alone when one is given.
---@internal
---@param shell string|nil
local function start_terminal(shell)
  if not shell then
    vim.cmd("terminal")
    return
  end
  local was = vim.o.shell
  vim.api.nvim_set_option_value("shell", shell, {})
  local ok, err = pcall(function()
    vim.cmd("terminal")
  end)
  vim.api.nvim_set_option_value("shell", was, {})
  if not ok then error(err, 0) end

  -- Neovim closes the buffer of a shell that ends well only while its words spell 'shell'
  local buf = vim.api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= "terminal" then return end
  vim.api.nvim_create_autocmd("TermClose", {
    buffer = buf,
    once = true,
    nested = true,
    callback = function()
      if vim.v.event.status == 0 then vim.api.nvim_buf_delete(buf, { force = true }) end
    end,
  })
end

---@param register_fn fun(h: OpenNvim.Handler): boolean
function M.register_all(register_fn)
  register_fn({
    key = "terminal",
    desc = "Open a terminal split in the target's directory",
    run = function(ctx)
      local dir, err = resolve_dir(ctx)
      if not dir then
        notify.error(err or "unknown error")
        return false
      end

      local shell, why = pinned_shell()
      if why then
        notify.error(why)
        return false
      end

      local ok, run_err = pcall(function()
        vim.cmd("botright split")
        window_dir(dir)
        start_terminal(shell)
        vim.cmd("startinsert")
      end)
      if not ok then
        notify.error("Failed: " .. tostring(run_err))
        return false
      end

      notify.info(dir)
      return true
    end,
  })
end

return M
