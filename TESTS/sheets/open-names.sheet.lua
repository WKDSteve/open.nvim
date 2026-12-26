-- The names a shell, a URL or an option parser would read differently, through every handler that starts a program of
-- the system: a minus in front, blanks, umlauts, a percent sign, brackets, a hash. From the text (a word under the
-- cursor) and from the buffer (`%`), typed. Then what must start nothing: a page that was never saved, `Esc` and a
-- number in the list of handlers (`picker.enabled`). The programs are recording stand-ins
-- (TESTS/sheets/fixtures/openers.lua). The control: the page that started nothing starts its program once written.
return {
  id = "open.names",
  feature = "open.default",
  task = "open.nvim/abnahme-runde-open-nvim-im-echten-editor",
  title = "open.nvim: odd file names reach the programs whole, a file that is not saved and Esc start nothing",
  engine = "rpc",
  sizes = { { rows = 20, cols = 160 } },
  limits = { wait = 10000, settle = 2000 }, -- a busy machine answers slowly
  fakes = {
    "explorer",
    "notepad",
    "powershell",
    "pwsh", -- PowerShell 7, taken first where it is installed (`explorer` catches `explorer.exe`)
    "xdg-open",
    "open",
    "rundll32",
    "nautilus",
  },
  prompts = "real",
  setup = { module = "testing.sheet.words" },
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.O.prepare()
      _G.word, _G.page = "-Übersicht-100%[1]#2.pdf", "-über uns 100% [1] #2.html"
      _G.O.write(_G.word, "%PDF-1.4\n")
      _G.O.write(_G.page, "<p>")
      vim.g.mapleader = " "
      require("open").setup({})
      -- the file each program was given, in the order of the calls: its name below the working directory
      _G.given = function()
        local out = {}
        for _, call in ipairs(require("testing.fake_programs").read(vim.env.TESTING_FAKES)) do
          local last = call.argv[#call.argv]:gsub('"', "")
          if last:lower():match("^file:") then
            last = require("lib.nvim.uri").to_fname(last)
          end
          out[#out + 1] = vim.fs.basename(vim.fs.normalize(last, { expand_env = false }))
        end
        return out
      end
      _G.O.cursor_on("See " .. _G.word .. " for the numbers.", _G.word)]],
      note = "a PDF and a page with odd names, the cursor on the name of the PDF",
    },
    { input = ":Open default<CR>" },
    { wait = [[given()[1] == word]], note = "the word under the cursor, whole" },
    { input = ":Open browser<CR>" },
    { wait = [[given()[2] == word]], note = "as a file:// URL that names the same file" },

    {
      lua = [[vim.cmd("edit! " .. vim.fn.fnameescape("./" .. _G.page))]],
      note = "the page itself",
    },
    { input = ":Open default %<CR>" },
    { wait = [[given()[3] == page]] },
    { input = ":Open browser %<CR>" },
    { wait = [[given()[4] == page]] },
    { input = ":Open filemanager %<CR>" },
    {
      wait = [[#given() == 5]],
      note = "the file manager: the file, or on Linux without one that selects, its folder",
    },

    { input = ":edit! new\\ page.html<CR>:messages clear<CR>" },
    { input = ":Open default %<CR>" },
    {
      wait = [[O.said("Path does not exist: ")]],
      note = "a page that was never saved: the message says why (longer than the screen in a deep temp folder)",
    },
    { input = ":messages clear<CR>:Open browser %<CR>" },
    { wait = [[O.said("file is not saved: ")]] },
    { input = ":messages clear<CR>:Open filemanager %<CR>" },
    { wait = [[O.said("Path does not exist: ")]] },
    { expect = [[eq(#given(), 5)]], note = "and none of them started a program" },
    { input = "ihello<Esc>:write<CR>:Open default %<CR>" },
    { wait = [[given()[6] == "new page.html"]], note = "the control: written, it opens" },

    {
      lua = [[require("open").setup({ picker = { enabled = true }, keymaps = { open_default = "<leader>oo" } })
      vim.cmd("enew!")
      _G.O.cursor_on("The guide is at https://example.test/guide for now.", "https://")]],
      note = "with the list of handlers switched on",
    },
    { input = " oo" },
    { wait = [[on_screen("Open with:")]], note = "the list is on the screen" },
    { input = "<Esc>" },
    { settle = 100 },
    { expect = [[eq(#given(), 6)]], note = "Esc starts nothing" },
    { input = " oo" },
    { wait = [[on_screen("Open with:")]] },
    { input = "1<CR>" },
    { wait = [[given()[7] == "guide"]], note = "the first entry is the browser" },
  },
  judge = {},
  manual = {},
}
