-- TESTS/sheets/fixtures/platforms.lua -- the other systems on this one, for what a stand-in program cannot show: a
-- `.cmd` stand-in on Windows loses an `&`, and macOS and WSL have no machine here. `record` keeps the argv of every
-- start and starts nothing; `on` makes open.nvim and lib.nvim believe they run on the named system.
local M = {}

---The argv of every start since the last `on`.
---@type string[][]
M.argv = {}

---What `wslpath -w` answers for a path of the Linux side.
---@param path string
---@return string
function M.wsl_path(path)
  return "\\\\wsl.localhost\\Ubuntu" .. path:gsub("/", "\\")
end

---Programs each system has.
local INSTALLED = {
  windows = { "powershell" },
  wsl = { "powershell.exe", "rundll32.exe" },
  macos = { "open" },
  linux = { "xdg-open", "nautilus", "google-chrome", "firefox" },
}

local installed = {}

---Keep an argv. A program of Windows is named by its full path, on a real Windows: only its name counts here.
---@param argv string[]
local function keep(argv)
  local name = argv[1]:match("[/\\]([^/\\]+)$")
  if name == "rundll32.exe" or name == "explorer.exe" or name == "notepad.exe" then
    argv = vim.list_extend({ name }, argv, 2)
  end
  M.argv[#M.argv + 1] = argv
end

---Replace the ways to start a program and to look for one.
function M.record()
  vim.system = function(argv, _, on_exit)
    local result = { code = 0, signal = 0, stdout = "", stderr = "" }
    if argv[1] == "wslpath" then
      result.stdout = M.wsl_path(argv[3]) .. "\n"
    else
      keep(argv)
    end
    if type(on_exit) == "function" then on_exit(result) end
    return {
      wait = function()
        return result
      end,
    }
  end
  vim.fn.jobstart = function(argv)
    keep(argv)
    return 1
  end
  vim.fn.executable = function(name)
    return installed[name] and 1 or 0
  end
  vim.fn.exepath = function(name)
    return installed.powershell and ("C:\\Apps\\" .. name .. ".exe") or ""
  end
end

---@param system "windows"|"wsl"|"macos"|"linux"
function M.on(system)
  M.argv, installed = {}, {}
  for _, name in ipairs(INSTALLED[system]) do
    installed[name] = true
  end
  local is = {
    is_windows = system == "windows",
    is_wsl = system == "wsl",
    is_macos = system == "macos",
    is_linux = system == "linux" or system == "wsl",
  }
  local open = require("open.platform").get()
  open.is_win, open.is_wsl, open.is_mac, open.is_linux =
    is.is_windows, is.is_wsl, is.is_macos, is.is_linux
  for name, answer in pairs(is) do
    package.loaded["lib.nvim.cross.platform." .. name] = function()
      return answer
    end
  end
end

return M
