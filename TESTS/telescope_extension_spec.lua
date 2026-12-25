-- TESTS/telescope_extension_spec.lua — `:Telescope open` works without any code of the user's own.
-- Telescope requires `telescope._extensions.open` and takes `exports.open` from what it returns. A stand-in replaces
-- telescope.nvim; a second round takes it away.

return function(H)
  local EXT = "telescope._extensions.open"
  local real_loaded, real_preload = package.loaded["telescope"], package.preload["telescope"]

  -- open.setup() must not pull telescope in
  local asked = false
  package.loaded["telescope"] = nil
  package.preload["telescope"] = function()
    asked = true
    error("not installed")
  end
  require("open").setup({})
  H.falsy(asked, "setup() does not require telescope")

  -- without telescope.nvim the module loads and offers nothing
  package.loaded[EXT] = nil
  local ok, ext = pcall(require, EXT)
  H.ok(ok, "no error without telescope: " .. tostring(ext))
  H.falsy(type(ext) == "table" and ext.exports, "nothing exported without telescope")

  -- with telescope.nvim it registers the handler picker
  local registered
  package.preload["telescope"] = real_preload
  package.loaded["telescope"] = {
    register_extension = function(mod)
      registered = mod
      return mod
    end,
  }
  package.loaded[EXT] = nil
  ext = require(EXT)
  H.ok(registered and registered == ext, "registered through register_extension()")
  H.eq(
    ext.exports.open,
    require("open.integrations.telescope").picker,
    "exports.open is the handler picker"
  )

  package.loaded[EXT] = nil
  package.loaded["telescope"], package.preload["telescope"] = real_loaded, real_preload
end
