---@diagnostic disable: need-check-nil
-- TESTS/default_missing_spec.lua — `default` and `image` do not hand the system a file that is not on disk. A URI of
-- any scheme still goes through.

return function(H)
  require("open").setup({})
  local registry = require("open.registry")

  H.tmpdir(function(dir)
    H.no_launch(function(seen)
      for _, key in ipairs({ "default", "image" }) do
        local before = #seen
        H.eq(registry.dispatch(key, { text = dir .. "/not-there.png" }), false, key)
        H.eq(#seen, before, key .. ": nothing was started")
        for _, uri in ipairs({ "mailto:a@example.com", "https://example.com/x.png" }) do
          H.eq(registry.dispatch(key, { text = uri }), true, key .. " " .. uri)
          H.eq(#seen, before + 1, key .. " opens " .. uri)
          before = #seen
        end
      end
    end)
  end)
end
