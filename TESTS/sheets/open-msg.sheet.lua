-- An Outlook message goes to its application, a ROS message file with the same extension stays text. The message is
-- made here: the 512 bytes of an OLE header (the signature, version 3, little endian), which is what tells the two
-- apart. The openers are recording stand-ins (TESTS/sheets/fixtures/openers.lua). The control is the text file.
return {
  id = "open.msg",
  feature = "open.office-open",
  task = "open.nvim/abnahme-system-oeffner-von-hand-fenster-gehen-wirklich-auf",
  title = "open.nvim: :edit on an Outlook .msg opens it outside, a .msg with text is a normal buffer",
  engine = "rpc",
  sizes = { { rows = 16, cols = 160 } },
  limits = { wait = 10000, settle = 2000 }, -- a busy machine answers slowly
  fakes = {
    "rundll32",
    "explorer",
    "open",
    "xdg-open",
    "explorer.exe",
    "rundll32.exe",
  },
  setup = { module = "testing.sheet.words" },
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.O.prepare()
      _G.mail = "-Angebot für 100%.msg"
      _G.O.write(_G.mail, "\208\207\017\224\161\177\026\225" .. ("\0"):rep(16) .. "\62\0\3\0\254\255\9\0" .. ("\0"):rep(480))
      _G.O.write("Pose.msg", "float64 x\nfloat64 y\n")
      _G.O.write("notes.md", "a note\n")
      require("open").setup({})
      vim.cmd.edit("notes.md")]],
      note = "a mail, a ROS message and a note in a folder",
    },
    { input = ":edit ./-Angebot\\ für\\ 100\\%.msg<CR>" },
    { wait = [[#_G.O.calls() == 1]], note = "one opener was started" },
    {
      expect = [[eq(vim.fs.basename(vim.fs.normalize(_G.O.last_arg(), { expand_env = false })), mail)]],
      note = "with the mail",
    },
    {
      wait = [[text() == "a note" and #vim.fn.getbufinfo({ buflisted = 1 }) == 1]],
      note = "back in the note, no empty buffer is left",
    },
    { expect = [[on_screen("a note")]] },

    { input = ":edit Pose.msg<CR>" },
    { settle = 100 },
    { expect = [[text() == "float64 x\nfloat64 y"]], note = "the control: a text .msg is read" },
    { expect = [[eq(#_G.O.calls(), 1)]], note = "and starts nothing" },
  },
  judge = {},
  manual = {
    "Once in the real editor with Outlook: a real .msg opens as a mail",
  },
}
