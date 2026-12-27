---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/browser_address_search_spec.lua — an address is never searched for: `mailto:` and `scheme://` under the cursor
-- go out as they are (or are asked about), and a text with a password in an address is not sent to a search engine.
-- Nothing is started: the starts are only recorded.

return function(H)
  require("open").setup({})
  local context = require("open.context")
  local platform = require("open.platform")
  local registry = require("open.registry")
  local util = require("open.util")

  local get, find, find_exec = platform.get, util.find_windows_browser, util.find_exec
  platform.get = function()
    return { is_win = true }
  end
  util.find_windows_browser = function()
    return "C:\\Apps\\firefox.exe"
  end

  local ok, err = pcall(H.no_launch, function(seen)
    ---The text the browser gets for `line` with the cursor on its last word.
    ---@param key string
    ---@param line string
    ---@return string|nil opened  the last argument of the one start
    ---@return string searched  every argument of every start that is a search
    local function open(key, line)
      H.scratch({ line })
      vim.api.nvim_win_set_cursor(0, { 1, #line - 1 })
      local before = #seen
      registry.dispatch(key, context.resolve(nil, key))
      local searched = {}
      for i = before + 1, #seen do
        local last = seen[i][#seen[i]]
        if last:find("google.com/search", 1, true) then searched[#searched + 1] = last end
      end
      return #seen > before and seen[#seen][#seen[#seen]] or nil, table.concat(searched, " ")
    end

    for _, case in ipairs({
      { "mailto:ann@example.com", "mailto:ann@example.com" },
      { "[mail](mailto:ann@example.com)", "mailto:ann@example.com" },
      { "<mailto:ann@www.example.com>", "mailto:ann@www.example.com" },
    }) do
      local opened, searched = open("browser", case[1])
      H.eq(searched, "", case[1] .. " is not searched for")
      H.eq(opened, case[2], case[1] .. " is opened")
    end

    for _, line in ipairs({
      "postgres://ann:secret@db.example/app",
      '"postgres://ann:secret@db.example/app"',
      "DATABASE_URL=postgres://ann:secret@db.example/app",
      "ssh://ann@host.example",
    }) do
      local opened, searched = open("browser", line)
      H.eq(searched, "", line .. " is not searched for")
      -- the system decides what an ssh or postgres address starts: nobody can be asked here
      H.eq(opened, nil, line .. " is not opened without a yes")
      local _, named = open("firefox", line)
      H.eq(named, "", line .. " is not searched for by a named browser either")
    end

    local opened = open("firefox", "ssh://host.example/x")
    H.eq(opened, "ssh://host.example/x", "a named browser gets the address as it is")

    local plain = open("browser", "word")
    H.eq(plain, "https://www.google.com/search?q=word", "plain text is still searched for")
    local colon = open("browser", "note:")
    H.eq(colon, "https://www.google.com/search?q=note%3A", "a word with a colon, too")
  end)

  platform.get, util.find_windows_browser, util.find_exec = get, find, find_exec
  if not ok then error(err, 0) end
end
