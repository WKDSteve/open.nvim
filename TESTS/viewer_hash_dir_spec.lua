---@diagnostic disable: need-check-nil
-- TESTS/viewer_hash_dir_spec.lua — a `#` in a folder name is no fragment.

return function(H)
  require("open").setup({})
  local viewer = require("open.viewer")
  local registry = require("open.registry")

  H.tmpdir(function(dir)
    H.write(dir .. "/C#/x.md", "# Sec")

    local orig = registry.dispatch
    local seen
    registry.dispatch = function(_, ctx)
      seen = ctx.path
      return true
    end
    for _, t in ipairs({ dir .. "/C#/x.md", dir .. "/C#/x.md#sec" }) do
      seen = nil
      viewer.open({ target = t })
      H.eq(seen, dir .. "/C#/x.md", t)
    end
    registry.dispatch = orig
  end)
end
