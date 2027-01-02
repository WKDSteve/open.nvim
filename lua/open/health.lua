---@module 'open.health'
---@brief :checkhealth open

local M = {}

---Whether `bin` is installed: on Windows a file of the current folder alone does not count. The report also runs when
---lib.nvim is missing or too old (it says so), then it is what `executable()` answers.
---@internal
---@param bin string
---@return boolean
local function exe(bin)
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if ok and type(executable.installed) == "function" then return executable.installed(bin) end
  return vim.fn.executable(bin) == 1
end

---Check the Neovim version and vim.system availability.
---@internal
local function check_neovim()
  vim.health.start("open: core")
  if vim.fn.has("nvim-0.11") == 1 then
    vim.health.ok("Neovim >= 0.11")
  else
    vim.health.error("Neovim 0.11+ required", { "Upgrade Neovim to 0.11+" })
  end
  if vim.system then
    vim.health.ok("vim.system available (Neovim 0.10+ — clean detach on Unix)")
  else
    vim.health.info("vim.system not available — falling back to jobstart (Neovim < 0.10)")
  end
end

---Check that lib.nvim and its usercmd.composer module are available.
---@internal
local function check_lib_nvim()
  vim.health.start("open: lib.nvim")
  if pcall(require, "lib.nvim.notify") then
    vim.health.ok("lib.nvim.notify available")
  else
    vim.health.error("lib.nvim.notify not found", { 'Install "WKDSteve/lib.nvim"' })
  end

  if not pcall(require, "lib.nvim.fs.foreign_host") then
    vim.health.warn("lib.nvim has no lib.nvim.fs.foreign_host (lib.nvim too old)", {
      "Update lib.nvim: it tells a path on another computer from one on this computer. Without it the context menu, "
        .. "the preview and the list of links look at no path that is not plainly on this one.",
    })
  end

  if not require("open.util").can_ask() then
    vim.health.warn("lib.nvim cannot ask about a file: address (lib.nvim too old)", {
      "Update lib.nvim: without it a file: address of a program or of another computer is not opened.",
    })
  end

  -- The :Open command itself is built on lib.nvim.bindings.usercmd.composer.
  if pcall(require, "lib.nvim.bindings.usercmd.composer") then
    vim.health.ok("lib.nvim.bindings.usercmd.composer available")
  else
    vim.health.error(
      "lib.nvim.bindings.usercmd.composer not found — :Open will fail to register",
      { 'Install "WKDSteve/lib.nvim"' }
    )
  end
end

---Report the detected platform.
---@internal
local function check_platform()
  vim.health.start("open: platform")
  local ok, platform = pcall(require, "open.platform")
  if not ok then
    vim.health.error("cannot load open.platform")
    return
  end
  local p = platform.get()
  local detected = p.is_win and "Windows (native)"
    or p.is_wsl and "WSL (Windows host, Linux kernel)"
    or p.is_mac and "macOS"
    or "Linux"
  vim.health.ok("Detected: " .. detected)
end

---Check for platform-specific and browser executables on PATH.
---@internal
local function check_executables()
  vim.health.start("open: executables")
  local ok, platform = pcall(require, "open.platform")
  if not ok then return end
  local p = platform.get()

  if p.is_win then
    -- Windows always has these, but let's confirm PATH is sane
    if exe("explorer.exe") then
      vim.health.ok("explorer.exe available (filemanager)")
    else
      vim.health.warn("explorer.exe not on PATH — filemanager handler may fail")
    end
    if exe("notepad.exe") then
      vim.health.ok("notepad.exe available (notepad/editor handler)")
    else
      vim.health.warn("notepad.exe not on PATH")
    end
  elseif p.is_wsl then
    if exe("rundll32.exe") then
      vim.health.ok("rundll32.exe available (default browser)")
    else
      vim.health.info("rundll32.exe not found — will use cmd.exe /C start")
    end
    if exe("wslpath") then
      vim.health.ok("wslpath available (filemanager path conversion)")
    else
      vim.health.warn("wslpath not found — filemanager handler will fail in WSL")
    end
    if exe("cmd.exe") then
      vim.health.ok("cmd.exe available")
    else
      vim.health.warn("cmd.exe not on PATH")
    end
  elseif p.is_mac then
    if exe("open") then
      vim.health.ok("open available (filemanager + browser + notepad/editor)")
    else
      vim.health.error("open not found — most handlers will fail on macOS")
    end
  else
    -- Linux
    if exe("xdg-open") then
      vim.health.ok("xdg-open available (filemanager + browser fallback)")
    else
      vim.health.warn("xdg-open not found", { "install xdg-utils" })
    end
    for _, mgr in ipairs({ "nautilus", "thunar", "dolphin", "nemo", "pcmanfm", "caja" }) do
      if exe(mgr) then
        vim.health.ok("file manager: " .. mgr)
        break
      end
    end
    for _, ed in ipairs({ "gedit", "kate", "mousepad", "leafpad", "pluma", "xed" }) do
      if exe(ed) then
        vim.health.ok("GUI text editor: " .. ed)
        break
      end
    end
  end

  -- Browser candidates (all platforms)
  local found_browser = false
  for _, b in ipairs({
    "google-chrome",
    "google-chrome-stable",
    "chromium",
    "firefox",
    "firefox-esr",
    "microsoft-edge",
    "brave-browser",
    "brave",
    "opera",
  }) do
    if exe(b) then
      vim.health.ok("browser on PATH: " .. b)
      found_browser = true
      break
    end
  end
  if not found_browser and not p.is_win and not p.is_mac and not p.is_wsl then
    vim.health.info("no named browser found on PATH — system default (xdg-open) will be used")
  end
