---@diagnostic disable: need-check-nil
-- TESTS/literal_path_scope_spec.lua — `path=` names a file that exists under exactly that name before anything in it is
-- expanded as a variable.

return function(H)
  require("open").setup({})
  local context = require("open.context")

  H.tmpdir(function(dir)
    vim.env.OPEN_NVIM_SPEC = "elsewhere"
    local file = dir .. "/$OPEN_NVIM_SPEC.md"
    H.write(file, "x")
    local ctx = context.resolve("path=" .. file, "split", {})
    H.eq(ctx.text, file)
    H.ok(ctx.is_path, "the file is found")

    H.eq(
      context.resolve("path=$OPEN_NVIM_SPEC/y", "split", {}).text,
      "elsewhere/y",
      "else it is expanded"
    )
    vim.env.OPEN_NVIM_SPEC = nil
  end)
end
