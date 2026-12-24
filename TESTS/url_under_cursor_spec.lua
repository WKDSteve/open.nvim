---@diagnostic disable: need-check-nil
-- TESTS/url_under_cursor_spec.lua — a URL in quotes, brackets or a markdown link is that URL, not a text to search for.

return function(H)
  require("open").setup({})
  local context = require("open.context")

  local function text_for(cword, target)
    local ctx = context.resolve(nil, target or "browser", { cword = cword })
    return ctx.text, ctx.is_url
  end

  for cword, url in pairs({
    ['"https://example.com/a",'] = "https://example.com/a",
    ["'https://example.com/a'"] = "https://example.com/a",
    ["(https://example.com/a)."] = "https://example.com/a",
    ["<https://example.com/a>"] = "https://example.com/a",
    ["[docs](https://example.com/a)"] = "https://example.com/a",
    ['href="https://example.com/a?x=1&y=2">'] = "https://example.com/a?x=1&y=2",
    ["https://en.wikipedia.org/wiki/Foo_(bar)"] = "https://en.wikipedia.org/wiki/Foo_(bar)",
    ["(https://en.wikipedia.org/wiki/Foo_(bar))"] = "https://en.wikipedia.org/wiki/Foo_(bar)",
    ["https://example.com/a."] = "https://example.com/a",
    ["(www.example.com)"] = "www.example.com",
    -- `_` and `*` are part of a URL unless the same mark opened it
    ["https://youtu.be/abc_"] = "https://youtu.be/abc_",
    ["(https://youtu.be/abc_)"] = "https://youtu.be/abc_",
    ["_https://example.com/a_"] = "https://example.com/a",
    ["(https://a.example),(https://b.example)"] = "https://a.example",
  }) do
    local text, is_url = text_for(cword)
    H.eq(text, url, cword)
    H.ok(is_url, cword .. " is a URL")
  end

  H.eq(
    text_for("foo(https://example.com)"),
    "foo(https://example.com)",
    "a word that only contains a URL stays"
  )
  H.eq(
    text_for('"https://example.com/a",', "notepad"),
    '"https://example.com/a",',
    "notepad gets the text as it is"
  )
end
