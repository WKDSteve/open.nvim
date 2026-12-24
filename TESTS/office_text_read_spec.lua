---@diagnostic disable: need-check-nil
-- TESTS/office_text_read_spec.lua — a `.msg`/`.oft` that is text is read into the buffer, whatever its name, and a
-- read that fails never lets `:w!` empty the file. Neovim 0.11 took `++edit` for a part of the name: every one failed.

local TEXT = "one\r\ntwo\r\n"

local function write(path, text)
  local fh = assert(io.open(path, "wb"))
  fh:write(text)
  fh:close()
end

local function read(path)
  local fh = assert(io.open(path, "rb"))
  local text = fh:read("*a")
  fh:close()
  return text
end

return function(H)
  require("open").setup({})
  local names = {
    "plain.msg",
    "form.oft",
    "a b.msg",
    "$HOME.msg",
    "`echo x`.msg",
    "pct%#.msg",
    "br[1].msg",
    "++edit x.msg",
    "ü'{a,b}.msg",
  }
  if vim.fn.has("win32") == 0 then
    vim.list_extend(names, {
      "a|b.msg",
      "back\\s.msg",
      'q"*?<cfile>.msg',
      "line\nbreak.msg",
      "tab\t\022.msg",
    })
  end

  H.tmpdir(function(dir)
    H.no_launch(function(seen)
      local has = vim.fn.has
      -- as this Neovim does it, and the way of 0.11 on a newer one
      for _, how in ipairs({ "", " as on 0.11" }) do
        if how ~= "" then
          vim.fn.has = function(feature)
            return feature == "nvim-0.12" and 0 or has(feature)
          end
        end
        for _, name in ipairs(names) do
          local path = dir .. "/" .. name
          write(path, TEXT)
          local buf = vim.fn.bufadd(path)
          vim.api.nvim_set_current_buf(buf)
          local label = vim.inspect(name) .. how
          H.eq(
            table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "|"),
            "one|two",
            label .. " is read"
          )
          H.eq(vim.bo[buf].fileformat, "dos", label .. " keeps its line ends")
          H.eq(vim.bo[buf].modified, false, label .. " is not modified")
          vim.cmd("silent write!")
          H.eq(read(path), TEXT, label .. " is the same after :w!")
          vim.api.nvim_buf_delete(buf, { force = true })
        end
      end
      vim.fn.has = has
      H.eq(#seen, 0, "nothing was started")

      -- the file cannot be read (it was there a moment ago, a share that is gone, a lock on Windows)
      local path = dir .. "/locked.msg"
      write(path, TEXT)
      local real = vim.api.nvim_cmd
      vim.api.nvim_cmd = function(cmd, opts)
        if cmd.cmd == "read" or cmd.cmd == "execute" then error("Vim:E484: Can't open file", 0) end
        return real(cmd, opts)
      end
      local buf = vim.fn.bufadd(path)
      local notify, told = vim.notify, {}
      vim.notify = function(msg)
        told[#told + 1] = tostring(msg)
      end
      pcall(vim.api.nvim_set_current_buf, buf)
      vim.notify = notify
      vim.api.nvim_cmd = real
      vim.api.nvim_set_current_buf(buf)
      pcall(vim.cmd, "silent write!")
      H.eq(read(path), TEXT, ":w! does not empty a file that could not be read")
      H.ok(table.concat(told, "\n"):find("E484", 1, true) ~= nil, "the failed read is told")

      vim.cmd("edit!")
      H.eq(vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1], "one", "the next :edit reads it")
      vim.api.nvim_buf_set_lines(buf, 0, 1, false, { "new" })
      vim.cmd("silent write")
      H.eq(read(path), "new\r\ntwo\r\n", "and it can be written again")
      vim.api.nvim_buf_delete(buf, { force = true })
    end)
  end)
end
