-- TESTS/telescope_selection_spec.lua — the handler picker.
-- <CR> before the Telescope list is there: nothing is selected yet. telescope's get_selected_entry() is one global for
-- all pickers and still names the entry of the last one; taking that acted on something this picker never offered.

return function(H)
  local selected ---@type table|nil what is selected in this picker
  local press_enter
  local real = {}
  for name, mod in pairs({
    ["telescope"] = {
      register_extension = function(ext)
        return ext
      end,
    },
    ["telescope.pickers"] = {
      new = function(_, opts)
        return {
          find = function()
            opts.attach_mappings(1, function() end)
          end,
        }
      end,
    },
    ["telescope.finders"] = { new_table = function() end },
    ["telescope.config"] = { values = { generic_sorter = function() end } },
    ["telescope.previewers"] = { new_buffer_previewer = function() end },
    ["telescope.actions"] = {
      close = function() end,
      select_default = {
        replace = function(_, fn)
          press_enter = fn
        end,
      },
    },
    ["telescope.actions.state"] = {
      -- one global for all pickers: the entry of the last one
      get_selected_entry = function()
        return { value = { key = "last picker" } }
      end,
      get_current_picker = function()
        return {
          get_selection = function()
            return selected
          end,
        }
      end,
    },
  }) do
    real[name] = package.loaded[name] or false
    package.loaded[name] = mod
  end

  require("open").setup({})
  local registry, context = require("open.registry"), require("open.context")
  local dispatch, resolve, opened = registry.dispatch, context.resolve, {}
  registry.dispatch = function(key)
    opened[#opened + 1] = key
  end
  context.resolve = function()
    return { text = "x" }
  end
  package.loaded["open.integrations.telescope"] = nil
  require("open.integrations.telescope").picker({})
  vim.wait(1000, function()
    return press_enter ~= nil
  end, 5)

  press_enter()
  H.eq(#opened, 0, "an early <CR> runs no handler")
  selected = { value = { key = "browser" } }
  press_enter()
  H.eq(opened[1], "browser", "with the list there it is the selected handler")

  registry.dispatch, context.resolve = dispatch, resolve
  package.loaded["open.integrations.telescope"] = nil
  for name, mod in pairs(real) do
    package.loaded[name] = mod or nil
  end
end
