---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/browser_windows_spec.lua — the default browser on Windows gets a URL with a query as it is. explorer.exe is a
-- folder browser: given `?`, `&` or `%xx` it opens a folder instead of the page.

return function(H)
  require("open").setup({})
  local platform = require("open.platform")
  local registry = require("open.registry")

  local orig_get = platform.get
  local orig_executable = vim.fn.executable
  local url = "https://www.google.com/search?q=a&hl=de"

  H.no_launch(function(seen)
    for _, plat in ipairs({ { is_win = true }, { is_wsl = true } }) do
      platform.get = function()
        return plat
      end
      vim.fn.executable = function(name)
        return name == "wslview" and 0 or 1
      end
      registry.dispatch("browser", { text = url, is_url = true })
      local cmd = seen[#seen]
      H.eq(cmd[1], "rundll32.exe", "the URL goes to the protocol handler")
      H.eq(cmd[2], "url.dll,FileProtocolHandler")
      H.eq(cmd[3], url, "as one argument, unchanged")
    end
  end)
  platform.get, vim.fn.executable = orig_get, orig_executable
end
