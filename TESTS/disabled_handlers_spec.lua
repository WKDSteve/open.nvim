-- Test code: when something here comes back nil this file must crash and
-- name it, not silently pass.
---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/disabled_handlers_spec.lua -- a handler switched off via `opts.handlers`
-- is offered nowhere: not to the picker, not in the context menu. Choosing one
-- could only end in an error, which says that it is switched off.

return function(H)
  -- open.bindings.keymaps keeps the registry it was loaded with: load it before the registry is replaced.
  local orig_registry = require("open.registry")
  require("open.bindings.keymaps")
  local orig_picker = package.loaded["open.picker"]

  local offered
  package.loaded["open.picker"] = {
    select = function(candidates)
      offered = candidates
    end,
  }

  --- Set up with an empty registry: an earlier spec may have filled the shared one.
  local function setup(handlers)
    package.loaded["open.registry"] = nil
    require("open").setup({ handlers = handlers, picker = { enabled = true } })
  end

  local context = require("open.context")

  local ok, err = pcall(function()
    H.tmpdir(function(dir)
      H.write(dir .. "/entry.txt", "x")
      local path_signals = { cfile_path = dir .. "/entry.txt" }
      local url_signals = { cword = "https://example.com" }

      -- candidate_targets(): only registered keys ----------------------------
      setup({ "filemanager", "browser" })
      H.eq(
        table.concat(context.candidate_targets(path_signals), ","),
        "filemanager",
        "split/vsplit/tab are not offered without nvim_internal"
      )
      H.eq(
        table.concat(context.candidate_targets(url_signals), ","),
        "browser",
        "notepad is not offered without the notepad module"
      )
      H.eq(context.picker_targets(url_signals), nil, "the automatic pick alone needs no picker")

      setup({ "browser" })
      H.eq(
        #context.candidate_targets(path_signals),
        0,
        "the default file manager is not offered either"
      )

      -- the automatic pick is switched off: the one handler left is still offered
      setup({ "notepad" })
      H.eq(
        table.concat(context.picker_targets(url_signals) or {}, ","),
        "notepad",
        "notepad stays reachable when the default browser is off"
      )

      -- asking for one by name says that it is switched off --------------------
      setup({ "browser" })
      local registry = require("open.registry")
      local function dispatch_error(target)
        local done, err = registry.dispatch(target, { text = "x", is_url = false, is_path = false })
        H.eq(done, false, target .. " is not run")
        return err
      end
      for target, module_key in pairs({ filemanager = "filemanager", vsplit = "nvim_internal" }) do
        local err = dispatch_error(target)
        H.contains(err, "switched off", target .. " is named as switched off")
        H.contains(err, "'" .. module_key .. "'", "with the module to list")
        H.falsy(err:find("Unknown target", 1, true), target .. " is not called unknown")
      end
      H.contains(
        dispatch_error("nonsense"),
        "Unknown target: 'nonsense'",
        "a wrong name stays unknown"
      )
      H.eq(registry.get("vsplit"), nil, "asking did not register it")

      -- both no-target entry points ------------------------------------------
      setup({ "notepad" })
      H.scratch({ "https://example.com" })
      offered = nil
      require("open").open()
      H.eq(table.concat(offered or {}, ","), "notepad", "open.open() offers what is registered")
      offered = nil
      vim.cmd("Open")
      H.eq(table.concat(offered or {}, ","), "notepad", ":Open offers what is registered")

      -- context menu -----------------------------------------------------------
      local menu = require("open.integrations.menu")
      local function names()
        local seen = {}
        for _, item in ipairs(menu.items()) do
          if item.name then seen[item.name] = true end
        end
        return seen
      end

      H.scratch({ dir .. "/entry.txt" })

      setup({ "filemanager", "terminal" })
      local with = names()
      H.ok(with["Open"], "the entry for the default handler is there")
      H.ok(with["Reveal in File Manager"], "the file manager entry is there")
      H.ok(with["Open in Terminal"], "the terminal entry is there")

      setup({ "browser" })
      local without = names()
      H.falsy(without["Open"], "no 'Open' when the handler it would use is off")
      H.falsy(without["Reveal in File Manager"], "no file manager entry without filemanager")
      H.falsy(without["Open in Terminal"], "no terminal entry without terminal")
      H.ok(without["List Links Here"], "the link list needs no handler")

      H.scratch({ "https://example.com" })
      H.ok(names()["Open in Browser"], "the browser entry is there")
      setup({ "filemanager" })
      H.falsy(names()["Open in Browser"], "no browser entry without the browser module")

      -- an entry hands its key to open.open(), which takes it in any case
      package.loaded["open.registry"] = nil
      require("open").setup({ default_browser = "Firefox" })
      H.ok(names()["Open"], "the default entry is there for a key in another case")
      H.ok(names()["Open in Browser"], "the browser entry is there for a key in another case")
    end)
  end)

  package.loaded["open.picker"] = orig_picker
  package.loaded["open.registry"] = orig_registry
  require("open").setup({})
  if not ok then error(err, 0) end
end
