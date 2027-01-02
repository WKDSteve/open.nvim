---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/planted_program_spec.lua — a file of the current folder is never started in place of a program of the system.
-- Windows looks for a bare name in the current folder first, so a cloned project could bring its own `rundll32.exe`,
-- `notepad.exe`, `chrome.exe` or `git.exe`. Nothing is started here: the starts are only recorded.

return function(H)
  require("open").setup({})
  local platform = require("open.platform")
  local registry = require("open.registry")
  local util = require("open.util")
  local windows_host = vim.fn.has("win32") == 1

  H.tmpdir(function(dir)
    local real = {
      get = platform.get,
      exepath = vim.fn.exepath,
      executable = vim.fn.executable,
      getenv = vim.uv.os_getenv,
      cwd = vim.fn.getcwd(),
      system_program = util.system_program,
    }
    for _, name in ipairs({ "rundll32.exe", "notepad.exe", "chrome.exe", "firefox.cmd", "git.exe" }) do
      H.write(dir .. "/" .. name, "")
    end

    local ok, err = pcall(H.no_launch, function(seen)
      vim.uv.chdir(dir)
      platform.get = function()
        return { is_win = true }
      end
      -- what `exepath` answers with `'shell'` set to cmd.exe, the default on Windows
      vim.fn.exepath = function(name)
        return name == "chrome" and (vim.fn.getcwd() .. "/chrome.EXE") or ""
      end
      vim.fn.executable = function()
        return 0
      end
      vim.uv.os_getenv = function()
        return nil
      end

      local ctx = { text = "https://example.com/?a=1", is_url = true, is_path = false }

      H.falsy(registry.dispatch("chrome", ctx), "`start chrome` would run the chrome.exe here")
      H.falsy(registry.dispatch("firefox", ctx), "`start firefox` would run the firefox.cmd here")
      H.eq(#seen, 0, "neither was started")

      H.ok(registry.dispatch("edge", ctx), "a name that is not in the folder goes to `start`")
      H.eq(#seen, 1, "one start")
      H.eq(seen[1][1]:match("[^/\\]+$"):lower(), "cmd.exe", "through cmd.exe")

      -- no cmd.exe to be found: never the bare name, which the folder could answer
      local found = util.system_program
      util.system_program = function()
        return nil
      end
      H.falsy(registry.dispatch("edge", ctx), "no cmd.exe found")
      H.eq(#seen, 1, "the bare name is not started")
      util.system_program = found

      ---A full path that is not one into the project.
      local function of_the_system(program, label)
        local path = program:gsub("\\", "/")
        H.ok(path:find("^%a:/"), label .. " is named by its full path: " .. program)
        H.falsy(path:lower():find(dir:lower(), 1, true), label .. " is not the one of the folder")
      end

      if windows_host then
        of_the_system(seen[1][1], "cmd.exe")
        H.ok(registry.dispatch("browser", ctx), "the default browser")
        of_the_system(seen[#seen][1], "rundll32.exe")
        H.ok(registry.dispatch("notepad", { text = "word" }), "notepad")
        of_the_system(seen[#seen][1], "notepad.exe")

        local before = #seen
        require("open.keywords").builtin().gitmessage()
        -- no git on this machine: nothing may be started at all
        if #seen > before then of_the_system(seen[#seen][1], "git") end
      end
    end)

    platform.get, vim.fn.exepath, vim.fn.executable = real.get, real.exepath, real.executable
    vim.uv.os_getenv, util.system_program = real.getenv, real.system_program
    vim.uv.chdir(real.cwd)
    if not ok then error(err, 0) end
  end)

  -- a program that is only in the current folder is not installed, though `executable()` says so --------------
  if windows_host then
    H.tmpdir(function(dir)
      local name = "open_planted_only_here"
      H.write(dir .. "/" .. name .. ".cmd", "")
      local cwd, shell = vim.fn.getcwd(), vim.o.shell
      -- `executable()` looks here with cmd.exe as 'shell' (the default on Windows), and not with the variable that
      -- the editor of a Claude session sets
      local opt_out = vim.env.NoDefaultCurrentDirectoryInExePath
      vim.o.shell = "cmd.exe"
      vim.env.NoDefaultCurrentDirectoryInExePath = nil
      vim.uv.chdir(dir)
      local ok, err = pcall(function()
        H.eq(vim.fn.executable(name), 1, "the gap: executable() counts the file of the folder")
        H.eq(util.find_exec({ name }), nil, "find_exec does not")
        H.eq(
          util.find_exec({ name, "cmd" }),
          "cmd",
          "the next candidate of the search path is taken"
        )
      end)
      vim.uv.chdir(cwd)
      vim.env.NoDefaultCurrentDirectoryInExePath, vim.o.shell = opt_out, shell
      if not ok then error(err, 0) end
    end)
  end

  -- :checkhealth asks the same way
  do
    local lib = require("lib.nvim.cross.executable")
    local real = { installed = lib.installed, get = platform.get, health = vim.health }
    local warned = {}
    lib.installed = function()
      return false
    end
    platform.get = function()
      return { is_win = true }
    end
    vim.health = setmetatable({
      start = function() end,
      ok = function() end,
      info = function() end,
      error = function() end,
      warn = function(msg)
        warned[#warned + 1] = msg
      end,
    }, { __index = real.health })
    local ok, err = pcall(require("open.health").check)
    lib.installed, platform.get, vim.health = real.installed, real.get, real.health
    if not ok then error(err, 0) end
    H.ok(
      table.concat(warned, "\n"):find("notepad.exe not on PATH", 1, true),
      "health says a program that is not installed is missing"
    )
  end

  -- :Open terminal ------------------------------------------------------------
  -- `:terminal` starts 'shell' in the target's folder: a bare name must not be answered from there.
  if not windows_host then
    print("n/a  the shell is looked up in the current folder on Windows alone")
    return
  end

  H.tmpdir(function(dir)
    local target, bin = dir .. "/project", dir .. "/bin"
    for _, file in ipairs({ target .. "/cmd.exe", target .. "/own-sh.exe", bin .. "/own-sh.exe" }) do
      H.write(file, "")
    end
    local ctx = { text = target, path = target, is_url = false, is_path = true }
    local real_cmd, real_v, shell, path = vim.cmd, vim.v, vim.o.shell, vim.env.PATH
    local cwd = vim.uv.cwd()
    local started, buf

    -- no shell is started: a terminal without a process stands in for `:terminal`
    vim.cmd = setmetatable({}, {
      __index = real_cmd,
      __call = function(_, cmd)
        if cmd == "terminal" then
          started = vim.o.shell
          real_cmd("enew")
          buf = vim.api.nvim_get_current_buf()
          vim.api.nvim_open_term(buf, {})
        elseif cmd ~= "startinsert" then
          real_cmd(cmd)
        end
      end,
    })

    ---@param value string  'shell' of the user
    ---@return boolean ok
    local function open(value)
      vim.o.shell, started = value, nil
      local ok = registry.dispatch("terminal", ctx)
      H.eq(vim.o.shell, value, "'shell' is the user's again")
      return ok
    end

    ---@return string
    local function program()
      return started:match('^"([^"]+)"') or started
    end

    ---@param status integer
    ---@return boolean closed
    local function ends_with(status)
      vim.v = setmetatable({ event = { status = status } }, { __index = real_v })
      vim.api.nvim_exec_autocmds("TermClose", { buffer = buf, data = { pos = 0 } })
      vim.v = real_v
      return not vim.api.nvim_buf_is_valid(buf)
    end

    local ok, err = pcall(function()
      vim.env.PATH = "." .. ";" .. bin .. ";" .. path

      H.ok(open("cmd.exe"), "the shell of Windows")
      H.ok(program():find("^%a:/"), "named by its full path: " .. started)
      H.falsy(program():lower():find(target:lower(), 1, true), "not the cmd.exe of the folder")
      H.falsy(ends_with(1), "a shell that fails stays to be read")
      real_cmd("close")

      H.ok(open("own-sh -l"), "a shell of the search path")
      H.eq(
        vim.fs.normalize(program()):lower(),
        (bin .. "/own-sh.exe"):lower(),
        "the one of the search path, not the one of the folder"
      )
      H.eq(started:match('^"[^"]+"(.*)$'), " -l", "its arguments stay")
      H.ok(ends_with(0), "a shell that ends well takes its buffer along, as Neovim does")

      local windows = #vim.api.nvim_list_wins()
      H.falsy(open("no-such-shell"), "a shell in no folder of the search path")
      H.eq(started, nil, "is not started")
      H.eq(#vim.api.nvim_list_wins(), windows, "and no window opens")

      local full = '"' .. bin .. '/own-sh.exe" -l'
      H.ok(open(full), "a shell named by its path")
      H.eq(started, full, "stays as it is written")
      real_cmd("close")
    end)

    vim.cmd, vim.v, vim.env.PATH = real_cmd, real_v, path
    vim.o.shell = shell
    vim.uv.chdir(cwd)
    if not ok then error(err, 0) end
  end)
end
