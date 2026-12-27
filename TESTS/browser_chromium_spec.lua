---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/browser_chromium_spec.lua — `:Open chromium` on Windows starts Chromium where it is installed, not Google
-- Chrome beside it; without Chromium it takes Chrome as before. Nothing is started: the starts are only recorded.

return function(H)
  require("open").setup({})
  local platform = require("open.platform")
  local registry = require("open.registry")

  local chromium = "C:\\Local\\Chromium\\Application\\chrome.exe"
  local chrome = "C:\\Files\\Google\\Chrome\\Application\\chrome.exe"
  local installed = {}

  local real = {
    get = platform.get,
    exepath = vim.fn.exepath,
    executable = vim.fn.executable,
    getenv = vim.uv.os_getenv,
  }
  local ok, err = pcall(H.no_launch, function(seen)
    platform.get = function()
      return { is_win = true }
    end
    vim.fn.exepath = function()
      return ""
    end
    vim.fn.executable = function(path)
      return installed[path] and 1 or 0
    end
    vim.uv.os_getenv = function(name)
      return ({ ProgramFiles = "C:\\Files", LOCALAPPDATA = "C:\\Local" })[name]
    end

    local ctx = { text = "https://example.com", is_url = true, is_path = false }
    local function started(key)
      H.ok(registry.dispatch(key, ctx), key)
      return seen[#seen][1]
    end

    installed = { [chrome] = true, [chromium] = true }
    H.eq(started("chromium"), chromium, "Chromium, although Chrome is there too")
    H.eq(started("chrome"), chrome, "Chrome stays Chrome")

    installed = { [chrome] = true }
    H.eq(started("chromium"), chrome, "without Chromium, Chrome as before")
  end)
  platform.get, vim.fn.exepath, vim.fn.executable = real.get, real.exepath, real.executable
  vim.uv.os_getenv = real.getenv
  if not ok then error(err, 0) end
end
