---@diagnostic disable: need-check-nil
-- TESTS/office_new_file_spec.lua — `:edit new.docx` for a file that does not exist starts nothing and keeps the buffer.

return function(H)
  require("open").setup({})

  H.tmpdir(function(dir)
    H.no_launch(function(seen)
      vim.cmd.edit(vim.fn.fnameescape(dir .. "/new.docx"))
      local buf = vim.api.nvim_get_current_buf()
      vim.wait(50)
      H.eq(#seen, 0, "nothing was started")
      H.ok(vim.api.nvim_buf_is_valid(buf), "the buffer stays")
      vim.cmd.edit(vim.fn.fnameescape(dir .. "/new.msg"))
      vim.wait(50)
      H.eq(#seen, 0, "a new .msg starts nothing either")
    end)
  end)
end
