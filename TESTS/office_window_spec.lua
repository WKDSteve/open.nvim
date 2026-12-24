---@diagnostic disable: need-check-nil
-- TESTS/office_window_spec.lua — an Office document opened beside another window (a tree, a split) goes outside and
-- leaves the window it was opened in, with the buffer that was in it.

return function(H)
  require("open").setup({})

  H.tmpdir(function(dir)
    H.write(dir .. "/a.docx", "PK\3\4")
    H.write(dir .. "/note.md", "a note\n")
    local doc = vim.fn.fnameescape(dir .. "/a.docx")
    ---@param seen string[][]
    ---@param count integer
    local function opened(seen, count)
      vim.wait(1000, function()
        return #seen == count and vim.fn.bufnr("a.docx") == -1
      end, 5)
      H.eq(#seen, count, "the document went outside")
      H.eq(vim.fn.bufnr("a.docx"), -1, "no placeholder is left")
    end

    H.no_launch(function(seen)
      vim.cmd("silent only")
      vim.cmd.edit(vim.fn.fnameescape(dir .. "/note.md"))
      local note, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
      vim.cmd("topleft vnew")
      local tree = vim.api.nvim_get_current_win()
      vim.api.nvim_set_current_win(win)
      vim.wait(20)

      vim.cmd.edit(doc)
      opened(seen, 1)
      H.ok(vim.api.nvim_win_is_valid(win), "the window stays")
      H.eq(#vim.api.nvim_list_wins(), 2, "as does the other one")
      if vim.api.nvim_win_is_valid(win) then
        H.eq(vim.api.nvim_win_get_buf(win), note, "it shows the note again")
        H.eq(vim.api.nvim_get_current_win(), win, "and is the current one")

        vim.cmd("split " .. doc)
        opened(seen, 2)
        H.eq(#vim.api.nvim_list_wins(), 2, "a split made for the document is gone")
        H.eq(vim.api.nvim_get_current_win(), win, "back in the note")

        -- an empty [No Name] buffer is taken over by :edit, so there is none to go back to
        vim.cmd("enew")
        vim.wait(20)
        vim.cmd.edit(doc)
        opened(seen, 3)
        H.ok(vim.api.nvim_win_is_valid(win), "the window of an empty buffer stays too")
        H.eq(#vim.api.nvim_list_wins(), 2, "with nothing closed")
      end
      pcall(vim.api.nvim_win_close, tree, true)
    end)
  end)
end
