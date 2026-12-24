---@diagnostic disable: need-check-nil
-- TESTS/visual_selection_spec.lua — a call from Visual mode takes the selection that is active now. The `'<` `'>`
-- marks are only set when Visual mode is left, so they name the selection before this one.

return function(H)
  local context = require("open.context")

  local function selection(keys)
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.cmd("normal! " .. keys)
    local signals = context.gather()
    vim.cmd("normal! \27")
    return signals.visual
  end

  H.scratch({ "alpha beta", "gamma delta", "größe x" })

  H.eq(selection("v4l"), "alpha", "the first selection of the session")
  H.eq(selection("wve"), "beta", "not the previous one")
  H.eq(selection("V"), "alpha beta", "linewise")
  H.eq(selection("Vj"), "alpha beta\ngamma delta", "two lines stay two lines")
  H.eq(selection("$v0"), "alpha beta", "selected backwards")
  H.eq(selection("2jv2l"), "grö", "the last character is not cut in the middle of its bytes")
end
