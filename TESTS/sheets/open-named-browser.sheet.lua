-- `:Open firefox` and the other named browsers, on Linux, where a browser is found by its name on the PATH: recording
-- stand-ins lie first there, for the name each handler asks for first, so no installed browser can be reached. On
-- Windows it is an absolute path and on macOS an application name, for which there is no stand-in: hence no `feature`.
-- The control: a browser that is not installed starts nothing and is not replaced by another one.
return {
  id = "open.named-browser",
  task = "open.nvim/abnahme-system-oeffner-von-hand-fenster-gehen-wirklich-auf",
  title = "open.nvim: :Open firefox, chrome, chromium, edge, brave and opera start that browser with the URL",
  engine = "rpc",
  sizes = { { rows = 16, cols = 160 } },
  requires = {
    {
      lua = [[vim.fn.has("linux") == 1 and vim.fn.has("wsl") == 0]],
      reason = "only on Linux is a browser found by a name on the PATH",
    },
  },
  fakes = {
    "google-chrome",
    "chromium",
    "firefox",
    "microsoft-edge",
    "brave-browser",
    "opera",
    "xdg-open",
  },
  setup = { module = "testing.sheet.words" },
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.O.prepare()
      vim.g.mapleader = " "
      require("open").setup({ keymaps = { open_firefox = "<leader>ox" } })
      _G.url = "https://example.test/search?q=100%25&x=$HOME#top"
      _G.started = function()
        return vim.tbl_map(function(call)
          assert(#call.argv == 1, vim.inspect(call))
          return call.program .. " " .. call.argv[1]
        end, require("testing.fake_programs").read(vim.env.TESTING_FAKES))
      end
      _G.O.cursor_on("Look at (" .. _G.url .. "), please.", "example")]],
      note = "a link in brackets with what a shell would read as its own",
    },
    { input = " ox" },
    { wait = [[started()[1] == "firefox " .. url]], note = "<leader>ox" },
    { wait = [[on_screen("[firefox] " .. url)]], note = "the screen says so" },
    { input = ":Open chrome<CR>" },
    { wait = [[started()[2] == "google-chrome " .. url]] },
    { input = ":Open chromium<CR>" },
    { wait = [[started()[3] == "chromium " .. url]] },
    { input = ":Open edge<CR>" },
    { wait = [[started()[4] == "microsoft-edge " .. url]] },
    { input = ":Open brave<CR>" },
    { wait = [[started()[5] == "brave-browser " .. url]] },
    { input = ":Open opera<CR>" },
    { wait = [[started()[6] == "opera " .. url]] },
    { input = ":Open browser<CR>" },
    {
      wait = [[started()[7] == "xdg-open " .. url]],
      note = "and the default browser: the & arrives",
    },

    {
      lua = [[vim.env.PATH = vim.fn.tempname()
      vim.cmd("messages clear | mode")]],
      note = "the control: no browser on the PATH",
    },
    { input = ":Open firefox<CR>" },
    {
      wait = [[on_screen("None of the candidates found on PATH: firefox")]],
      note = "the screen says so",
    },
    { input = ":Open safari<CR>" },
    { wait = [[on_screen("Safari is only available on macOS")]] },
    { expect = [[eq(#started(), 7)]], note = "nothing else was started" },
  },
  judge = {},
  manual = {
    "Once on Windows and macOS: :Open firefox on a link opens it in Firefox, and the same for the other installed browsers",
  },
}
