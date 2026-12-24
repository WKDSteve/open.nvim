-- What the editor looks like after an Office document went to its application: the text being written keeps its
-- changes and its window, however the document was reached (`:edit`, `gf`, a split), and a name with blanks, an umlaut
-- and a percent sign arrives whole. A search through the folder starts nothing. The openers are recording stand-ins
-- (TESTS/sheets/fixtures/openers.lua). The control: `:edit` of a document that is not there yet starts nothing and
-- keeps its new buffer.
return {
  id = "open.office-windows",
  feature = "open.office-open",
  task = "open.nvim/abnahme-system-oeffner-von-hand-fenster-gehen-wirklich-auf",
  title = "open.nvim: after :edit, gf and :split on Office documents the editor has its buffers, changes and windows",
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
      _G.O.write("-Bericht 100% für uns.docx", "PK\3\4 needle")
      _G.O.write("plan.xlsx", "PK\3\4 needle")
      _G.O.write("notes.md", "see plan.xlsx\n")
      require("open").setup({})
      _G.given = function()
        return vim.tbl_map(function(call)
          return vim.fs.basename(vim.fs.normalize(call.argv[#call.argv], { expand_env = false }))
        end, require("testing.fake_programs").read(vim.env.TESTING_FAKES))
      end
      -- the names of the listed buffers, the windows, and whether the text still has its changes
      _G.editor = function()
        local names = {}
        for _, buf in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
          names[#names + 1] = vim.fs.basename(buf.name)
        end
        return { table.concat(names, ","), #vim.api.nvim_list_wins(), text(), vim.bo.modified }
      end
      _G.before = { "notes.md", 1, "see plan.xlsx\nunsaved", true }]],
      note = "two documents and a note in a folder",
    },
    { input = ":edit notes.md<CR>ounsaved<Esc>" },
    { expect = [[eq(editor(), before)]], note = "the note, with a change that is not saved" },

    { input = ":edit ./-Bericht\\ 100\\%\\ für\\ uns.docx<CR>" },
    { wait = [[given()[1] == "-Bericht 100% für uns.docx"]], note = ":edit, the name whole" },
    {
      wait = [[vim.deep_equal(editor(), before)]],
      note = "back in the note, its change still there",
    },
    { expect = [[on_screen("unsaved")]], note = "on the screen too" },
    { input = "gg$gf" },
    { wait = [[given()[2] == "plan.xlsx"]], note = "gf on the name in the text" },
    { wait = [[vim.deep_equal(editor(), before)]] },
    { input = ":split plan.xlsx<CR>" },
    { wait = [[given()[3] == "plan.xlsx"]], note = "in a split" },
    {
      wait = [[vim.deep_equal(editor(), before)]],
      note = "the empty split is gone, the note is current",
    },

    { input = ":silent vimgrep /needle/j *<CR>" },
    { wait = [[#vim.fn.getqflist() == 2]], note = "a search finds the text in both documents" },
    { settle = 100 },
    { expect = [[eq(#given(), 3)]], note = "and opens neither" },

    { input = ":edit new.docx<CR>" },
    { settle = 100 },
    {
      expect = [[eq({ #given(), vim.fs.basename(vim.api.nvim_buf_get_name(0)) }, { 3, "new.docx" })]],
      note = "the control: a document that is not there is a new buffer, and starts nothing",
    },
  },
  judge = {},
  manual = {},
}