end

---Report what the last `setup()` call rejected or flagged (ERR-22/ERR-50):
---unrecognized keys and values that did not fit their option, each of which
---already fell back to its default rather than breaking `setup()`.
---@internal
local function check_config()
  vim.health.start("open: setup() options")
  local ok, cfg_mod = pcall(require, "open.config")
  if not ok or type(cfg_mod.issues) ~= "function" then
    vim.health.info("config not available (run setup() first)")
    return
  end
  local setup_issues = cfg_mod.issues()
  if #setup_issues == 0 then
    vim.health.ok("no unknown keys, nothing invalid")
    return
  end
  for _, msg in ipairs(setup_issues) do
    vim.health.warn(msg)
  end
end

---Report the office_open auto-redirect config.
---@internal
local function check_office_open()
  vim.health.start("open: office document auto-redirect")
  local ok, cfg_mod = pcall(require, "open.config")
  if not ok then
    vim.health.info("config not available (run setup() first)")
    return
  end
  local cfg = cfg_mod.get().office_open or {}
  if not cfg.enabled then
    vim.health.info("disabled (office_open.enabled = false)")
    return
  end
  local extensions = cfg.extensions or {}
  if #extensions == 0 then
    vim.health.warn(
      "enabled but office_open.extensions is empty — nothing is redirected",
      { "Set office_open.extensions in setup()" }
    )
    return
  end
  vim.health.ok("redirecting to system app on read: " .. table.concat(
    vim.tbl_map(function(e)
      return "." .. e
    end, extensions),
    ", "
  ))
  if vim.fn.exists("#zip#BufReadCmd") == 1 or vim.fn.exists("#nvim.zip#BufReadCmd") == 1 then
    vim.health.info(
      "Neovim's archive view is replaced for these extensions (it keeps .zip, .jar, ...)"
    )
  end
end

---Report the optional plugins open.nvim can hand off to. Never a warning: each
---one only widens what open.nvim can do, and every call site has a fallback.
---@internal
local function check_soft_dependencies()
  vim.health.start("open: optional dependencies")
  local deps = {
    {
      name = "images.nvim",
      mod = "images",
      found = "the image handler shows images in the terminal",
      missing = "the image handler opens images in the system application",
    },
    {
      name = "urlview.nvim",
      mod = "urlview.actions",
      found = "the open_in_browser action can be registered (open.integrations.urlview)",
      missing = "open.integrations.urlview is unavailable",
    },
    {
      name = "telescope.nvim",
      mod = "telescope",
      found = "open.integrations.telescope can list the handlers in a Telescope picker",
      missing = "open.integrations.telescope is unavailable",
    },
  }
  for _, dep in ipairs(deps) do
    if pcall(require, dep.mod) then
      vim.health.ok(dep.name .. " found: " .. dep.found)
    else
      vim.health.info(dep.name .. " not installed: " .. dep.missing)
    end
  end
end

---List every handler registered in `open.registry`.
---@internal
local function check_handlers()
  vim.health.start("open: registered handlers")
  local ok, reg = pcall(require, "open.registry")
  if not ok then
    vim.health.info("registry not available (run setup() first)")
    return
  end
  local keys = reg.list_keys()
  if #keys == 0 then
    vim.health.info("no handlers registered (call require('open').setup())")
    return
  end
  for _, h in ipairs(reg.list()) do
    vim.health.ok(string.format("%-14s  %s", h.key, h.desc))
  end
end

---Entry point for `:checkhealth open`.
function M.check()
  check_neovim()
  check_lib_nvim()
  check_platform()
  check_executables()
  check_config()
  check_office_open()
  check_soft_dependencies()
  check_handlers()

  -- The declared external tools (docs/install.json), reported out of the
  -- spec rather than listed a second time by hand. Silent when lib.nvim.deps
  -- is absent (an older lib.nvim) or this plugin ships no spec.
  local ok_deps, deps_health = pcall(require, "lib.nvim.deps.health")
  if ok_deps then
    vim.health.start("open.nvim: declared tools (lib.nvim.deps)")
    deps_health.report_for("open.nvim")
  end

  -- Guarded for the same reason the lib.nvim check above exists: without
  -- lib.nvim this require throws, and `:checkhealth` would abort right here —
  -- on exactly the machine whose report says the dependency is missing, so
  -- the user would never get to read the diagnosis they came for.
  local ok_composer, composer = pcall(require, "lib.nvim.bindings.usercmd.composer")
  if ok_composer then composer.checkhealth("Open") end
end

return M
