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
end
