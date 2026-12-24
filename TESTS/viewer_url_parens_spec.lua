---@diagnostic disable: need-check-nil
-- TESTS/viewer_url_parens_spec.lua — parentheses that belong to a URL stay part of it.

return function(H)
  local scan = require("open.viewer.scan")

  local function targets(line)
    local out = {}
    for _, lk in ipairs(scan.from_line(line, 1, {})) do
      out[#out + 1] = lk.target
    end
    return table.concat(out, " ")
  end

  local wiki = "https://en.wikipedia.org/wiki/Foo_(bar)"
  H.eq(targets("see " .. wiki), wiki, "bare URL with parentheses")
  H.eq(targets("(see " .. wiki .. ")."), wiki, "in a parenthesis")
  H.eq(targets("[w](" .. wiki .. ")"), wiki, "markdown link with parentheses")
  H.eq(targets("[a](x) (https://example.com/b)"), "x https://example.com/b", "two links")
  H.eq(
    targets("(https://a.example),(https://b.example)"),
    "https://a.example https://b.example",
    "a parenthesis the URL did not open ends it"
  )
end
