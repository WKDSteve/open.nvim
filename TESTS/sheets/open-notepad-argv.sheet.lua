-- `:Open notepad` on Windows, macOS and Linux: the whole argv of the editor and the temp file it gets (task open.nvim/
-- abnahme-runde-open-nvim-im-echten-editor, point "`:Open notepad` auf einem Wort"). The systems are pretended and the
-- starts only recorded (fixtures/platforms.lua): no program runs and no window opens. open.notepad checks the hand-over
-- to a stand-in on the system at hand, open.notepad-wsl the path under WSL; the real Notepad is open.notepad-real, only
-- with `--live`.
-- No `feature` (`open.notepad` has its sheet).
-- DRAFT (2026-12-25): never run yet.
return {
  id = "open.notepad-argv",
  task = "open.nvim/abnahme-runde-open-nvim-im-echten-editor",
  title = "open.nvim: :Open notepad starts the text editor of the system with one temp file holding the word",
  engine = "rpc",
  sizes = { { rows = 12, cols = 200 } },
  limits = { wait = 10000 }, -- a busy machine answers slowly
  fakes = { "notepad", "open", "xdg-open" }, -- a safety net: the starts are only recorded, nothing reaches these
  setup = { module = "testing.sheet.words" },
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.P = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/platforms.lua")
      _G.O.prepare()
      require("open").setup({})
      _G.O.cursor_on("Copy the token Zebra42 into the form.", "Zebra42")
      _G.P.record()
      _G.P.on("windows")]],
      note = "a line, the cursor on a word; from here on nothing is started, only recorded",
    },

    { keys = ":Open notepad<CR>", note = "Windows" },
    { wait = "#_G.P.argv == 1", note = "one start" },
    {
      expect = [[eq({ #_G.P.argv[1], _G.P.argv[1][1] }, { 2, "notepad.exe" })]],
      note = "notepad.exe with one argument",
    },
    { expect = [[_G.P.argv[1][2]:match("%.txt$") ~= nil]], note = "a .txt file" },
    {
      expect = [[eq(vim.fn.readfile(_G.P.argv[1][2]), { "Zebra42" })]],
      note = "that holds the word",
    },
    { expect = [[_G.O.said("Opened temp file")]], note = "the user is told where it is" },
    { keys = ":Open editor<CR>", note = ":Open editor is the same" },
    { wait = "#_G.P.argv == 2" },
    {
      expect = [[_G.P.argv[2][1] == "notepad.exe" and _G.P.argv[1][2] ~= _G.P.argv[2][2] ]],
      note = "with a temp file of its own",
    },

    { lua = [[_G.P.on("macos")]], note = "macOS" },
    { keys = ":Open notepad<CR>" },
    { wait = "#_G.P.argv == 1" },
    {
      expect = [[eq({ #_G.P.argv[1], _G.P.argv[1][1], _G.P.argv[1][2] }, { 3, "open", "-e" })]],
      note = "TextEdit, through open -e",
    },
    { expect = [[eq(vim.fn.readfile(_G.P.argv[1][3]), { "Zebra42" })]] },

    { lua = [[_G.P.on("linux")]], note = "Linux" },
    { keys = ":Open notepad<CR>" },
    { wait = "#_G.P.argv == 1" },
    {
      expect = [[eq({ #_G.P.argv[1], _G.P.argv[1][1] }, { 2, "xdg-open" })]],
      note = "the desktop's editor, through xdg-open",
    },
    { expect = [[eq(vim.fn.readfile(_G.P.argv[1][2]), { "Zebra42" })]] },

    {
      expect = [[vim.api.nvim_buf_get_name(0) == "" and #vim.api.nvim_list_wins() == 1]],
      note = "the editor is as it was: no new buffer, no new window",
    },
  },
}
