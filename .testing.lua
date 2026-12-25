-- .testing.lua -- configuration of testing.nvim for this project.
-- Written by `testing migrate`; edit freely (it is never overwritten). Every key is optional; the
-- keys are documented in testing.nvim's docs/CONFIG.md. Loading this file executes it (same trust
-- as running the specs).
return {
  -- Lua module root of the project.
  plugin = "open",
  -- How the spec files are run: "auto" = sniffed per file, "h" = on the project's own TESTS/harness.lua,
  -- "script" = a self-running script in its own process. TESTS/sheets_spec.lua is busted style: each feature
  -- sheet is a case of its own named `sheet:<id>`, the name `testing sheets report` finds its result by.
  dialect = { ["TESTS/sheets_spec.lua"] = "busted", ["*"] = "h" },
  -- Dependencies (directory names) put on the runtimepath: $<NAME>_DIR, .deps/<name>, ../<name>,
  -- stdpath('data')/lazy/<name>.
  deps = { "lib.nvim", "ui.nvim" },
  -- "none" = all specs in one nvim, "file" = one nvim per spec file
  -- (nothing leaks from one file into the next).
  isolated = "file",
  -- TESTS/sheets_spec.lua starts an editor of its own for each of 17 sheets: about 50 s together on a busy Windows
  -- machine, near the default limit of 60 s per file, and 8 s for the longest, near the 10 s per case.
  timeouts = { case_ms = 60000, file_ms = 180000 },
  -- Guards (docs/GUARDS.md of testing.nvim): every one passes cleanly on this suite, so all run as errors.
  -- The state guard is clean because every spec file runs in its own editor (isolated = "file"); in a
  -- shared editor the specs leave buffers, autocmds and user commands behind.
  guards = {
    fs = "error",
    state = "error",
    scheduled_error = "error",
    prompt = "error",
    deprecation = "error",
    process_net = "error",
  },
  -- What the guards let through on purpose.
  guard_allow = {
    -- features_spec deliberately runs the reveal-in-file-manager security test, which starts the
    -- platform opener with the path "`echo sec34`" to prove the path is never interpreted:
    -- powershell (Windows), xdg-open (Linux), open (macOS).
    -- TESTS/sheets_spec.lua starts each feature sheet's child editor (`nvim --embed`).
    spawn = { "powershell", "xdg-open", "open", "nvim" },
  },
  -- The runner counts which commands, keymaps and autocommands the specs exercise (docs/SURFACE.md of testing.nvim);
  -- `scripts/test.sh surface` compares that with surface.baseline.json (a regression gate, not a percentage).
  surface = { track = true },
  -- gated: a failed conformance check makes `scripts/test.sh conformance` exit 1 (docs/CONFORMANCE.md of testing.nvim)
  conformance = {
    gate = true,
    waivers = {
      {
        check = "K15",
        rule = "NEW-08",
        file = "lua/open/bindings",
        reason = "the plugin registers no autocmds at all (only keymaps and user commands), so an autocmds module would be an empty placeholder",
        expires = "2027-04-14",
      },
    },
  },
  -- The pipeline is derived (stylua, luacheck, suite, conformance, surface: `scripts/test.sh ci list`). The GitHub
  -- workflow is generated from `workflow`: `scripts/test.sh init --workflow=public --force` writes it (testing.nvim
  -- docs/WORKFLOW-CI.md), the step workflow-in-sync checks it.
  ci = {
    workflow = {
      name = "open.nvim",
      layout = "hosted",
      -- the steps that depend on the platform: the windows and macOS legs run only these
      platform = { "suite", "conformance" },
      -- `testing ci land`: a check branch ci/** runs the hosted legs, main moves to a commit only once it is green there
      land = { mac_later = true },
      -- the job that moves `ci-verified` after a green push
      publish = { why = "gitsuite.nvim checks out open.nvim at ci-verified." },
    },
    steps = {
      ["workflow-in-sync"] = { preset = "workflow-in-sync" },
    },
  },
}
