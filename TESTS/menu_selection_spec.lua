---@diagnostic disable: need-check-nil
-- TESTS/menu_selection_spec.lua — a menu entry offered for a Visual selection opens that selection. The entry runs
-- after the menu has closed, when Visual mode is over and the cursor stands on one word of it.

return function(H)
  if not pcall(require, "ui.contextmenu") then
    print("n/a  ui.nvim is not there: no menu entries are built")
    return
  end

  local got
  require("open").setup({
    default_filemanager = "record",
    custom_handlers = {
      {
        key = "record",
        desc = "records what it got",
        run = function(ctx)
          got = ctx.text
          return true
        end,
      },
    },
  })
  local menu = require("open.integrations.menu")

  local function entry(name)
    for _, item in ipairs(menu.items()) do
      if item.name == name then return item end
    end
  end

  H.scratch({ "alpha beta gamma" })

  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  vim.cmd("normal! v9l")
  local open = entry("Open")
  vim.cmd("normal! \27")
  open.cmd()
  H.eq(got, "alpha beta", "the selection, not the word the cursor ended on")

  -- without a selection the entry looks when it runs
  vim.api.nvim_win_set_cursor(0, { 1, 0 })
  open = entry("Open")
  vim.api.nvim_win_set_cursor(0, { 1, 11 })
  open.cmd()
  H.eq(got, "gamma", "the word under the cursor")
end
