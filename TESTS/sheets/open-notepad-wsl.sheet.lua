-- `:Open notepad` under WSL: notepad.exe is a Windows program and cannot open a path of the Linux side, so it must get
-- what `wslpath -w` makes of it. WSL is pretended on Linux; `wslpath` and `notepad.exe` are recording stand-ins,
-- started for real. The control: without `wslpath` no Notepad comes up on a file it cannot find, the screen says why.
-- Without `feature`: Windows and macOS cannot run a program called `wslpath`.
return {
  id = "open.notepad-wsl",
  task = "open.nvim/abnahme-system-oeffner-von-hand-fenster-gehen-wirklich-auf",
  title = "open.nvim: :Open notepad under WSL gives notepad.exe the Windows path of the temp file",
  engine = "rpc",
  sizes = { { rows = 16, cols = 160 } },
  requires = { { lua = [[vim.fn.has("linux") == 1]], reason = "WSL is pretended on Linux only" } },
  fakes = {
    ["wslpath"] = { stdout = "\\\\wsl.localhost\\Ubuntu\\tmp\\word.txt\r\n" },
    ["notepad.exe"] = {},
    ["xdg-open"] = {},
  },
  setup = { module = "testing.sheet.words" },
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.P = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/platforms.lua")
      _G.O.prepare()
      _G.P.on("wsl")
      require("open").setup({})
      _G.got = function(program)
        return vim.tbl_map(function(call)
          return call.argv
        end, require("testing.fake_programs").read(vim.env.TESTING_FAKES, program))
      end
      _G.O.cursor_on("Copy the token -Größe100% into the form.", "-Größe")]],
      note = "an editor that believes it runs under WSL, the cursor on a word",
    },
    { input = ":Open notepad<CR>" },
    { wait = [[#got("notepad.exe") == 1]], note = "Notepad is started" },
    {
      expect = [[eq(got("notepad.exe")[1], { "\\\\wsl.localhost\\Ubuntu\\tmp\\word.txt" })]],
      note = "with the Windows path, without the line end of wslpath",
    },
    {
      expect = [[eq({ got("wslpath")[1][1], vim.fn.readfile(got("wslpath")[1][2]) }, { "-w", { "-Größe100%" } })]],
      note = "made from the temp file that holds the word",
    },
    { expect = [[eq(#got("xdg-open"), 0)]], note = "and nothing of the Linux side was started" },

    {
      lua = [[local stand_in = vim.uv.fs_realpath(vim.fn.exepath("wslpath"))
      assert(stand_in:find("testing-", 1, true), "not a stand-in: " .. stand_in)
      assert(os.remove(stand_in))
      vim.cmd("messages clear | mode")]],
      note = "the control: no wslpath",
    },
    { input = ":Open notepad<CR>" },
    { wait = [[on_screen("wslpath conversion failed for: ")]], note = "the screen says so" },
    { expect = [[eq(#got("notepad.exe"), 1)]], note = "no second Notepad" },
  },
  judge = {},
  manual = {
    "Once under WSL: :Open notepad on a word opens Notepad with that word",
  },
}
