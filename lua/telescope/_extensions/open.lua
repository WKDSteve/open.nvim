---@module 'telescope._extensions.open'
-- Telescope loads this module itself for `:Telescope open` (and `load_extension("open")`);
-- open.nvim never requires it. Without telescope.nvim it is an empty module, not an error.

local ok, telescope = pcall(require, "telescope")
if not ok then return {} end

return telescope.register_extension(require("open.integrations.telescope").extension())
