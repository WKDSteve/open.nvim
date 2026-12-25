-- `:Open notepad` with the REAL Notepad of Windows (task open.nvim/abnahme-runde-open-nvim-im-echten-editor, point
-- "`:Open notepad` auf einem Wort: Notepad öffnet eine Temp-Datei mit dem Wort"). open.notepad-argv checks what is
-- started, in every suite run; here Notepad starts, its window comes up with the temp file in the title, and it is
-- closed as its close button does (never a kill).
-- It opens a window on the screen, so it runs only on purpose, with `testing sheets run --live`: a point of the manual
-- round. The suite does not open it (TESTS/sheets_spec.lua). No network: `hosts` has to name one. Off Windows it is a
-- reported skip (testing.nvim, `window` step).
-- The checks of the text come after the close, so that a red one leaves no Notepad behind. When the window itself does
-- not come up or not close, close Notepad by hand: while one is running, every further run is a skip.
-- A Notepad that already runs takes the file as a tab of the user's own window, which the sheet must not close: then
-- it is a reported skip too.
-- Only this point: Explorer is raised by a PowerShell script of lib.nvim and stays by hand, a browser and an Office
-- program depend on what is installed.
-- No `feature` (`open.notepad` has its sheet).
-- DRAFT (2026-12-25): never run yet.
return {
  id = "open.notepad-real",
  task = "open.nvim/abnahme-runde-open-nvim-im-echten-editor",
  title = "open.nvim: :Open notepad on a word opens the real Notepad on a temp file holding that word",
  engine = "rpc",
  live = {
    hosts = { "localhost" },
    programs = { "notepad", "tasklist" },
    cost = "nothing: no key, no network; a real Notepad window comes up and is closed again",
  },
  sizes = { { rows = 12, cols = 100 } },
  requires = {
    { lua = [[vim.fn.has("win32") == 1]], reason = "Notepad is Windows'" },
    { lua = [[vim.fn.executable("notepad.exe") == 1]], reason = "Notepad is not installed" },
    {
      lua = [[not vim.fn.system({ "tasklist", "/FI", "IMAGENAME eq notepad.exe", "/NH" }):lower():find("notepad.exe", 1, true)]],
      reason = "a Notepad is running: the file would open as a tab of the user's window",
    },
  },
  steps = {
    {
      lua = [[vim.opt.shortmess:append("I")
      vim.o.swapfile = false
      if vim.fn.exists("+messagesopt") == 1 then vim.o.messagesopt = "wait:0,history:500" end
      -- `cursor_on` and `said` only: `prepare` would put the stand-ins in place
      _G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      -- a name of our own for the temp file, so that its window is told from every other
      -- (with the separators tempname() gives, as Notepad gets them outside a sheet)
      _G.stem = (vim.fn.tempname():gsub("[^/\\]+$", "open-sheet-notepad"))
      vim.fn.tempname = function() return _G.stem end
      require("open").setup({})]],
      note = "the real setup, the real Notepad",
    },
    {
      lua = [[_G.O.cursor_on("Copy the token Zebra42 into the form.", "Zebra42")]],
      note = "a line, the cursor on a word",
    },
    { keys = ":Open notepad<CR>", note = ":Open notepad" },
    {
      window = "open-sheet-notepad",
      process = { "notepad" },
      timeout = 30000,
      note = "Notepad comes up with exactly this file",
    },
    { close = "open-sheet-notepad", timeout = 10000, note = "and closes again" },
    {
      expect = [[_G.O.said("Opened temp file") and vim.fn.readfile(_G.stem .. ".txt")[1] == "Zebra42"]],
      note = "the temp file holds the word, and the user is told where it is",
    },
    {
      expect = [[vim.api.nvim_buf_get_name(0) == "" and #vim.api.nvim_list_wins() == 1]],
      note = "the editor is as it was: no new buffer, no new window",
    },
  },
  manual = {
    "Manual round, no Notepad open: `testing sheets run --live --sheet open.notepad-real`; Notepad comes up with the word and closes again. Notepad of Windows 11 may bring back the tabs of its last session: look first that nothing unsaved is in it, and afterwards that those tabs are still there",
    ":Open browser on a https link with ?a=1&b=2: the default browser opens the page with the whole URL; :Open chrome / :Open firefox opens it in that browser",
    ":Open default on a PDF opens the registered viewer; :e on a .docx opens Word and leaves no empty buffer; a real .msg opens in Outlook from filetree and with :e",
    ":Open filemanager on a file: Explorer selects the file, its window in front of the terminal",
    ":Open image on a PNG with images.nvim draws it in the window, no other viewer opens",
  },
}
