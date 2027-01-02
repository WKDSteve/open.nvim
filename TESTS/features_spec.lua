-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil, duplicate-set-field, redundant-parameter
--
-- The stdlib and module fields replaced below are test doubles: each one is
-- swapped for the length of a single case and restored right after.
-- The `redundant-parameter` is the same thing seen from the other side:
-- `vim.system` takes three arguments at runtime (verified) and the shipped
-- meta declares two, so a faithful double reads as one too many.
-- TESTS/features_spec.lua — roadmap features added after the initial
-- usrcmds/viewer suite: custom_handlers, git scope, filemanager reveal,
-- context cache.

return function(H)
  -- custom_handlers -----------------------------------------------------
  do
    local registry = require("open.registry")
    local seen = false

    require("open").setup({
      custom_handlers = {
        {
          key = "test_custom_handler",
          desc = "test handler",
          run = function()
            seen = true
            return true
          end,
        },
      },
    })

    local h = registry.get("test_custom_handler")
    H.ok(h, "custom_handlers entry registered in the registry")
    H.eq(h.desc, "test handler", "custom handler desc preserved")

    registry.dispatch("test_custom_handler", { text = "x", is_url = false, is_path = false })
    H.ok(seen, "custom handler's run() was invoked via dispatch")
  end

  -- setup(): a handler module that fails to require() is reported, not
  -- swallowed, and does not stop the rest of the loop (PRIN-20) --------------
  -- registry.register is stubbed to observe exactly what THIS setup() call
  -- attempts to register, independent of what earlier specs already left in
  -- the shared, never-reset registry.
  do
    local orig_loaded = package.loaded["open.handlers.notepad"]
    local orig_preload = package.preload["open.handlers.notepad"]
    package.loaded["open.handlers.notepad"] = nil
    package.preload["open.handlers.notepad"] = function()
      error("simulated: handler module failed to load")
    end

    local registry = require("open.registry")
    local orig_register = registry.register
    local registered_keys = {}
    registry.register = function(h)
      registered_keys[#registered_keys + 1] = h.key
      return true
    end

    local messages = {}
    local orig_notify = vim.notify
    vim.notify = function(msg)
      messages[#messages + 1] = msg
    end

    require("open").setup({ handlers = { "notepad", "browser" } })

    vim.notify = orig_notify
    registry.register = orig_register
    package.preload["open.handlers.notepad"] = orig_preload
    package.loaded["open.handlers.notepad"] = orig_loaded

    local all_msgs = table.concat(messages, "\n")
    H.contains(all_msgs, "notepad", "the failing handler module is named in a notification")
    H.contains(all_msgs, "failed to load", "the require() failure itself is reported")

    H.falsy(
      vim.tbl_contains(registered_keys, "notepad"),
      "the module that failed to load registered nothing"
    )
    H.ok(
      vim.tbl_contains(registered_keys, "browser"),
      "a later handler module in the list still registers"
    )

    require("open").setup({})
  end

  -- setup(): a register_all() that throws is reported, not swallowed
  -- (PRIN-20) -----------------------------------------------------------
  do
    local orig_loaded = package.loaded["open.handlers.image"]
    package.loaded["open.handlers.image"] = {
      register_all = function()
        error("simulated: register_all failed")
      end,
    }

    local registry = require("open.registry")
    local orig_register = registry.register
    local registered_keys = {}
    registry.register = function(h)
      registered_keys[#registered_keys + 1] = h.key
      return true
    end

    local messages = {}
    local orig_notify = vim.notify
    vim.notify = function(msg)
      messages[#messages + 1] = msg
    end

    local ok = pcall(require("open").setup, { handlers = { "image", "browser" } })

    vim.notify = orig_notify
    registry.register = orig_register
    package.loaded["open.handlers.image"] = orig_loaded

    H.ok(ok, "a throwing register_all() does not abort setup() itself")
    local all_msgs = table.concat(messages, "\n")
    H.contains(all_msgs, "image", "the failing handler module is named in a notification")
    H.contains(all_msgs, "register_all", "the register_all() failure itself is reported")
    H.ok(
      vim.tbl_contains(registered_keys, "browser"),
      "a later handler module in the list still registers"
    )

    require("open").setup({})
  end

  -- terminal handler --------------------------------------------------------
  do
    H.tmpdir(function(dir)
      local terminal = require("open.handlers.terminal")
      local registered
      terminal.register_all(function(h)
        registered = h
        return true
      end)
      H.eq(registered.key, "terminal", "terminal handler registers under key 'terminal'")

      local win_count_before = #vim.api.nvim_list_wins()

      -- no shell is started: a terminal without a process stands in for `:terminal`
      local real_cmd = vim.cmd
      vim.cmd = setmetatable({}, {
        __index = real_cmd,
        __call = function(_, cmd)
          if cmd == "terminal" then
            real_cmd("enew")
            vim.api.nvim_open_term(0, {})
          elseif cmd ~= "startinsert" then
            real_cmd(cmd)
          end
        end,
      })
      local ran, ok = pcall(registered.run, { text = dir, is_url = false, is_path = true })
      vim.cmd = real_cmd
      H.ok(ran and ok, "terminal handler run() succeeds for an existing directory")
      H.eq(vim.bo.buftype, "terminal", "terminal handler opens a :terminal buffer")

      local ok_url =
        registered.run({ text = "https://example.com", is_url = true, is_path = false })
      H.falsy(ok_url, "terminal handler rejects a URL context")

      vim.cmd("bwipeout!")
      if #vim.api.nvim_list_wins() > win_count_before then vim.cmd("close") end
    end)
  end

  -- filemanager / nvim_internal (split) / terminal: none of them run
  -- vim.fn.expand() on context text -- a backtick span there must not risk
  -- a &shell command substitution (SEC-34) -----------------------------------
  do
    local payload = "`echo sec34`"
    local orig_expand = vim.fn.expand
    local seen = 0
    vim.fn.expand = function(x, ...)
      if x == payload then seen = seen + 1 end
      return orig_expand(x, ...)
    end

    -- Only the expand() calls matter here: no handler may spawn for real (on WSL the filemanager handler would run
    -- `wslpath` on the payload, on Windows PowerShell), so the process exits are stubbed for the block.
    local run = require("lib.nvim.cross.run")
    local wslpath = require("lib.nvim.cross.fs.wslpath")
    local orig_run_detached, orig_system, orig_to_win = run.run_detached, vim.system, wslpath.to_win
    run.run_detached = function()
      return true
    end
    vim.system = function(_cmd, _opts, on_exit)
      local result = { code = 0, signal = 0, stdout = "", stderr = "" }
      if on_exit then on_exit(result) end
      return {
        wait = function()
          return result
        end,
      }
    end
    wslpath.to_win = function()
      return nil
    end

    local fm_h
    require("open.handlers.filemanager").register_all(function(h)
      fm_h = h
      return true
    end)
    fm_h.run({ text = payload, is_url = false, is_path = false })

    local split_h
    require("open.handlers.nvim_internal").register_all(function(h)
      if h.key == "split" then split_h = h end
      return true
    end)
    split_h.run({ text = payload, is_url = false, is_path = false })

    local term_h
    require("open.handlers.terminal").register_all(function(h)
      term_h = h
      return true
    end)
    term_h.run({ text = payload, is_url = false, is_path = false })

    vim.fn.expand = orig_expand
    run.run_detached, vim.system, wslpath.to_win = orig_run_detached, orig_system, orig_to_win
    H.eq(seen, 0, "no handler ever calls vim.fn.expand() with the raw context text")
  end

  -- keymaps -------------------------------------------------------------
  do
    require("open").setup({
      keymaps = {
        open_default = "zzootest",
        open_browser = "zzobtest",
        open_manager = "zzoftest",
        bogus_name = "zzoxtest",
      },
    })

    local function mapped_rhs(lhs)
      for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
        if m.lhs == lhs then return m.rhs end
      end
      return nil
    end

    H.eq(mapped_rhs("zzootest"), "<Cmd>Open<CR>", "open_default keymap maps to :Open")
    H.eq(
      mapped_rhs("zzobtest"),
      "<Cmd>Open browser<CR>",
      "open_browser keymap maps to :Open browser"
    )
    H.eq(
      mapped_rhs("zzoftest"),
      "<Cmd>Open filemanager<CR>",
      "open_manager keymap maps to :Open filemanager"
    )
    H.falsy(mapped_rhs("zzoxtest"), "unknown keymaps.* name registers nothing")

    vim.keymap.del("n", "zzootest")
    vim.keymap.del("n", "zzobtest")
    vim.keymap.del("n", "zzoftest")
  end

  -- brave / opera browser handlers -----------------------------------------
  do
    require("open").setup({})
    local registry = require("open.registry")

    local brave = registry.get("brave")
    H.ok(brave, "brave handler registered")
    H.eq(brave.desc, "Open in Brave", "brave handler desc")

    local opera = registry.get("opera")
    H.ok(opera, "opera handler registered")
    H.eq(opera.desc, "Open in Opera", "opera handler desc")
  end

  -- filemanager reveal option ----------------------------------------------
  do
    require("open").setup({ filemanager = { reveal = false } })
    H.eq(
      require("open.config").get().filemanager.reveal,
      false,
      "filemanager.reveal is configurable"
    )

    require("open").setup({})
    H.eq(
      require("open.config").get().filemanager.reveal,
      true,
      "filemanager.reveal defaults to true"
    )

    H.tmpdir(function(dir)
      local file = dir .. "/reveal_test.txt"
      H.write(file, "x")

      local filemanager = require("open.handlers.filemanager")
      local registered
      filemanager.register_all(function(h)
        registered = h
        return true
      end)

      -- The dispatch moved into lib.nvim.cross.reveal_in_fm, so the spawn to
      -- intercept is that module's. It has two exits, chosen at runtime: when
      -- PowerShell + win_reveal.ps1 are available (true on Windows CI), it
      -- calls its own local spawn_helper(), which invokes vim.system()
      -- directly and never touches lib.nvim.cross.run.run_detached — see
      -- spawn_helper's doc comment for why. Elsewhere (no helper, macOS,
      -- Linux, an explicit filemanager.command override) it does go through
      -- run.run_detached. Patch both so the test captures the command
      -- whichever exit fires.
      local run = require("lib.nvim.cross.run")
      local orig_run_detached = run.run_detached
      local orig_vim_system = vim.system
      local seen_cmd

      run.run_detached = function(cmd)
        seen_cmd = cmd
        return true
      end

      vim.system = function(cmd, _opts, on_exit)
        seen_cmd = cmd
        local result = { code = 0, signal = 0, stdout = "", stderr = "" }
        if on_exit then on_exit(result) end
        return {
          wait = function()
            return result
          end,
        }
      end

      -- Under WSL the dispatch first converts the target with `wslpath -w`, a process of its own; answer it here so
      -- seen_cmd holds the reveal command and not the conversion (lib.nvim.cross.fs.wslpath is a table of
      -- functions that reveal_in_fm looks up at call time).
      local wslpath = require("lib.nvim.cross.fs.wslpath")
      local orig_to_win = wslpath.to_win
      wslpath.to_win = function(p)
        local win = p:gsub("/", "\\")
        return "C:\\fake" .. win
      end

      require("open").setup({ filemanager = { reveal = true } })
      registered.run({ text = file, is_url = false, is_path = true })
      local reveal_cmd = table.concat(seen_cmd, " ")

      require("open").setup({ filemanager = { reveal = false } })
      registered.run({ text = file, is_url = false, is_path = true })
      local navigate_cmd = table.concat(seen_cmd, " ")

      run.run_detached = orig_run_detached
      vim.system = orig_vim_system
      wslpath.to_win = orig_to_win

      -- Whether the two settings can differ at all is a property of the host.
      -- Windows (explorer /select,<file> vs. explorer <dir>) and macOS
      -- (`open -R <file>` vs. `open <dir>`) always differ. Linux only differs
      -- when a select-capable file manager is installed: with nothing but
      -- xdg-open on PATH -- the normal state of a CI runner -- reveal = true
      -- degrades to opening the parent directory by design (see
      -- lib.nvim.cross.reveal_in_fm's LINUX_MANAGERS table), which is exactly
      -- what reveal = false does. Asserting a difference there would be
      -- asserting that the runner has a desktop installed. WSL is not that
      -- Linux: lib.nvim hands the target to explorer.exe through `wslpath -w`
      -- there, which selects a file like on Windows, so it is asked with the
      -- same detection lib.nvim uses (a WSL kernel without interop is Linux).
      local can_select = true
      local is_wsl = require("lib.nvim.cross.platform.is_wsl")()
      if not is_wsl and vim.fn.has("unix") == 1 and vim.fn.has("mac") == 0 then
        can_select = false
        for _, mgr in ipairs({ "nautilus", "nemo", "dolphin", "thunar", "caja" }) do
          if vim.fn.executable(mgr) == 1 then
            can_select = true
            break
          end
        end
      end

      if can_select then
        H.ok(
          reveal_cmd ~= navigate_cmd,
          "filemanager.reveal=true and reveal=false build different commands for a file target"
        )
      else
        H.eq(
          reveal_cmd,
          navigate_cmd,
          "without a select-capable file manager, reveal=true degrades to reveal=false"
        )
      end

      -- The macOS commands on every host: testing.fake_programs puts a recording `open` first on the PATH and
      -- makes lib.nvim.cross.platform answer "macOS", so the real dispatch and the real spawn run and only the
      -- program at the end is a stand-in. It proves the command line, not what Finder does with it.
      -- testing.nvim is the runner of this suite, so its module is always there: a plain require, a missing one is
      -- an error instead of silently skipping these checks.
      local fake_programs = require("testing.fake_programs")
      -- lib.nvim caches its WSL answer, so faking "macOS" does not reach a WSL host's dispatch: n/a there.
      -- vim.fn.has("wsl") is no substitute, it can be 0 where lib.nvim (rightly) sees WSL.
      if is_wsl then
        print("n/a  features_spec: the macOS reveal commands cannot be faked on a WSL host")
      else
        local fake = fake_programs.new({ "open" })
        local function reveal(on)
          fake:reset()
          require("open").setup({ filemanager = { reveal = on } })
          fake:as("macos", function()
            fake:with_path(function()
              registered.run({ text = file, is_url = false, is_path = true })
              vim.wait(10000, function()
                return #fake:calls("open") > 0
              end, 20)
            end)
          end)
          local c = fake:calls("open")[1]
          return c and c.argv or {}
        end
        local selected = reveal(true)
        H.eq(selected[1], "-R", "macOS: reveal=true runs `open -R`")
        H.ok(
          (selected[2] or ""):find("reveal_test.txt", 1, true) ~= nil,
          "macOS: ... on the file itself (" .. table.concat(selected, " ") .. ")"
        )
        local opened = reveal(false)
        H.eq(#opened, 1, "macOS: reveal=false runs `open <dir>`, one argument")
        H.ok(
          opened[1] ~= nil and opened[1]:find("reveal_test.txt", 1, true) == nil,
          "macOS: ... on the folder, not the file (" .. table.concat(opened, " ") .. ")"
        )
        require("open").setup({ filemanager = { reveal = false } })
        fake:close()
      end
    end)
  end

  -- debug mode --------------------------------------------------------------
  do
    require("open").setup({ debug = true })
    H.ok(require("open.config").is_debug(), "debug=true is reflected by config.is_debug()")

    local seen_any = false
    local orig_create = require("lib.nvim.notify").create
    require("lib.nvim.notify").create = function(tag)
      local inst = orig_create(tag)
      local orig_info = inst.info
      inst.info = function(...)
        seen_any = true
        return orig_info(...)
      end
      return inst
    end

    local context = require("open.context")
    context.gather()

    require("lib.nvim.notify").create = orig_create
    H.ok(seen_any, "debug=true causes context.gather() to emit an info log")

    require("open").setup({ debug = false })
    H.falsy(require("open.config").is_debug(), "debug defaults to false")
  end

  -- picker integration --------------------------------------------------------
  do
    local context = require("open.context")

    H.eq(
      #context.candidate_targets({ tree_path = "/x" }),
      1,
      "a tree node has exactly one candidate target"
    )

    local url_candidates = context.candidate_targets({ cword = "https://example.com" })
    H.ok(#url_candidates > 1, "a URL-like context has more than one candidate target")

    local path_candidates = context.candidate_targets({ cfile_path = "/tmp/x" })
    H.ok(#path_candidates > 1, "an existing-path context has more than one candidate target")

    -- picker.enabled = false (default): no picker prompt, dispatch happens
    -- exactly as before.
    do
      require("open").setup({})
      local registry = require("open.registry")
      local orig_dispatch = registry.dispatch
      local orig_select = vim.ui.select
      local dispatched, prompted = nil, false

      registry.dispatch = function(target)
        dispatched = target
      end
      vim.ui.select = function(...)
        prompted = true
      end

      require("open").open("filemanager", "path=/tmp")

      registry.dispatch = orig_dispatch
      vim.ui.select = orig_select

      H.eq(dispatched, "filemanager", "explicit target still dispatches directly")
      H.falsy(prompted, "vim.ui.select is not invoked when picker.enabled is false")
    end

    -- open()'s own return propagates registry.dispatch()'s (ok, err), which
    -- used to be discarded entirely (ERR-03) -----------------------------
    do
      require("open").setup({})
      local registry = require("open.registry")
      local orig_dispatch = registry.dispatch

      registry.dispatch = function()
        return true, nil
      end
      local ok, err = require("open").open("filemanager", "path=/tmp")
      H.eq(ok, true, "open() propagates a successful dispatch")
      H.falsy(err, "no err on success")

      registry.dispatch = function()
        return false, "simulated failure"
      end
      local ok2, err2 = require("open").open("filemanager", "path=/tmp")
      H.falsy(ok2, "open() propagates a failed dispatch")
      H.eq(err2, "simulated failure", "open() propagates the dispatch error message")

      registry.dispatch = orig_dispatch
    end

    -- open(): "Nothing to open" is itself a reported (false, err), not a
    -- silent no-op ----------------------------------------------------------
    do
      require("open").setup({
        keywords = {
          nope_kw = function()
            return nil
          end,
        },
      })
      local ok, err = require("open").open("filemanager", "nope_kw")
      H.falsy(ok, "open() returns ok=false when nothing resolved")
      H.contains(err, "Nothing to open", "open() names the reason")
      require("open").setup({})
    end

    -- picker.enabled = true + ambiguous context + no explicit target: prompt.
    do
      require("open").setup({ picker = { enabled = true } })
      local registry = require("open.registry")
      local orig_dispatch = registry.dispatch
      local orig_select = vim.ui.select
      local dispatched, seen_items = nil, nil

      registry.dispatch = function(target)
        dispatched = target
      end
      vim.ui.select = function(items, _opts, on_choice)
        seen_items = items
        on_choice(items[1])
      end

      H.scratch({ "https://example.com" })
      vim.fn.setpos(".", { 0, 1, 1, 0 })
      local _, _, waiting = require("open").open(nil, nil)
      H.eq(waiting, "picker", "open() says that its picker is on screen")

      registry.dispatch = orig_dispatch
      vim.ui.select = orig_select

      H.ok(
        seen_items and #seen_items > 1,
        "picker prompts with multiple candidates for a URL context"
      )
      H.ok(dispatched, "the chosen candidate is dispatched")

      require("open").setup({ picker = { enabled = false } })
    end
  end

  -- open.integrations.telescope ---------------------------------------------
  do
    local telescope_integration = require("open.integrations.telescope")

    -- telescope.nvim is not on rtp in this test run: picker() must warn and
    -- return without erroring, not crash.
    local ok = pcall(telescope_integration.picker)
    H.ok(ok, "telescope integration picker() does not error when telescope.nvim is absent")

    local ext = telescope_integration.extension()
    H.ok(
      type(ext) == "table" and type(ext.exports) == "table" and type(ext.exports.open) == "function",
      "extension() returns a telescope.register_extension()-shaped table"
    )
  end

  -- context cache -------------------------------------------------------------
  do
    local context = require("open.context")
    local orig_bufname = vim.api.nvim_buf_get_name
    local calls = 0
    vim.api.nvim_buf_get_name = function(...)
      calls = calls + 1
      return orig_bufname(...)
    end

    context.with_cache(function()
      context.gather()
      context.gather()
      context.gather()
    end)
    H.eq(calls, 1, "gather() only reads editor state once inside with_cache")

    calls = 0
    context.gather()
    context.gather()
    H.eq(calls, 2, "gather() is not cached outside with_cache")

    -- Nested with_cache: the inner call must not clear the outer's cache.
    calls = 0
    context.with_cache(function()
      context.gather()
      context.with_cache(function()
        context.gather()
      end)
      context.gather()
    end)
    H.eq(calls, 1, "nested with_cache reuses the outer cache")

    vim.api.nvim_buf_get_name = orig_bufname
  end

  -- scope = "git" -----------------------------------------------------------
  do
    require("open").setup({})
    local context = require("open.context")

    -- The test suite itself runs inside a git worktree, so "git" must
    -- resolve to some existing directory containing a .git entry point.
    local ctx = context.resolve("git", "filemanager", {})
    H.ok(ctx, "git scope resolves to a context inside a git repo")
    if ctx then
      H.ok(ctx.is_path, "git scope resolves to an existing path")
      H.falsy(ctx.is_url, "git scope is not a URL")
    end
  end

  -- scope = "cwd" -----------------------------------------------------------
  do
    require("open").setup({})
    local context = require("open.context")

    local ctx = context.resolve("cwd", "filemanager", {})
    H.ok(ctx, "cwd scope resolves to a context")
    if ctx then
      H.eq(
        ctx.text:gsub("\\", "/"):gsub("/$", ""),
        vim.fn.getcwd():gsub("\\", "/"):gsub("/$", ""),
        "cwd scope resolves to the current working directory"
      )
      H.ok(ctx.is_path, "cwd scope resolves to an existing path")
    end

    -- A user keyword must not be able to shadow the literal token, matching
    -- how "%", "cfile" and "git" behave.
    require("open").setup({ keywords = { cwd = "/definitely/not/the/cwd" } })
    local ctx2 = context.resolve("cwd", "filemanager", {})
    H.ok(
      ctx2 and ctx2.text ~= "/definitely/not/the/cwd",
      "cwd is a literal scope token, not overridable by a keyword"
    )
    require("open").setup({})
  end

  -- keyword resolver returning nil ------------------------------------------
  do
    -- A function-valued keyword that reports "not available" (returns nil,
    -- e.g. the built-in pwsh_profile when neither pwsh nor powershell is on
    -- PATH) must leave the scope unresolved, not fall through to
    -- expand_path(tostring(the_function_itself)) — see context.lua's
    -- `if type(kw) == "function" then ... else ... end` (previously a single
    -- `type(kw) == "function" and kw() or expand_path(...)` expression, which
    -- silently produces a garbage "function: 0x..." path whenever kw()
    -- itself returns nil).
    require("open").setup({
      keywords = {
        nope_kw = function()
          return nil
        end,
      },
    })
    local context = require("open.context")
    local ctx = context.resolve("nope_kw", "filemanager", {})
    H.falsy(ctx, "a keyword resolver function returning nil leaves the scope unresolved")
    require("open").setup({})
  end

  -- keyword resolver: a throw degrades to "unresolved" instead of aborting
  -- the whole :Open invocation (ERR-01) --------------------------------------
  do
    require("open").setup({
      keywords = {
        throws_kw = function()
          error("simulated resolver failure")
        end,
      },
    })
    local context = require("open.context")
    local ok, ctx = pcall(context.resolve, "throws_kw", "filemanager", {})
    H.ok(ok, "a throwing keyword resolver does not abort context.resolve() itself")
    H.falsy(ctx, "a throwing keyword resolver leaves the scope unresolved, same as returning nil")
    require("open").setup({})
  end

  -- keyword resolver: a function keyword's result is expand_path()ed, same
  -- as a plain string keyword, so a literal "~/..." from e.g. `git config`
  -- still resolves to a real path -------------------------------------------
  do
    require("open").setup({
      keywords = {
        tilde_kw = function()
          return "~/from-resolver"
        end,
      },
    })
    local context = require("open.context")
    local ctx = context.resolve("tilde_kw", "filemanager", {})
    H.ok(ctx, "a function keyword returning a tilde path resolves to a context")
    H.falsy(ctx.text:find("~", 1, true), "the '~' was expanded, not passed through literally")
    require("open").setup({})
  end

  -- resolve(): SEC-34 -- the is_path classification never runs vim.fn.expand()
  -- on foreign (buffer/user) text; a backtick span must not risk a &shell
  -- command substitution as a side effect of merely computing is_path -------
  do
    require("open").setup({})
    local context = require("open.context")

    local payload = "`echo sec34`"
    local orig_expand = vim.fn.expand
    local seen_candidate = false
    vim.fn.expand = function(x, ...)
      if x == payload then seen_candidate = true end
      return orig_expand(x, ...)
    end

    local ctx = context.resolve(payload, "browser", {})

    vim.fn.expand = orig_expand

    H.ok(ctx, "a literal scope argument still resolves to a context")
    H.eq(ctx.text, payload, "the resolved text is the literal argument, unchanged")
    H.falsy(
      seen_candidate,
      "vim.fn.expand() is never called with the raw candidate text (would run &shell on a backtick span)"
    )
  end

  -- office_open takes its extensions from Neovim's zipPlugin: zipPlugin reads .docx, .xlsx, ... as archives with its
  -- own BufReadCmd, and without `unzip` its autoload/zip.vim stops early, so `:edit report.docx` failed with
  -- "E117: Unknown function: zip#Browse" (Windows CI, no unzip on the image). Other zip formats stay with zipPlugin.
  -- Neovim 0.13 has `plugin/zip.lua` (augroup `nvim.zip`) in its place.
  do
    local legacy = #vim.api.nvim_get_runtime_file("plugin/zipPlugin.vim", false) > 0
    local group = legacy and "zip" or "nvim.zip"
    local loaded = legacy and "loaded_zipPlugin" or "loaded_nvim_zip_plugin"
    local plugin_file = legacy and "plugin/zipPlugin.vim" or "plugin/zip.lua"
    local function zip_reads(pattern)
      local ok, list =
        pcall(vim.api.nvim_get_autocmds, { group = group, event = "BufReadCmd", pattern = pattern })
      return ok and #list or 0
    end
    -- the way setup() from init.lua sees it: plugin/ is sourced after it
    require("open").setup({ office_open = { enabled = false } })
    pcall(vim.api.nvim_del_augroup_by_name, group)
    vim.g[loaded] = nil
    require("open").setup({ office_open = { enabled = true, extensions = { "docx" } } })
    vim.cmd("runtime " .. plugin_file)
    H.eq(
      zip_reads("*.docx"),
      0,
      "office_open before zipPlugin: it takes .docx once zipPlugin is loaded"
    )
    H.eq(zip_reads("*.zip"), 1, "office_open before zipPlugin: zipPlugin still reads .zip")
    -- and a setup() after zipPlugin (a lazy-loaded open.nvim)
    require("open").setup({ office_open = { enabled = false } })
    H.eq(zip_reads("*.docx"), 1, "office_open off: zipPlugin reads .docx again")
    require("open").setup({ office_open = { enabled = true, extensions = { "docx" } } })
    H.eq(zip_reads("*.docx"), 0, "office_open: zipPlugin no longer reads .docx")
    H.eq(zip_reads("*.zip"), 1, "office_open: zipPlugin still reads .zip")
    H.eq(
      zip_reads("*.xlsx"),
      1,
      "office_open: an extension office_open does not have stays with zipPlugin"
    )
    require("open").setup({ office_open = { enabled = false } })
    H.eq(zip_reads("*.docx"), 1, "office_open off: zipPlugin reads .docx again")
    require("open").setup({ office_open = { enabled = true, extensions = { "docx" } } })
    require("open").setup({ office_open = { enabled = true, extensions = { "docx" } } })
    H.eq(zip_reads("*.docx"), 0, "office_open: a second setup() keeps it taken")
    require("open").setup({ office_open = { enabled = false } })
    H.eq(zip_reads("*.docx"), 1, "office_open: ... and gives it back once")
    -- `g:loaded_zipPlugin = 1` in a config keeps zipPlugin out, not the reader of 0.13, which is loaded after setup()
    if not legacy then
      pcall(vim.api.nvim_del_augroup_by_name, group)
      vim.g[loaded] = nil
      vim.g.loaded_zipPlugin = 1
      require("open").setup({ office_open = { enabled = true, extensions = { "docx" } } })
      vim.cmd("runtime " .. plugin_file)
      H.eq(
        zip_reads("*.docx"),
        0,
        "office_open: g:loaded_zipPlugin does not stand for the reader of 0.13"
      )
      H.eq(zip_reads("*.zip"), 1, "office_open: ... which still reads .zip")
      vim.g.loaded_zipPlugin = nil
      require("open").setup({ office_open = { enabled = false } })
    end
  end

  -- office_open: BufReadCmd redirect for MS Office documents ----------------
  do
    H.tmpdir(function(dir)
      local file = dir .. "/report.docx"
      H.write(file, "not really a docx, just bytes")

      local mod_name = "lib.nvim.cross.open_default"
      local orig_open_default = package.loaded[mod_name]
      local seen_targets = {}
      package.loaded[mod_name] = function(target)
        seen_targets[#seen_targets + 1] = target
        return true
      end

      require("open").setup({ office_open = { enabled = true, extensions = { "docx" } } })

      vim.cmd("edit " .. vim.fn.fnameescape(file))
      local placeholder_buf = vim.api.nvim_get_current_buf()

      H.eq(#seen_targets, 1, "office_open redirects a .docx read exactly once")
      H.ok(
        seen_targets[1]
          and seen_targets[1]:gsub("\\", "/"):find(file:gsub("\\", "/"), 1, true) ~= nil,
        "office_open passes the real file path to open_default"
      )

      -- The placeholder buffer is wiped via vim.schedule; pump the loop for it.
      vim.wait(200, function()
        return not vim.api.nvim_buf_is_valid(placeholder_buf)
      end)
      H.falsy(
        vim.api.nvim_buf_is_valid(placeholder_buf),
        "placeholder buffer is wiped after the redirect"
      )

      -- The default list covers Outlook mail and templates and OpenDocument: a
      -- .msg used to land in a buffer as binary text.
      -- .msg/.oft are only redirected when they carry the OLE signature.
      local ole = "\208\207\017\224\161\177\026\225 rest of the compound file"
      require("open").setup({})
      for _, ext in ipairs({ "msg", "oft", "odt", "ods", "odp" }) do
        seen_targets = {}
        local other = dir .. "/mail." .. ext
        H.write(other, (ext == "msg" or ext == "oft") and ole or "binary container")
        vim.cmd("edit " .. vim.fn.fnameescape(other))
        H.eq(#seen_targets, 1, "the default office_open list redirects a ." .. ext .. " read")
      end

      -- A ROS message file shares the .msg extension but is text: no OLE
      -- signature, so it is read into a normal buffer instead of redirected.
      for _, ext in ipairs({ "msg", "oft" }) do
        seen_targets = {}
        local ros = dir .. "/Pose." .. ext
        H.write(ros, "float64 x\r\nstring frame_id\r\n")
        local post_read = 0
        local au = vim.api.nvim_create_autocmd("BufReadPost", {
          pattern = "*." .. ext,
          callback = function()
            post_read = post_read + 1
          end,
        })
        vim.cmd("edit " .. vim.fn.fnameescape(ros))
        vim.api.nvim_del_autocmd(au)
        local buf = vim.api.nvim_get_current_buf()
        H.eq(#seen_targets, 0, "a ." .. ext .. " without the OLE signature is not redirected")
        H.eq(
          table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "|"),
          "float64 x|string frame_id",
          "a text ." .. ext .. " is read into the buffer as :edit would"
        )
        H.eq(vim.bo[buf].fileformat, "dos", "the text read keeps ++edit's fileformat detection")
        H.falsy(
          vim.bo[buf].modified,
          "the text ." .. ext .. " buffer is not modified after the read"
        )
        H.eq(post_read, 1, "BufReadPost fires once for the text ." .. ext .. " read")
        vim.wait(50)
        H.ok(vim.api.nvim_buf_is_valid(buf), "the text ." .. ext .. " buffer is not wiped")
      end

      -- A .msg that does not exist is a new buffer: there is nothing to hand to the system app.
      seen_targets = {}
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/missing.msg"))
      H.eq(#seen_targets, 0, "a missing .msg is not handed to the system app")

      package.loaded[mod_name] = orig_open_default

      -- enabled=false clears the autocmd instead of stacking a disabled copy.
      require("open").setup({ office_open = { enabled = false } })
      H.eq(
        #vim.api.nvim_get_autocmds({ group = "OpenNvimOfficeOpen" }),
        0,
        "office_open.enabled=false removes the BufReadCmd autocmd"
      )

      require("open").setup({})
    end)
  end

  -- setup(): a throwing lib.nvim.deps.show_once does not break setup() -------
  -- (ERR-01: the pcall around require("lib.nvim.deps") only ever guarded
  -- against the module being absent, not against show_once() itself failing)
  do
    local orig_deps = package.loaded["lib.nvim.deps"]
    package.loaded["lib.nvim.deps"] = {
      show_once = function()
        error("simulated: show_once failed")
      end,
    }

    local ok = pcall(require("open").setup, {})

    package.loaded["lib.nvim.deps"] = orig_deps

    H.ok(ok, "setup() does not throw when lib.nvim.deps.show_once itself throws")
    require("open").setup({})
  end
end
