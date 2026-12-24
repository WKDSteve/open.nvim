---@diagnostic disable: need-check-nil
-- TESTS/viewer_link_title_spec.lua — the title of a markdown link is not part of its target.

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
    targets('[w](https://example.com/a "The title")'),
    "https://example.com/a",
    "a title is not the target"
  )
  H.eq(
    targets("[w](https://example.com/a 'The title')"),
    "https://example.com/a",
    "single-quoted title"
  )
end
