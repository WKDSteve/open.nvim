-- An Outlook message chosen with <CR> in the tree of the real filetree.nvim: the mail goes to its application once,
-- the tree and the note beside it stay as they are. filetree.nvim opens a .msg outside itself (its `system_exts`); with
-- that switched off it is an `:edit` and the redirect of open.nvim does it. Both ways are here. The message is made here
-- (open-msg.sheet.lua says how), the openers are recording stand-ins. The control: with the redirect alone, <CR> on a
-- text .msg shows the text beside the tree.
-- Without `feature`: filetree.nvim is a neighbour that CI does not check out.
return {
  id = "open.msg-filetree",
  task = "open.nvim/abnahme-system-oeffner-von-hand-fenster-gehen-wirklich-auf",
  title = "open.nvim: <CR> on an Outlook .msg in filetree.nvim opens it outside and leaves the windows alone",
  engine = "rpc",
  sizes = { { rows = 20, cols = 120 } },
  limits = { wait = 10000, settle = 2000 }, -- a busy machine answers slowly
  requires = {
    {
      lua = [[(function()
        for _, dir in ipairs({ vim.env.FILETREE_NVIM_DIR or "", vim.fn.getcwd() .. "/.deps/filetree.nvim",
          vim.fn.getcwd() .. "/../filetree.nvim", (vim.env.REPOS_DIR or "") .. "/filetree.nvim" }) do
          if dir ~= "" and vim.uv.fs_stat(dir .. "/lua/filetree/init.lua") then
            vim.opt.runtimepath:append(vim.fs.normalize(dir))
            return true
          end
        end
      end)()]],
      reason = "filetree.nvim is not beside this repository",
    },
  },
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
      _G.work = vim.fs.normalize(vim.uv.fs_realpath(_G.O.prepare()))
      _G.mail = "-Angebot für 100%.msg"
      _G.O.write(_G.mail, "\208\207\017\224\161\177\026\225" .. ("\0"):rep(16) .. "\62\0\3\0\254\255\9\0" .. ("\0"):rep(480))
      _G.O.write("Pose.msg", "float64 x\n")
      _G.O.write("notes.md", "a note\n")
      require("open").setup({})
      vim.cmd.edit("notes.md")
      _G.note_win = vim.api.nvim_get_current_win()
      _G.filetree = function(system_exts)
        require("filetree").setup({
          adapter = "native",
          native = { watch = false },
          features = {
            file_watcher = { enabled = false },
            auto_reveal = { enabled = false },
            git_status = { enabled = false },
            close_on_open = { enabled = false },
            preview = { system_exts = system_exts },
          },
        })
      end
      _G.filetree()
      _G.tree = require("filetree").adapter()
      _G.tree.toggle_at("left", { dir = _G.work })
      _G.on = function(name)
        vim.api.nvim_set_current_win(_G.tree.get_winid())
        vim.api.nvim_win_set_cursor(0, { _G.tree.get_node_line(_G.work .. "/" .. name), 0 })
      end
      _G.beside = function()
        return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(_G.note_win), 0, -1, false), "\n")
      end]],
      note = "the tree on the left, a note beside it",
    },
    { wait = [[tree.get_node_line(work .. "/" .. mail) ~= nil]], note = "the tree is drawn" },
    { lua = [[_G.on(_G.mail)]], note = "the cursor on the mail" },
    { keys = "<CR>" },
    { wait = [[#_G.O.calls() == 1]], note = "one opener was started, by filetree.nvim" },
    {
      expect = [[eq(vim.fs.basename(vim.fs.normalize(_G.O.last_arg(), { expand_env = false })), mail)]],
      note = "with the mail",
    },
    { lua = [[_G.filetree({})]], note = "filetree.nvim leaves a .msg to the editor" },
    -- the new setup draws the tree again a moment later, with the cursor on its first line
    { settle = 3000 },
    { lua = [[_G.on(_G.mail)]] },
    { keys = "<CR>" },
    { wait = [[#_G.O.calls() == 2]], note = "one more, by open.nvim" },
    { expect = [[eq(_G.O.calls()[2], _G.O.calls()[1])]], note = "the same start" },
    { wait = [[vim.fn.bufnr("Angebot") == -1]], note = "no empty buffer is left" },
    {
      expect = [[eq({ #vim.api.nvim_list_wins(), beside() }, { 2, "a note" })]],
      note = "the tree and the note are still there",
    },
    { lua = [[_G.on("Pose.msg")]], note = "the control: the text .msg" },
    { keys = "<CR>" },
    { wait = [[beside() == "float64 x"]], note = "is shown beside the tree" },
    { expect = [[eq(#_G.O.calls(), 2)]], note = "and starts nothing" },
  },
  judge = {},
  manual = {},
}
