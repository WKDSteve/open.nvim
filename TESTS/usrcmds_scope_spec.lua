---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/usrcmds_scope_spec.lua — the scope of `:Open` is everything behind the target, as it was typed: a blank does
-- not cut a path short (`path=C:\My Docs` is not `C:\My`), and the `\\` in front of a share stays.

return function(H)
  local got
  require("open").setup({
    custom_handlers = {
      {
        key = "record",
        desc = "records what it got",
        run = function(ctx)
          got = ctx
          return true
        end,
      },
    },
  })

  H.tmpdir(function(dir)
    local file = dir .. "/My Docs/a  b.txt"
    H.write(file, "the file")
    H.write(dir .. "/My", "another file, of the name in front of the blank")

    local function run(args)
      got = nil
      vim.cmd("Open record " .. args)
      return got and got.path or nil
    end

    H.eq(run("path=" .. file), file, "blanks in a path, two in a row too")
    H.eq(run("path=" .. (file:gsub(" ", "\\ "))), file, "escaped blanks as before")
    H.eq(run("path=" .. dir .. "/My"), dir .. "/My", "a path without a blank as before")

    -- what reaches the context, without a look at the share
    local context = require("open.context")
    local resolve, seen = context.resolve, nil
    context.resolve = function(arg)
      seen = arg
      return nil
    end
    local ok, err = pcall(function()
      vim.cmd([[Open record path=\\server\share\My Docs\a.txt]])
      H.eq(seen, [[path=\\server\share\My Docs\a.txt]], "a share keeps its two backslashes")
      vim.cmd("Open record   cfile  ")
      H.eq(seen, "cfile", "blanks around a scope are not part of it")
      vim.cmd("Open record two words")
      H.eq(seen, "two words", "plain text is not cut at the blank")
      vim.cmd("Open record")
      H.eq(seen, nil, "no scope")
    end)
    context.resolve = resolve
    if not ok then error(err, 0) end
  end)
end
