---@diagnostic disable: need-check-nil
-- TESTS/viewer_url_quote_spec.lua — the quote or emphasis mark that closes around a URL is not part of it.

return function(H)
  local scan = require("open.viewer.scan")

  local function targets(line)
    local out = {}
    for _, lk in ipairs(scan.from_line(line, 1, {})) do
      out[#out + 1] = lk.target
    end
    return table.concat(out, " ")
  end

  H.eq(
    targets("url = 'https://example.com/a'"),
    "https://example.com/a",
    "closing quote of a string"
  )
  H.eq(targets("**https://example.com/a**"), "https://example.com/a", "bold")
end
