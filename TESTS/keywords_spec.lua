-- Test code: when something here comes back nil this file must crash and
-- name it, not silently pass.
---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/keywords_spec.lua — open.keywords: the built-in scope-keyword table
-- and its resolver functions. features_spec.lua only exercises the override
-- path (a user function returning nil); this spec covers M.builtin()'s own
-- shape and the capture() memoization the dynamic resolvers share, without
-- ever spawning a real subprocess (vim.system is stubbed throughout).

return function(H)
  local keywords = require("open.keywords")
  local platform = require("open.platform").get()

  -- builtin(): static entries are expanded strings ----------------------------
  do
    local kw = keywords.builtin()
    H.eq(type(kw.zshrc), "string", "zshrc is a plain expanded path")
    H.contains(kw.zshrc:gsub("\\", "/"), ".zshrc", "zshrc points at the right filename")
    H.eq(type(kw.vimrc), "string", "vimrc is a plain expanded path")
    H.eq(type(kw.gitconfig), "string", "gitconfig is a plain expanded path")
  end

  -- builtin(): dynamic entries are resolver functions -------------------------
  do
    local kw = keywords.builtin()
    H.eq(type(kw.pwsh_profile), "function", "pwsh_profile is a lazily-called resolver")
    H.eq(type(kw.nvim_init), "function", "nvim_init is a lazily-called resolver")
    H.eq(type(kw.hosts), "function", "hosts is a lazily-called resolver")
  end

  -- builtin(): platform-gated entries only appear on their platform ----------
  do
    local kw = keywords.builtin()
    if platform.is_win then
      H.eq(type(kw.wslconfig), "string", "wslconfig appears on native Windows")
    else
      H.falsy(kw.wslconfig, "wslconfig absent off Windows")
    end
    if platform.is_wsl then
      H.eq(kw.wsl_conf, "/etc/wsl.conf", "wsl_conf appears under WSL")
    else
      H.falsy(kw.wsl_conf, "wsl_conf absent outside WSL")
    end
  end

  -- pwsh_profile: no subprocess is spawned when neither exe is on PATH -------
  do
    local orig_exe = vim.fn.executable
    vim.fn.executable = function()
      return 0
    end
    local orig_system = vim.system
    local spawned = false
    vim.system = function(...)
      spawned = true
      return orig_system(...)
    end

    H.falsy(keywords.builtin().pwsh_profile(), "no pwsh/powershell on PATH resolves to nil")
    H.falsy(spawned, "the resolver returns before ever touching vim.system")

    vim.fn.executable = orig_exe
    vim.system = orig_system
  end

  -- resolve_gitmessage: capture() memoizes a successful lookup ----------------
  do
    local orig_system = vim.system
    local calls = 0
    vim.system = function()
      calls = calls + 1
      return {
        wait = function()
          return { code = 0, stdout = "tmpl-path\n" }
        end,
      }
    end

    local kw = keywords.builtin()
    local first = kw.gitmessage()
    local second = kw.gitmessage()

    H.eq(first, "tmpl-path", "capture() trims the subprocess stdout")
    H.eq(first, second, "the memoized result is stable across repeated calls")
    H.eq(calls, 1, "the underlying command runs exactly once, not once per call")

    vim.system = orig_system
  end

  -- resolve_gitignore_global: a failed lookup is memoized too, then falls
  -- back to the first existing candidate path instead of erroring ------------
  do
    local orig_system = vim.system
    local calls = 0
    vim.system = function()
      calls = calls + 1
      return {
        wait = function()
          return { code = 1, stdout = "" }
        end,
      }
    end

    local kw = keywords.builtin()
    local first = kw.gitignore_global()
    local second = kw.gitignore_global()

    H.eq(type(first), "string", "a failed git-config lookup still falls back to a plain path")
    H.eq(first, second, "the memoized failure is stable across repeated calls")
    H.eq(calls, 1, "a failed lookup is cached too, not retried on every call")

    vim.system = orig_system
  end

  -- a command that hangs is cut off: a warning, no path, nothing cached -------
  do
    local orig_mod, orig_notify = package.loaded["open.keywords"], package.loaded["lib.nvim.notify"]
    local orig_system, orig_exe = vim.system, vim.fn.executable
    package.loaded["open.keywords"] = nil -- a fresh capture cache

    local warnings, limits, calls = {}, {}, 0
    package.loaded["lib.nvim.notify"] = {
      create = function()
        return {
          warn = function(message)
            warnings[#warnings + 1] = message
          end,
        }
      end,
    }
    vim.fn.executable = function()
      return 1
    end

    -- what wait(ms) gives back for a killed command, and for one whose pipes never close
    local answer = { code = 124, signal = 9, stdout = "/half/an/ans" }
    vim.system = function()
      calls = calls + 1
      return {
        wait = function(_, ms)
          limits[#limits + 1] = ms or false
          return answer
        end,
      }
    end

    local ok, err = pcall(function()
      local kw = require("open.keywords").builtin()
      for _, name in ipairs({ "pwsh_profile", "gitignore_global", "gitmessage" }) do
        H.eq(kw[name](), nil, name .. ": a timeout gives no path, neither half nor fallback")
        H.ok(limits[#limits], name .. ": the wait has a time limit")
      end
      H.eq(#warnings, 3, "each timeout is reported")
      H.contains(warnings[3], "commit.template", "the warning names the command")

      answer = nil
      H.eq(kw.gitmessage(), nil, "no result at all counts as a timeout")

      answer = { code = 0, signal = 0, stdout = "tmpl-path\n" }
      H.eq(kw.gitmessage(), "tmpl-path", "a timeout is not cached, the next use asks again")
      H.eq(calls, 5, "every use after a timeout started the command")
    end)

    package.loaded["open.keywords"], package.loaded["lib.nvim.notify"] = orig_mod, orig_notify
    vim.system, vim.fn.executable = orig_system, orig_exe
    if not ok then error(err, 0) end
  end

  -- pwsh_profile: an umlaut in the path arrives as UTF-8 --------------------
  do
    local util = require("open.util")
    local orig_mod = package.loaded["open.keywords"]
    local orig_system, orig_exe, orig_program = vim.system, vim.fn.executable, util.system_program
    package.loaded["open.keywords"] = nil -- a fresh capture cache

    local utf8 = "C:\\Users\\J\195\188rgen\\profile.ps1"
    -- no PowerShell is started. The stand-in answers as it does: in the console's code page (CP850, where the umlaut
    -- is the byte 129) unless the command writes the bytes of UTF-8 itself
    vim.system = function(argv)
      local script = argv[#argv]
      local as_utf8 = script:find("UTF8.GetBytes", 1, true)
        and script:find("OpenStandardOutput", 1, true)
      return {
        wait = function()
          return {
            code = 0,
            signal = 0,
            stdout = as_utf8 and utf8 or (utf8:gsub("\195\188", "\129")),
          }
        end,
      }
    end
    vim.fn.executable = function()
      return 1
    end
    util.system_program = function(name)
      return name
    end

    local ok, result = pcall(function()
      return require("open.keywords").builtin().pwsh_profile()
    end)

    package.loaded["open.keywords"] = orig_mod
    vim.system, vim.fn.executable, util.system_program = orig_system, orig_exe, orig_program
    H.ok(ok, tostring(result))
    H.eq(result, utf8, "the path of the profile is not mangled")
  end

  -- on Windows nushell and Alacritty read below %APPDATA%, not ~/.config --------
  do
    local platform_mod = require("open.platform")
    local orig_get, orig_appdata, orig_xdg =
      platform_mod.get, vim.env.APPDATA, vim.env.XDG_CONFIG_HOME

    local ok, err = pcall(H.tmpdir, function(dir)
      local is_win = true
      platform_mod.get = function()
        return { is_win = is_win }
      end
      vim.env.APPDATA, vim.env.XDG_CONFIG_HOME = dir, nil

      local function path(value)
        return (value:gsub("\\", "/"))
      end

      local kw = keywords.builtin()
      H.eq(path(kw.nushell_config), dir .. "/nushell/config.nu", "nushell")
      H.eq(
        path(kw.alacritty_conf()),
        dir .. "/alacritty/alacritty.toml",
        "alacritty, with no file yet: the .toml is the one to write"
      )
      H.write(dir .. "/alacritty/alacritty.yml", "")
      H.eq(path(kw.alacritty_conf()), dir .. "/alacritty/alacritty.yml", "alacritty, an old .yml")

      vim.env.XDG_CONFIG_HOME = "C:/xdg"
      kw = keywords.builtin()
      H.eq(kw.nushell_config, "C:/xdg/nushell/config.nu", "nushell reads $XDG_CONFIG_HOME when set")
      H.eq(path(kw.alacritty_conf()), dir .. "/alacritty/alacritty.yml", "alacritty does not")

      is_win, vim.env.XDG_CONFIG_HOME = false, nil
      H.contains(
        path(keywords.builtin().nushell_config),
        "/.config/nushell/config.nu",
        "elsewhere it stays ~/.config"
      )
    end)

    platform_mod.get, vim.env.APPDATA, vim.env.XDG_CONFIG_HOME = orig_get, orig_appdata, orig_xdg
    if not ok then error(err, 0) end
  end

  -- a file written at the old place on Windows is still found -----------------
  do
    local platform_mod = require("open.platform")
    local orig_get, orig_appdata, orig_xdg =
      platform_mod.get, vim.env.APPDATA, vim.env.XDG_CONFIG_HOME
    local orig_home, orig_profile = vim.env.HOME, vim.env.USERPROFILE

    local ok, err = pcall(H.tmpdir, function(dir)
      platform_mod.get = function()
        return { is_win = true }
      end
      vim.env.APPDATA, vim.env.XDG_CONFIG_HOME = dir .. "/roaming", nil
      vim.env.HOME, vim.env.USERPROFILE = dir .. "/home", dir .. "/home"
      vim.fn.mkdir(dir .. "/home/.config/nushell", "p")
      vim.fn.mkdir(dir .. "/home/.config/alacritty", "p")
      H.write(dir .. "/home/.config/nushell/config.nu", "")
      H.write(dir .. "/home/.config/alacritty/alacritty.toml", "")

      local function path(value)
        return (value:gsub("\\", "/"))
      end
      local kw = keywords.builtin()
      H.contains(path(kw.nushell_config), "/home/.config/nushell/config.nu", "nushell, old place")
      H.contains(
        path(kw.alacritty_conf()),
        "/home/.config/alacritty/alacritty.toml",
        "alacritty, old place"
      )

      vim.fn.mkdir(dir .. "/roaming/nushell", "p")
      H.write(dir .. "/roaming/nushell/config.nu", "")
      H.contains(
        path(keywords.builtin().nushell_config),
        "/roaming/nushell/config.nu",
        "the file below %APPDATA% goes first"
      )
    end)

    platform_mod.get, vim.env.APPDATA, vim.env.XDG_CONFIG_HOME = orig_get, orig_appdata, orig_xdg
    vim.env.HOME, vim.env.USERPROFILE = orig_home, orig_profile
    if not ok then error(err, 0) end
  end

  -- resolve_pip_conf (Windows): an unset APPDATA does not throw (LUA-16) -----
  -- vim.fn.getenv() returns vim.NIL (userdata) for an unset variable, not
  -- Lua nil, so a bare `or ""` guard on it never fires.
  if platform.is_win then
    local orig_appdata = vim.env.APPDATA
    vim.env.APPDATA = nil

    local ok, result = pcall(function()
      return keywords.builtin().pip_conf()
    end)

    vim.env.APPDATA = orig_appdata

    H.ok(ok, "pip_conf does not throw when APPDATA is unset: " .. tostring(result))
    H.eq(
      result,
      "\\pip\\pip.ini",
      "falls back to a bare relative path, not vim.NIL concatenated in"
    )
  end

  -- setup() wires builtin() into config.get().keywords ------------------------
  do
    require("open").setup({})
    local cfg_kw = require("open.config").get().keywords
    H.eq(type(cfg_kw.zshrc), "string", "config.setup() pulls in the built-in keyword table")
  end
end
