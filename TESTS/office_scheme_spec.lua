---@diagnostic disable: need-check-nil
-- TESTS/office_scheme_spec.lua — a buffer of another plugin (`fugitive://…/report.docx`) is its own: the redirect
-- neither starts a program for it nor wipes it.

return function(H)
  require("open").setup({})
  local group = vim.api.nvim_create_augroup("open_spec_virtual", {})
  vim.api.nvim_create_autocmd("BufReadCmd", {
    group = group,
    pattern = "virtual://*",
    callback = function(a)
      vim.api.nvim_buf_set_lines(a.buf, 0, -1, false, { "content of the other plugin" })
    end,
  })

  H.no_launch(function(seen)
    vim.cmd.edit("virtual://repo//0/report.docx")
    local buf = vim.api.nvim_get_current_buf()
    vim.wait(50)
    H.eq(#seen, 0, "nothing was started")
    H.ok(vim.api.nvim_buf_is_valid(buf), "the buffer stays")
  end)
  vim.api.nvim_del_augroup_by_id(group)
end
