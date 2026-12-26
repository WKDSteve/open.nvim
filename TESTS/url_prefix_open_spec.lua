---@diagnostic disable: duplicate-set-field
-- TESTS/url_prefix_open_spec.lua -- only a web or mail address is opened without `lib.nvim.fs.open.ask_program`: a
-- `url:` in front of a path does not get past it. Nothing is opened: ask_program and the opener are stand-ins.

return function(H)
  require("open").setup({})
  local util = require("open.util")
  local ask_module = "lib.nvim.fs.open.ask_program"
  local real = package.loaded[ask_module]
  local asked, opened = {}, 0
  package.loaded[ask_module] = function(target)
    asked[#asked + 1] = target
  end

  ---@return integer asked
  ---@return integer opened
  local function ask(text, is_url)
    asked, opened = {}, 0
    util.ask({ text = text, is_url = is_url or false, is_path = false }, function()
      opened = opened + 1
      return true
    end)
    return #asked, opened
  end

  local ok, err = pcall(function()
    for _, text in ipairs({
      [[url:\\lib-far\share\x.exe]],
      [[url:C:\lib-none\x.exe]],
      [[URL:url:C:\lib-none\x.bat]],
      "url:file:///C:/lib-none/x.exe",
      "file:///C:/lib-none/x.exe",
      "ftp://lib-none.example/x.exe",
      "shell:startup",
      "http:calc",
      [[www.lib-none\..\x.exe]],
      "www.lib-none/../x.exe",
    }) do
      local questions, starts = ask(text)
      H.eq(questions, 1, "asked: " .. text)
      H.eq(starts, 0, "not opened behind the question: " .. text)
      H.eq(asked[1], text, "ask_program gets the text as it is")
    end
    for _, text in ipairs({
      "https://example.com/a.exe",
      "HTTP://example.com",
      "mailto:someone@example.com",
      "www.example.com",
      "www.example.com/a/b?c=1",
    }) do
      local questions, starts = ask(text, true)
      H.eq(questions, 0, "not asked: " .. text)
      H.eq(starts, 1, "opened: " .. text)
    end

    -- the default browser searches for plain text: there is no address to ask about
    local started, run = 0, util.run_detached
    util.run_detached = function()
      started = started + 1
      return true
    end
    asked = {}
    local searched, failure = pcall(function()
      require("open.registry").dispatch(
        "browser",
        { text = "notepad.exe", is_url = false, is_path = false }
      )
    end)
    util.run_detached = run
    if not searched then error(failure, 0) end
    H.eq(#asked, 0, "a search is not asked about")
    H.eq(started, 1, "the search is opened")
  end)
  package.loaded[ask_module] = real
  if not ok then error(err, 0) end
end
