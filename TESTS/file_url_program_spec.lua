---@diagnostic disable: duplicate-set-field
-- TESTS/file_url_program_spec.lua — a `file://` link to a program is reported, not opened: the protocol handler of
-- Windows would start it, and the link is only text in a buffer.

return function(H)
  require("open").setup({})
  local platform = require("open.platform")
  local registry = require("open.registry")
  local orig_get = platform.get
  platform.get = function()
    return { is_win = true }
  end

  local ok, err = pcall(H.no_launch, function(seen)
    for _, url in ipairs({
      "file:///C:/tmp/a.exe",
      "FILE:///C:/tmp/a.BAT",
      "file://server/share/a.lnk",
      "file:///C:/tmp/a%2Ejs",
      "file:///C:/tmp/a.exe.",
      "file:///C:/tmp/a.exe%20",
      "file:///C:/tmp/a.cmd?x=1#y",
      "file:///C:/tmp/a#b.exe",
    }) do
      H.falsy(registry.dispatch("browser", { text = url, is_url = true }), url .. " is refused")
      H.eq(#seen, 0, url .. " starts nothing")
    end

    for i, url in ipairs({
      "file:///C:/tmp/a.html",
      "file:///C:/tmp/a.exe.html",
      "file:///C:/tmp/",
      "https://example.com/a.exe",
      "https://example.com",
    }) do
      registry.dispatch("browser", { text = url, is_url = true })
      H.eq(#seen, i, url .. " is opened")
      H.eq(seen[i][3], url)
    end
  end)
  platform.get = orig_get
  if not ok then error(err, 0) end
end
