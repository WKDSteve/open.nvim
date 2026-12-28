-- Test code: when something here comes back nil this file must crash and
-- name it, not silently pass.
---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/path_names_spec.lua — file names that mean something else to a URL, to a variable expander or to a
-- case-sensitive file system: the path that reaches the program is the file on disk. No program is started, the
-- launchers are replaced.

return function(H)
  require("open").setup({})
  local context = require("open.context")
  local registry = require("open.registry")
  local util = require("open.util")

  ---@param p string
  ---@return string
  local function slash(p)
    return (p:gsub("\\", "/"))
  end

  local function with_launchers(fn)
    local detached, default_mod = util.run_detached, "lib.nvim.cross.open_default"
    local orig_default = package.loaded[default_mod]
    local seen = {}
    util.run_detached = function(cmd)
      seen[#seen + 1] = cmd[#cmd]
      return true
    end
    package.loaded[default_mod] = function(target)
      seen[#seen + 1] = target
      return true
    end
    -- Neovim 0.13 has `vim.uri` and reports a call of `vim.uri_from_fname` as deprecated. It loads the module on the
    -- first access, so `rawget` would miss it.
    local from_fname, uri = vim.uri_from_fname, vim.uri
    local old_calls = 0
    vim.uri = uri or { from_fname = from_fname, to_fname = vim.uri_to_fname }
    vim.uri_from_fname = function(...)
      old_calls = old_calls + 1
      return from_fname(...)
    end
    local ok, err = pcall(fn, seen)
    vim.uri, vim.uri_from_fname = uri, from_fname
    util.run_detached, package.loaded[default_mod] = detached, orig_default
    if not ok then error(err, 0) end
    H.eq(old_calls, 0, "the deprecated function is not called")
  end

  H.tmpdir(function(dir)
    dir = slash(vim.uv.fs_realpath(dir))
    vim.fn.mkdir(dir .. "/sub", "p")
    for _, name in ipairs({ "a#b.html", "100%41.html", "$HOME.md", "sub/page.html" }) do
      H.write(dir .. "/" .. name, "x")
    end

    with_launchers(function(seen)
      -- a file name is not URL syntax: `#b` would be a fragment, `%41` an `A`
      for _, name in ipairs({ "a#b.html", "100%41.html", "$HOME.md" }) do
        local ctx = context.resolve("%", "browser", { buffer_path = dir .. "/" .. name })
        H.ok(ctx.is_path, name .. " is found on disk under its literal name")
        registry.dispatch("browser", ctx)
        H.contains(seen[#seen], "file://", name .. " is opened as a file")
        H.eq(
          slash(require("lib.nvim.uri").to_fname(seen[#seen])):lower(),
          (dir .. "/" .. name):lower(),
          "the file:// URL of " .. name .. " names that file"
        )
      end

      -- a file that is not on disk is no search text: its path does not leave the machine
      local missing = dir .. "/new.html"
      for _, c in ipairs({
        { "%", { buffer_path = missing } },
        { nil, { buffer_path = missing } },
        { "path=" .. missing, {} },
        { nil, { tree_path = missing } },
      }) do
        local before = #seen
        for _, target in ipairs({ "browser", "firefox" }) do
          H.eq(
            registry.dispatch(target, context.resolve(c[1], target, c[2])),
            false,
            target .. ": nothing to open for " .. tostring(c[1])
          )
        end
        H.eq(#seen, before, "nothing was started for " .. tostring(c[1]))
      end
      registry.dispatch("browser", context.resolve(nil, "browser", { cword = "two words" }))
      H.contains(seen[#seen], "search?q=two", "other text is still searched for")

      -- `$HOME.md` stays that name for the handlers inside Neovim
      registry.dispatch(
        "split",
        context.resolve("%", "split", { buffer_path = dir .. "/$HOME.md" })
      )
      H.contains(
        vim.api.nvim_buf_get_name(0),
        "$HOME.md",
        "split opens $HOME.md, not its expansion"
      )
      vim.cmd("bwipeout!")

      -- a target relative to the buffer's file, with the current directory elsewhere
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a#b.html"))
      local signals = { cfile = "sub/page.html", cword = "sub/page.html" }
      for _, target in ipairs({ "default", "browser" }) do
        registry.dispatch(target, context.resolve(nil, target, signals))
        H.contains(
          slash(seen[#seen]):lower(),
          (dir .. "/sub/page.html"):lower(),
          target .. " gets the absolute path of a target relative to the buffer"
        )
      end
      registry.dispatch("split", context.resolve("cfile", "split", signals))
      H.contains(
        slash(vim.api.nvim_buf_get_name(0)),
        "/sub/page.html",
        "`:Open split cfile` finds a target relative to the buffer"
      )
      vim.cmd("silent! %bwipeout!")
    end)

    -- office_open: `REPORT.DOCX` is the same format on a case-sensitive file system
    with_launchers(function(seen)
      H.write(dir .. "/REPORT.DOCX", "bytes")
      vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/REPORT.DOCX"))
      H.eq(#seen, 1, "office_open redirects an upper-case extension")
      vim.wait(50)
      vim.cmd("silent! %bwipeout!")
    end)
  end)

  -- keywords: the config directory is $XDG_CONFIG_HOME when it is set, and a killed git gives no answer
  do
    local kw_mod = "open.keywords"
    local orig_mod, orig_xdg, orig_system =
      package.loaded[kw_mod], vim.env.XDG_CONFIG_HOME, vim.system
    package.loaded[kw_mod] = nil -- a fresh capture cache
    vim.env.XDG_CONFIG_HOME = "/xdg-home"
    vim.system = function()
      return {
        wait = function()
          return { code = 0, signal = 9, stdout = "/half/an/ans" }
        end,
      }
    end
    local ok, err = pcall(function()
      local kw = require(kw_mod).builtin()
      H.eq(kw.kitty_conf, "/xdg-home/kitty/kitty.conf", "kitty_conf follows $XDG_CONFIG_HOME")
      H.eq(
        slash(vim.fs.dirname(kw.nvim_init())),
        slash(vim.fn.stdpath("config")),
        "nvim_init is in the config directory of this Neovim"
      )
      H.falsy(
        kw.gitignore_global():find("/half", 1, true),
        "the output of a killed git is not taken as a path"
      )
      vim.env.XDG_CONFIG_HOME = "C:/xdg"
      H.eq(
        require(kw_mod).builtin().kitty_conf,
        "C:/xdg/kitty/kitty.conf",
        "a $XDG_CONFIG_HOME with a drive is absolute"
      )
      vim.env.XDG_CONFIG_HOME = "relative"
      H.contains(
        slash(require(kw_mod).builtin().kitty_conf),
        "/.config/kitty/kitty.conf",
        "a relative $XDG_CONFIG_HOME is ignored"
      )
    end)
    package.loaded[kw_mod], vim.env.XDG_CONFIG_HOME, vim.system = orig_mod, orig_xdg, orig_system
    if not ok then error(err, 0) end
  end
end
