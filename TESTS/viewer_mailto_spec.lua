---@diagnostic disable: need-check-nil
-- TESTS/viewer_mailto_spec.lua — `mailto:` in a markdown link is a link, not a file name.

return function(H)
  require("open").setup({})
  local scan = require("open.viewer.scan")

  local mail = scan.from_line("[m](mailto:a@example.com)", 1, { base_dir = "C:/base" })[1]
  H.eq(mail.target, "mailto:a@example.com", "not joined to the folder of the file")
  H.ok(mail.is_url, "opened like a URL")
end
