-- One link with `?a=1&b=2` and one file with an odd name, on each of the four systems: the whole argv of the default
-- browser, of Chrome and Firefox, and of the file manager that selects the file. The systems are pretended and the
-- starts only recorded (fixtures/platforms.lua), so this is what open.nvim and lib.nvim ask for, not what the system
-- does with it. The control: a system without any of the programs starts nothing for the file manager and says so.
return {
  id = "open.platforms",
  feature = "open.filemanager",
  task = "open.nvim/abnahme-runde-open-nvim-im-echten-editor",
  title = "open.nvim: on Windows, WSL, macOS and Linux a URL keeps its & and the file manager selects the file",
  engine = "rpc",
  sizes = { { rows = 20, cols = 200 } },
  limits = { wait = 10000, settle = 2000 }, -- a busy machine answers slowly
  fakes = { "rundll32" }, -- `prepare` wants stand-ins; nothing reaches this one, the starts are only recorded
  setup = { module = "testing.sheet.words" },
  steps = {
    {
      lua = [[local openers = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.P = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/platforms.lua")
      _G.file = openers.prepare() .. "/-über uns 100%.md"
      _G.url = "https://example.test/?a=1&b=2"
      _G.escaped = "https://example.test/?a=1^&b=2"
      require("open").setup({})
      openers.write(vim.fs.basename(_G.file), "Look at <" .. _G.url .. ">, please.\n")
      vim.api.nvim_cmd({ cmd = "edit", args = { _G.file }, magic = { file = false, bar = false } }, {})
      _G.file = vim.fs.normalize(vim.api.nvim_buf_get_name(0), { expand_env = false })
      vim.api.nvim_win_set_cursor(0, { 1, 20 })
      -- the PowerShell script of lib.nvim, started as a file, gets the path and is told to select it
      _G.selects = function(path)
        local argv = _G.P.argv[4]
        local n = #argv
        local script = argv[n - 3]:match("[^/\\]+$")
        return eq(
          { argv[n - 4], script, argv[n - 2], argv[n - 1], argv[n] },
          { "-File", "win_reveal.ps1", "-Path", path, "-Select" }
        )
      end
      _G.P.record()]],
      note = "a note with the link, the cursor on it; from here on nothing is started, only recorded",
    },

    { lua = [[_G.P.on("windows")]], note = "Windows" },
    { input = ":Open browser<CR>:Open chrome<CR>:Open firefox<CR>:Open filemanager %<CR>" },
    { wait = [[#_G.P.argv == 4]] },
    {
      expect = [[eq(_G.P.argv[1], { "rundll32.exe", "url.dll,FileProtocolHandler", url })]],
      note = "the default browser",
    },
    { expect = [[eq(_G.P.argv[2], { "C:\\Apps\\chrome.exe", url })]], note = "Chrome" },
    { expect = [[eq(_G.P.argv[3], { "C:\\Apps\\firefox.exe", url })]], note = "Firefox" },
    { expect = [[_G.selects(file:gsub("/", "\\"))]], note = "the file manager selects the file" },

    {
      lua = [[_G.P.on("wsl")]],
      note = "WSL: no browser of its own, so cmd.exe, which gets the & escaped",
    },
    { input = ":Open browser<CR>:Open chrome<CR>:Open firefox<CR>:Open filemanager %<CR>" },
    { wait = [[#_G.P.argv == 4]] },
    {
      expect = [[eq(_G.P.argv[1], { "rundll32.exe", "url.dll,FileProtocolHandler", url })]],
      note = "the default browser",
    },
    {
      expect = [[eq(_G.P.argv[2], { "cmd.exe", "/C", "start", "chrome", escaped })]],
      note = "Chrome",
    },
    {
      expect = [[eq(_G.P.argv[3], { "cmd.exe", "/C", "start", "firefox", escaped })]],
      note = "Firefox",
    },
    { expect = [[_G.selects(_G.P.wsl_path(file))]], note = "the file manager selects the file" },

    { lua = [[_G.P.on("macos")]], note = "macOS" },
    { input = ":Open browser<CR>:Open chrome<CR>:Open firefox<CR>:Open filemanager %<CR>" },
    { wait = [[#_G.P.argv == 4]] },
    { expect = [[eq(_G.P.argv[1], { "open", url })]], note = "the default browser" },
    { expect = [[eq(_G.P.argv[2], { "open", "-a", "Google Chrome", url })]], note = "Chrome" },
    { expect = [[eq(_G.P.argv[3], { "open", "-a", "Firefox", url })]], note = "Firefox" },
    {
      expect = [[eq(_G.P.argv[4], { "open", "-R", file })]],
      note = "the file manager selects the file",
    },

    {
      lua = [[_G.P.on("linux")]],
      note = "Linux: nautilus and not xdg-open, which would open the file",
    },
    { input = ":Open browser<CR>:Open chrome<CR>:Open firefox<CR>:Open filemanager %<CR>" },
    { wait = [[#_G.P.argv == 4]] },
    { expect = [[eq(_G.P.argv[1], { "xdg-open", url })]], note = "the default browser" },
    { expect = [[eq(_G.P.argv[2], { "google-chrome", url })]], note = "Chrome" },
    { expect = [[eq(_G.P.argv[3], { "firefox", url })]], note = "Firefox" },
    {
      expect = [[eq(_G.P.argv[4], { "nautilus", file })]],
      note = "the file manager selects the file",
    },

    {
      lua = [[_G.P.on("linux")
      vim.fn.executable = function()
        return 0
      end
      vim.cmd("messages clear | mode")]],
      note = "the control: nothing installed",
    },
    { input = ":Open filemanager %<CR>" },
    { wait = [[on_screen("no file manager found on PATH")]], note = "the screen says so" },
    { expect = [[eq(#_G.P.argv, 0)]], note = "nothing was started" },
  },
  judge = {},
  manual = {},
}
