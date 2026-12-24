---@diagnostic disable: need-check-nil
-- TESTS/viewer_percent_target_spec.lua — `%20` in a markdown link names the file with the space.

return function(H)
  require("open").setup({})
  local scan = require("open.viewer.scan")

  H.tmpdir(function(dir)
    H.write(dir .. "/my notes.md", "x")
    H.write(dir .. "/100%20.md", "x")

    local function target(link, base)
      return scan.from_line("[a](" .. link .. ")", 1, { base_dir = base or dir })[1].target
    end
    H.eq(target("my%20notes.md"), dir .. "/my notes.md", "percent-encoded space")
    H.eq(target("my%20notes.md#top"), dir .. "/my notes.md#top", "with a fragment")
    H.eq(target("100%20.md"), dir .. "/100%20.md", "a file of that very name wins")
  end)
end
