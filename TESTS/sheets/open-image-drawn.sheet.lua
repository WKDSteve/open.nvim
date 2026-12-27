-- `:Open image` with the real images.nvim: the picture goes to the terminal (OSC 1337, the protocol of WezTerm and
-- iTerm2), and no program of the system is started. A pty sheet sees the bytes the terminal gets, which no screen
-- shows. The control: images.nvim cannot draw the file (it is gone), so nothing is drawn.
-- Without `feature`: images.nvim is a neighbour that CI does not check out.
return {
  id = "open.image-drawn",
  task = "open.nvim/abnahme-runde-open-nvim-im-echten-editor",
  title = "open.nvim: :Open image with images.nvim draws the picture in the terminal and starts no program",
  engine = "pty",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[(function()
        for _, dir in ipairs({ vim.env.IMAGES_NVIM_DIR or "", vim.fn.getcwd() .. "/.deps/images.nvim",
          vim.fn.getcwd() .. "/../images.nvim", (vim.env.REPOS_DIR or "") .. "/images.nvim" }) do
          if dir ~= "" and vim.uv.fs_stat(dir .. "/lua/images/init.lua") then
            vim.opt.runtimepath:append(vim.fs.normalize(dir))
            return true
          end
        end
      end)()]],
      reason = "images.nvim is not beside this repository",
    },
    {
      lua = [[vim.fn.has("nvim-0.12") == 1]],
      reason = "images.nvim draws from Neovim 0.12 on (nvim_ui_send)",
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
  steps = {
    {
      lua = [[_G.O = dofile(vim.fn.getcwd() .. "/TESTS/sheets/fixtures/openers.lua")
      _G.O.prepare()
      _G.png = vim.base64.decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")
      _G.O.write("-größe-100%.png", _G.png)
      require("images").setup({ display = { assume_supported = true, hover_mode = "terminal" } })
      require("open").setup({})
      _G.O.cursor_on("The flow is drawn in -größe-100%.png below.", "-größe")]],
      note = "a picture with an odd name, the cursor on the name; the terminal counts as one that draws",
    },
    { keys = ":Open image<CR>" },
    { stream = [[\e]1337;File=inline=1;size=70;]], note = "the picture goes to the terminal" },
    { expect = [[#_G.O.calls() == 0]], note = "no program was started" },
    { expect = [[not _G.O.said("images.nvim not installed")]] },

    { lua = [[assert(os.remove("-größe-100%.png"))]], note = "the control: the file is gone" },
    { keys = ":Open image<CR>", ignore_errmsg = true },
    { stream = [[\e]1337;File=]], absent = true, timeout = 500, note = "nothing is drawn" },
    {
      expect = [[#_G.O.calls() == 0 and _G.O.said("does not exist")]],
      note = "nothing started, and it says why",
    },
  },
  judge = {},
  manual = {
    "Once in WezTerm: :Open image on a PNG shows the picture itself",
  },
}
