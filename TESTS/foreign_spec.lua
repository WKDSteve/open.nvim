---@diagnostic disable: duplicate-set-field
-- TESTS/foreign_spec.lua — a path of a text that is on another computer is not looked at before the user chose it: on
-- Windows the look connects there. Every look is recorded and answered here, none reaches a disk or another computer.
-- Which spelling names another computer is tested in lib.nvim (`TESTS/fs_foreign_host_spec.lua`).

return function(H)
  require("open").setup({ menu = { enable = true }, default_filemanager = "filemanager" })
  local context, scan = require("open.context"), require("open.viewer.scan")
  local FAR = "open-far"
  local undo = {}

  ---@param tbl table
  ---@param key any
  ---@param value any
  local function swap(tbl, key, value)
    local had = rawget(tbl, key)
    undo[#undo + 1] = function()
      tbl[key] = had
    end
    tbl[key] = value
  end
  local function restore()
    for i = #undo, 1, -1 do
      undo[i]()
    end
    undo = {}
  end

  -- Looks at a path on the computer FAR. There, `exists` answers; every other path is really looked at.
  local host_of = require("lib.nvim.fs.foreign_host")
  local looks, exists = {}, false
  local function record(tbl, name, yes, no, only)
    local real = tbl[name]
    swap(tbl, name, function(path, ...)
      if type(path) == "string" and host_of(path) and (not only or only(path, ...)) then
        looks[#looks + 1] = name .. " " .. path
        if name ~= "fnamemodify" then return exists and yes or no end
      end
      return real(path, ...)
    end)
  end
  -- the system is Windows or not, as far as the plugin asks
  local function on_windows(yes)
    local has = vim.fn.has
    swap(vim.fn, "has", function(feature)
      if feature == "win32" then return yes and 1 or 0 end
      return has(feature)
    end)
  end
  local real_windows = vim.fn.has("win32") == 1
  local function watch()
    on_windows(true)
    record(vim.uv, "fs_stat", { type = "file" }, nil)
    record(vim.uv, "fs_lstat", { type = "file" }, nil)
    record(vim.fn, "filereadable", 1, 0)
    record(vim.fn, "isdirectory", 0, 0)
    record(vim.fn, "fnamemodify", nil, nil, function(_, mods)
      return mods:find(":p", 1, true) ~= nil
    end)
  end
  ---@param fn fun()
  ---@return string  the recorded looks
  local function looked(fn)
    looks = {}
    fn()
    return table.concat(looks, "\n")
  end

  ---@param text string
  ---@param name string|nil
  local function cursor_on(text, name)
    vim.cmd.enew({ bang = true })
    vim.bo.bufhidden = "wipe"
    if name then vim.api.nvim_buf_set_name(0, name) end
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { text })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
  end

  local ok, err = pcall(function()
    vim.env.OPEN_FAR_SHARE = "//" .. FAR .. "/share"
    local paths = {
      "//" .. FAR .. "/share/x.md",
      "\\\\" .. FAR .. "\\share\\x.md",
      "//?/UNC/" .. FAR .. "/share/x.md",
      "$OPEN_FAR_SHARE/x.md",
    }
    watch()

    local menu = require("open.integrations.menu")
    swap(package.loaded, "ui.contextmenu", {
      entry = function(shown, label, run)
        return shown and { name = label, run = run } or nil
      end,
      group = function(out, ...)
        for i = 1, select("#", ...) do
          out[#out + 1] = (select(i, ...))
        end
      end,
    })
    local opened = {}
    swap(require("open.registry"), "dispatch", function(target, ctx)
      opened[#opened + 1] = { target = target, path = ctx.path, text = ctx.text }
      return true
    end)
    local function entry(name)
      for _, item in pairs(menu.items()) do
        if item.name == name then return item end
      end
    end

    for _, path in ipairs(paths) do
      -- what `<cfile>` takes for a name differs: no `?`, and `\` on Windows only
      local typed = not path:find("?", 1, true) and (real_windows or not path:find("\\", 1, true))
      for _, name in ipairs(typed and { false, "/open-here/page.md" } or {}) do
        cursor_on(path, name or nil)
        exists = false
        H.eq(looked(menu.items), "", "menu: " .. path)
        for _, label in ipairs({ "Reveal in File Manager", "Open in Terminal" }) do
          local item = entry(label)
          H.ok(item, "offered without a look: " .. label .. ", " .. path)
          exists, opened = true, {}
          H.ok(looked(item.run) ~= "", "the choice looks: " .. path)
          H.eq(#opened, 1)
          H.contains(opened[1].path, FAR, "and opens it")
          exists = false
        end
      end
    end

    -- the text alone, as a visual selection or the word under the cursor
    for i = 1, 2 * #paths do
      local signals = i % 2 == 0 and { visual = paths[i / 2] } or { cword = paths[(i + 1) / 2] }
      signals.unasked = true
      H.eq(
        looked(function()
          H.eq(context.resolve(nil, "browser", signals).is_path, false)
        end),
        "",
        "the text alone"
      )
    end

    -- a name behind the folder of a buffer in the root folder starts with two separators
    if not real_windows then
      cursor_on("/" .. FAR .. "/share/x.md", "/open-page.md")
      -- (Neovim itself may write the buffer with two)
      local seen = looked(menu.items):find("//" .. FAR, 1, true)
      H.falsy(seen, "the folder in front makes another computer of it")
    end

    -- :Open and the keys mean this very path
    cursor_on(paths[1])
    exists, opened = true, {}
    H.ok(looked(function()
      require("open").open("split")
    end) ~= "", ":Open looks")
    H.contains(opened[1].path, FAR, ":Open opens as before")

    -- a project on that computer
    local foreign = require("open.foreign")
    local getcwd = vim.fn.getcwd
    swap(vim.fn, "getcwd", function()
      return "//" .. FAR:upper() .. "/share"
    end)
    cursor_on(paths[1])
    H.ok(looked(menu.items) ~= "", "the computer of the working directory is looked at")
    vim.fn.getcwd = getcwd
    H.eq(foreign.own("//./pipe/x")[""], nil, "an unclear one is nobody's own")
    H.eq(foreign.own("//" .. FAR .. "/x")[FAR], true)

    -- a tree on that computer is open already
    H.eq(context.resolve(nil, "split", { tree_path = paths[1], unasked = true }).is_path, true)

    -- elsewhere `//x/y` is an ordinary path, looked at as before
    on_windows(false)
    cursor_on(paths[1], "/open-here/page.md")
    H.ok(looked(menu.items) ~= "", "not on Windows: the menu looks")
    H.eq(context.gather({ unasked = true }).unchecked, nil)
    looks = {}
    local listed =
      scan.from_line("[a](//" .. FAR .. "/my%20notes.md) see //" .. FAR .. "/x.md", 1, {
        base_dir = "/open-here",
        paths = true,
      })
    H.eq(#listed, 2, "not on Windows: a bare path is listed")
    H.eq(listed[1].unchecked, nil)
    on_windows(true)

    -- the list of links -------------------------------------------------------
    cursor_on("")
    ---@param line string
    ---@param dir string|nil
    local function links(line, dir)
      return scan.from_line(line, 1, { base_dir = dir or "/open-here", paths = true })
    end
    -- a link does not expand a variable, so the last of `paths` is no such path
    for _, target in
      ipairs(vim.list_extend({
        "//" .. FAR .. "/share/my%20notes.md",
        "%5C%5C" .. FAR .. "%5Cshare%5Cx.md",
      }, vim.list_slice(paths, 1, 3)))
    do
      local found
      H.eq(
        looked(function()
          found = links("[a](" .. target .. ")")
        end),
        "",
        "list of links: " .. target
      )
      H.eq(#found, 1, "listed: " .. target)
      H.eq(found[1].unchecked, true, target)
      opened = {}
      H.ok(looked(function()
        require("open.viewer").open(found[1])
      end) ~= "", "the choice looks: " .. target)
      -- elsewhere two separators in front are one, and the path is a missing one on this computer
      if real_windows then H.contains(opened[1].path, FAR, "and opens it") end
    end
    H.eq(
      looked(function()
        H.eq(#links("see //" .. FAR .. "/share/x.md"), 0)
      end),
      "",
      "a bare path"
    )
    local far_dir = "//" .. FAR .. "/share"
    H.eq(#links("see //" .. FAR .. "/share/x.md", far_dir), 1, "a file on that computer")
    H.eq(links("[a](x%20y.md)", far_dir)[1].unchecked, nil)
    local source = { file = far_dir .. "/a.md", first = 1, lines = { "[a](b.md)" } }
    H.eq(scan.from_source(source)[1].unchecked, nil, "a source on that computer")
  end)
  restore()
  vim.env.OPEN_FAR_SHARE = nil
  vim.cmd.enew({ bang = true })
  if not ok then error(err, 0) end

  -- the preview of the telescope picker, with stand-ins for telescope ----------
  local previewer, select_default, chosen
  for name, module in pairs({
    ["telescope.pickers"] = {
      new = function(_, opts)
        previewer = opts.previewer
        opts.attach_mappings(0)
        return { find = function() end }
      end,
    },
    ["telescope.finders"] = {
      new_table = function(opts)
        return opts
      end,
    },
    ["telescope.config"] = { values = { generic_sorter = function() end } },
    ["telescope.previewers"] = {
      new_buffer_previewer = function(opts)
        return opts
      end,
    },
    ["telescope.actions"] = {
      close = function() end,
      select_default = {
        replace = function(_, fn)
          select_default = fn
        end,
      },
    },
    ["telescope.actions.state"] = {
      get_current_picker = function()
        return {
          get_selection = function()
            return { value = { key = "split", desc = "" } }
          end,
        }
      end,
    },
  }) do
    swap(package.loaded, name, module)
  end
  swap(require("open.registry"), "dispatch", function(_, ctx)
    chosen = ctx
  end)
  watch()
  ok, err = pcall(function()
    exists = false
    cursor_on("//" .. FAR .. "/share/x.md", "/open-here/page.md")
    local out = vim.api.nvim_create_buf(false, true)
    local seen = looked(function()
      require("open.integrations.telescope").picker()
      for _, key in ipairs({ "browser", "split" }) do
        local item = { value = { key = key, desc = "" } }
        previewer.define_preview({ state = { bufnr = out } }, item)
      end
    end)
    H.eq(seen, "", "telescope")
    local text = table.concat(vim.api.nvim_buf_get_lines(out, 0, -1, false), "\n")
    H.contains(text, "not looked at yet", "the preview says so")
    exists = true
    H.ok(looked(select_default) ~= "", "the choice looks")
    H.contains(chosen.path, FAR)
  end)
  restore()
  vim.cmd.enew({ bang = true })
  if not ok then error(err, 0) end

  -- a lib.nvim without the rule -----------------------------------------------
  local module = "lib.nvim.fs.foreign_host"
  local said, warned = {}, {}
  swap(package.loaded, module, nil)
  swap(package.preload, module, function()
    error("module not found", 0)
  end)
  swap(package.loaded, "open.foreign", nil)
  swap(vim, "notify", function(message)
    said[#said + 1] = message
  end)
  ok, err = pcall(function()
    local old = require("open.foreign")
    for _, path in ipairs({ "//server/x", "/\\server/x", "/??/UNC/server/x", "file:///%2Fserver" }) do
      H.eq(old.host(path), "", path)
    end
    for _, path in ipairs({ "/", "/home/x", "C:\\x", "a//b", "" }) do
      H.eq(old.host(path), nil, path)
    end
    vim.wait(20, function()
      return false
    end)
    swap(vim.health, "warn", function(message)
      warned[#warned + 1] = message
    end)
    require("open.health").check()
  end)
  restore()
  if not ok then error(err, 0) end
  H.eq(#said, 1, "reported once")
  H.contains(said[1], "lib.nvim is too old")
  H.contains(table.concat(warned, "\n"), module, "and by :checkhealth")
end
