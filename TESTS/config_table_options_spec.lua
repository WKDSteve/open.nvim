---@diagnostic disable: need-check-nil, assign-type-mismatch
-- TESTS/config_table_options_spec.lua — `keywords`, `keymaps` and `viewer.commands` of the wrong type are reported and
-- replaced by the default; `setup()` does not raise.

return function(H)
  local config = require("open.config")

  for name, opts in pairs({
    keywords = { keywords = "x" },
    keymaps = { keymaps = "x" },
    ["viewer.commands"] = { viewer = { commands = true } },
  }) do
    local ok, err = pcall(require("open").setup, opts)
    H.ok(ok, name .. ": " .. tostring(err))
    H.contains(table.concat(config.issues(), "\n"), "'" .. name .. "'", name .. " is reported")
  end
end
