---@diagnostic disable: duplicate-set-field
-- TESTS/ask_program_spec.lua — a file the text of a buffer names is asked about before the system runs it: the full path
-- is shown and nothing starts without a yes. Not asked: a file that is only shown, and one the user named or a tree gave.
-- Nothing is started: jobstart and vim.system are replaced.

return function(H)
  require("open").setup({})
  local open, context, platform = require("open"), require("open.context"), require("open.platform")
  local dir = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)[/\\]")) .. "/open_ask_program"
  vim.fn.mkdir(dir, "p")
  for _, name in ipairs({ "tool.exe", "notes.txt", "run.sh" }) do
    vim.fn.writefile({ "x" }, dir .. "/" .. name)
  end

  local real = {
    is_program = package.loaded["lib.nvim.fs.open.is_program"],
    dialog = package.loaded["lib.nvim.ui.dialog"],
    default = package.loaded["lib.nvim.cross.open_default"],
    uis = vim.api.nvim_list_uis,
    get = platform.get,
    notify = vim.notify,
    gather = context.gather,
  }
  local asked, opened, uis = {}, {}, { {} }
  package.loaded["lib.nvim.fs.open.is_program"] = {
    link = function() end,
    path = function(path)
      return path:match("%.exe$") ~= nil or path:match("%.sh$") ~= nil
    end,
  }
  package.loaded["lib.nvim.ui.dialog"] = {
    yesno = function(question, _, cb, opts)
      asked[#asked + 1] = { question = question, answer = cb, opts = opts }
    end,
  }
  package.loaded["lib.nvim.cross.open_default"] = function(target)
    opened[#opened + 1] = target
    return true
  end
  vim.api.nvim_list_uis = function()
    return uis
  end
  platform.get = function()
    return { is_win = true }
  end
  vim.notify = function() end

  vim.cmd.enew({ bang = true })
  vim.api.nvim_buf_set_name(0, dir .. "/page.md")
  local function cursor_on(text)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { text })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    asked, opened = {}, {}
  end

  local ok, err = pcall(H.no_launch, function(seen)
    for _, named in ipairs({ "", "cfile" }) do
      local scope = named ~= "" and named or nil
      for _, key in ipairs({ "default", "image" }) do
        local what = key .. " " .. named
        cursor_on("./tool.exe")
        local opened_now, _, waiting = open.open(key, scope)
        H.eq(opened_now, nil, what .. ": no success while the question is open")
        H.eq(waiting, "question", what .. ": says that a question is on screen")
        H.eq(#asked, 1, what .. ": asked")
        H.eq(#opened, 0, what .. ": nothing starts before the answer")
        -- Neovim 0.13 on Windows spells the folder of a buffer with `/`
        H.ok(
          asked[1].question:gsub("\\", "/"):find(vim.fs.normalize(dir), 1, true),
          what .. ": the full path is shown"
        )
        H.eq(asked[1].opts.unprompted, true, what .. ": keys typed before do not count")
        asked[1].answer(false)
        H.eq(#opened, 0, what .. ": no")
        asked[1].answer(true)
        H.eq(#opened, 1, what .. ": yes")

        cursor_on("./notes.txt")
        local now, _, none = open.open(key, scope)
        H.ok(now)
        H.eq(none, nil, what .. ": nothing is waiting")
        H.eq(#asked, 0, what .. ": a text file is not asked about")
        H.eq(#opened, 1, what .. ": but opened")
      end
    end

    cursor_on("./tool.exe")
    H.eq(open.open("browser"), nil, "browser: no success while the question is open")
    H.eq(#asked, 1, "browser: asked")
    H.eq(#seen, 0, "browser: nothing starts before the answer")
    asked[1].answer(true)
    H.eq(#seen, 1, "browser: yes")
    cursor_on("https://example.com/a.exe")
    H.ok(open.open("browser"))
    H.eq(#asked, 0, "a web address is not asked about")
    H.eq(#seen, 2)

    -- the user named it, or a tree did
    cursor_on("./notes.txt")
    H.ok(open.open("default", "path=" .. dir .. "/tool.exe"))
    H.ok(open.open("default", dir .. "/tool.exe"))
    context.gather = function()
      return { tree_path = dir .. "/tool.exe" }
    end
    H.ok(open.open("default"))
    context.gather = real.gather
    H.eq(#asked, 0, "a chosen file is not asked about")
    H.eq(#opened, 3)

    -- in the editor nothing is run
    cursor_on("./run.sh")
    H.ok(open.open("split"))
    H.eq(#asked, 0, "a script that opens in the editor is not asked about")
    H.eq(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "run.sh")
    vim.cmd.close()

    uis = {}
    cursor_on("./tool.exe")
    H.falsy(open.open("default"), "without a user interface it is refused")
    H.eq(#asked + #opened, 0)
  end)

  package.loaded["lib.nvim.fs.open.is_program"] = real.is_program
  package.loaded["lib.nvim.ui.dialog"] = real.dialog
  package.loaded["lib.nvim.cross.open_default"] = real.default
  vim.api.nvim_list_uis, platform.get, vim.notify, context.gather =
    real.uis, real.get, real.notify, real.gather
  vim.cmd.enew({ bang = true })
  vim.fn.delete(dir, "rf")
  if not ok then error(err, 0) end
end
