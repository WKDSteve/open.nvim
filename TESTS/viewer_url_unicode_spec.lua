---@diagnostic disable: need-check-nil
-- TESTS/viewer_url_unicode_spec.lua — the link list takes a whole URL: letters beyond ASCII, brackets and braces belong
-- to it (`https://müller.example` cut at the `ü` is `https://m`, another host). Prose that goes on without a blank
-- (typographic quotes, a no-break space, CJK punctuation) still ends it.

return function(H)
  require("open").setup({})
  local scan = require("open.viewer.scan")

  ---@param line string
  ---@param opts table|nil
  ---@return string targets  joined with a blank
  local function found(line, opts)
    local out = {}
    for _, lk in ipairs(scan.from_line(line, 1, opts)) do
      out[#out + 1] = lk.target
    end
    return table.concat(out, " ")
  end

  -- letters beyond ASCII
  for _, url in ipairs({
    "https://de.wikipedia.org/wiki/Köln",
    "https://müller.example/über",
    "https://en.wikipedia.org/wiki/Franco–Prussian_War",
    "https://en.wikipedia.org/wiki/O’Brien",
    "www.müller.example/日本",
    "https://ja.wikipedia.org/wiki/佐々木〆〇",
    -- brackets and braces
    "https://x.dev/a?f[0]=1&f[1]=2",
    "http://[::1]:8080/path",
    "https://x.dev/{id}/y",
    "https://x.dev/a?ids[]",
  }) do
    H.eq(found("see " .. url .. " now"), url, "the whole URL")
    H.eq(found("see " .. url .. ". And"), url, "without the full stop behind it")
  end

  -- what still ends a URL
  local a = "https://x.dev/a"
  for _, case in ipairs({
    { "[" .. a .. "]", "a bracket the URL did not open" },
    { "{" .. a .. "}", "a brace the URL did not open" },
    { "[" .. a .. "][1]", "a reference link" },
    { "„" .. a .. "“", "German quotes" },
    { "»" .. a .. "«", "guillemets" },
    { "‘" .. a .. "’", "single quotes" },
    { a .. "…", "an ellipsis" },
    { a .. "—and", "an em dash" },
    { a .. " ", "a trailing no-break space" },
    { a .. " more", "a no-break space" },
    { a .. "。次", "a CJK full stop" },
    { "（" .. a .. "）", "full-width parentheses" },
  }) do
    H.eq(found("see " .. case[1]), a, case[2])
  end

  H.eq(
    found("„https://a.dev/x“ and „https://b.dev/y“"),
    "https://a.dev/x https://b.dev/y",
    "both links"
  )
  local lk = scan.from_line("„https://a.dev/x“", 1)[1]
  H.eq(lk.col, #"„", "the column still counts the bytes of the quote")

  -- paths, too
  H.tmpdir(function(dir)
    H.write(dir .. "/M/other.md", "x")
    H.write(dir .. "/Müll/notes.md", "x")
    H.eq(
      found("see „" .. dir .. "/Müll/notes.md“ here", { paths = true, base_dir = dir }),
      dir .. "/Müll/notes.md",
      "a path with an umlaut is that file, not the folder its first letter names"
    )
  end)
end
