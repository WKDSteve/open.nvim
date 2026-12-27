---@module 'open.handlers.filemanager'
---@brief Handler that opens a path in the system file manager.
---@description
--- Platform dispatch (`filemanager.reveal = true`, the default):
---   Windows  → explorer.exe /select,<path>, then the window is raised
---   WSL      → the same, via wslpath conversion
---   macOS    → open -R <file>  /  open <dir>  (Finder)
---   Linux    → xdg-open, then common managers as fallback
---
--- The Windows raise is not incidental: explorer.exe spawned from a
--- terminal Neovim opens its window BEHIND everything, because Windows only
--- grants SetForegroundWindow to the process owning the foreground window
--- (the terminal host, not nvim.exe). lib.nvim's reveal_in_fm handles it.
---
--- With `filemanager.reveal = false`, a file target navigates to its parent
--- directory instead of being selected there. Directory targets are always
--- navigated into, regardless of `reveal`.
---
--- The dispatch itself lives in `lib.nvim.cross.reveal_in_fm`, shared with
--- filetree.nvim's `<leader>fm`; this handler only resolves the path out of
--- the :Open context and reports the outcome. `filemanager.command` overrides
--- the launcher (string or argv list) for users whose manager isn't one of
--- the ones probed on Linux.

local notify = require("lib.nvim.notify").create("[open.filemanager]")
local reveal_in_fm = require("lib.nvim.cross.reveal_in_fm")
local target_path = require("open.util").target_path

local M = {}

---@param register_fn fun(h: OpenNvim.Handler): boolean
function M.register_all(register_fn)
  register_fn({
    key = "filemanager",
    desc = "Open path in the system file manager",
    run = function(ctx)
      if ctx.is_url then
        notify.warn("Text looks like a URL, not a path")
        return false
      end

      local path = target_path(ctx)
      if path == "" then
        notify.error("Cannot resolve path: " .. require("open.util").redact(ctx.text))
        return false
      end

      local fm = require("open.config").get().filemanager or {}

      -- explorer.exe answers a path that is not there with an unrelated folder window, and reports nothing
      if not fm.command and not vim.uv.fs_lstat(path) then
        notify.error("Path does not exist: " .. path)
        return false
      end

      local ok, err = reveal_in_fm(path, {
        reveal = fm.reveal ~= false,
        command = fm.command,
      })
      if ok then
        notify.info(path)
      else
        notify.error("Failed to open in file manager: " .. tostring(err))
      end
      return ok
    end,
  })
end

return M
