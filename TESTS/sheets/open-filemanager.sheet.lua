-- The file-manager key on a folder name reveals it through `lib.nvim.cross.reveal_in_fm`: on Windows PowerShell gets
-- the text of the raise script (`win_reveal.ps1`, then `-Path '<folder>'`), on macOS `open <folder>`, on Linux the first
-- manager on PATH (`xdg-open <folder>`). A folder, not a file, so every platform takes its first launcher. The launchers
-- are recording stand-ins (TESTS/sheets/fixtures/openers.lua).
return {
  id = "open.filemanager",
  feature = "open.filemanager",
  task = "open.nvim/abnahme-runde-open-nvim-im-echten-editor",
  title = "open.nvim: <leader>of on a folder name starts the system file manager on that folder",
  engine = "rpc",
  sizes = { { rows = 12, cols = 100 } },
  limits = { wait = 10000 }, -- a busy machine answers slowly
  -- the starters this sheet can reach: Windows pwsh or powershell (the raise script, explorer as its fallback), macOS
  -- open, Linux xdg-open; WSL (safety net, fixtures/openers.lua) powershell.exe, pwsh.exe or explorer.exe
  fakes = {
    "powershell",
    "pwsh",
    "explorer",
    "open",
    "xdg-open",
    "powershell.exe",
    "pwsh.exe",
    "explorer.exe",
  },
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.O.prepare()
      vim.fn.mkdir("notes-dir", "p")
      vim.g.mapleader = " "
      require("open").setup({ keymaps = { open_filemanager = "<leader>of" } })]],
      note = "the real setup with a file-manager key in a folder with notes-dir/",
    },
    {
      lua = [[_G.O.cursor_on("Drafts live in notes-dir until review.", "notes-dir")]],
      note = "a line naming the folder, the cursor on it",
    },
    { keys = " of", note = "<leader>of" },
    { wait = "#_G.O.calls() == 1", note = "one launcher was started" },
    {
      expect = [[_G.O.last_arg():match("notes%-dir[/\\]?'?$") ~= nil]],
      note = "the launcher got the folder under the cursor",
    },
    { expect = [[_G.O.said("notes-dir")]], note = "the user is told what was revealed" },
  },
  judge = {},
  manual = {
    "Once in the real editor: <leader>of on a file selects it in Explorer / Finder / the file manager, in front of the terminal",
  },
}
