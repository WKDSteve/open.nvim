---@diagnostic disable: need-check-nil
-- TESTS/filemanager_missing_spec.lua — a path that is not on disk is not handed to the file manager: explorer.exe
-- answers it with an unrelated folder window.

return function(H)
  require("open").setup({})
  local registry = require("open.registry")

  H.tmpdir(function(dir)
    H.no_launch(function(seen)
      H.eq(registry.dispatch("filemanager", { text = dir .. "/not-there.txt" }), false)
      H.eq(#seen, 0, "nothing was started")
      H.eq(registry.dispatch("filemanager", { text = dir, path = dir, is_path = true }), true)
      H.eq(#seen, 1, "an existing folder is still opened")
    end)
  end)
end
