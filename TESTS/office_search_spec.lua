---@diagnostic disable: need-check-nil
-- TESTS/office_search_spec.lua — a search through a folder with Office documents starts no program for them.

return function(H)
  require("open").setup({})

  H.tmpdir(function(dir)
    H.write(dir .. "/a.docx", "PK\3\4 needle\n")
    H.write(dir .. "/b.xlsx", "PK\3\4 needle\n")
    H.write(dir .. "/c.txt", "needle\n")
    H.no_launch(function(seen)
      vim.cmd("silent vimgrep /needle/j " .. vim.fn.fnameescape(dir) .. "/*")
      vim.wait(50)
      H.eq(#seen, 0, ":vimgrep starts nothing")
      H.eq(#vim.fn.getqflist(), 3, "and searches the documents like any other file")
      vim.fn.setqflist({}, "f")

      local buf = vim.fn.bufadd(dir .. "/a.docx")
      vim.fn.bufload(buf)
      vim.wait(50)
      H.eq(#seen, 0, "bufload() starts nothing")
      H.ok(vim.api.nvim_buf_is_loaded(buf), "and gives the plugin that asked for it the buffer")
      vim.api.nvim_buf_delete(buf, { force = true })

      vim.cmd.edit(vim.fn.fnameescape(dir .. "/a.docx"))
      vim.wait(50)
      H.eq(#seen, 1, ":edit still opens it outside")
    end)
  end)
end
