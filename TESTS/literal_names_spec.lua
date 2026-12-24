-- Test code: when something here comes back nil this file must crash and
-- name it, not silently pass.
---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/literal_names_spec.lua — a folder that is really called `$NAME` while a variable of that name is set: the
-- action hits that folder, not the one the value names. A path the user types still resolves `~` and `$VAR`, once.
-- No terminal and no program is started: `:terminal` and the launcher are replaced.

return function(H)
  local VAR = "OPEN_NVIM_LITERAL"
  require("open").setup({})
  local context = require("open.context")
  local registry = require("open.registry")
  local scan = require("open.viewer.scan")

  ---@param fn fun(literal: string, other: string)
  local function with_folders(fn)
    H.tmpdir(function(dir)
      dir = vim.uv.fs_realpath(dir):gsub("\\", "/")
      local literal, other = dir .. "/$" .. VAR, dir .. "/val"
      vim.fn.mkdir(literal, "p")
      vim.fn.mkdir(other, "p")
      local cwd = vim.uv.cwd()
      vim.env[VAR], vim.env[VAR .. "_BASE"] = "val", literal
      local ok, err = pcall(fn, literal, other)
      vim.env[VAR], vim.env[VAR .. "_BASE"] = nil, nil
      vim.cmd("silent! %bwipeout!")
      vim.uv.chdir(cwd)
      if not ok then error(err, 0) end
    end)
  end

  ---@return string
  local function cwd_now()
    return (vim.uv.cwd():gsub("\\", "/"))
  end

  ---Run `fn` with `:terminal` replaced.
  ---@param fn fun()
  ---@return string|nil started the directory the shell would have started in
  local function without_terminal(fn)
    local real, started = vim.cmd, nil
    vim.cmd = setmetatable({}, {
      __index = real,
      __call = function(_, cmd)
        if cmd == "terminal" then
          started = cwd_now()
        elseif cmd ~= "startinsert" then
          real(cmd)
        end
      end,
    })
    local ok, err = pcall(fn)
    vim.cmd = real
    if not ok then error(err, 0) end
    return started
  end

  -- terminal ------------------------------------------------------------------
  with_folders(function(literal, other)
    local before, windows = cwd_now(), #vim.api.nvim_list_wins()
    local started = without_terminal(function()
      H.ok(
        registry.dispatch("terminal", context.resolve(nil, "terminal", { tree_path = literal })),
        "the handler runs"
      )
    end)
    H.eq(started, literal, "terminal: the shell starts in the folder called $NAME")
    H.eq(#vim.api.nvim_list_wins(), windows + 1, "terminal: in a split of its own")
    H.eq(vim.fn.haslocaldir(), 1, "terminal: the directory belongs to the window")
    vim.cmd("wincmd p")
    H.eq(cwd_now(), before, "terminal: the other windows keep their directory")
    vim.cmd("wincmd p")
    H.eq(cwd_now(), literal, "terminal: the window has it when it is entered again")
    vim.cmd("close")

    started = without_terminal(function()
      registry.dispatch("terminal", context.resolve("path=" .. literal, "terminal", {}))
    end)
    H.eq(started, literal, "terminal: a folder of exactly the typed name comes first")
    vim.cmd("close")

    vim.env.OPEN_NVIM_TYPED = other
    started = without_terminal(function()
      registry.dispatch("terminal", context.resolve("path=$OPEN_NVIM_TYPED", "terminal", {}))
    end)
    vim.env.OPEN_NVIM_TYPED = nil
    H.eq(started, other, "terminal: $VAR in a typed path is resolved")
    vim.cmd("close")
    started = without_terminal(function()
      registry.dispatch("terminal", context.resolve("path=$" .. VAR .. "_BASE", "terminal", {}))
    end)
    H.eq(started, literal, "terminal: and only once")
    vim.cmd("close")
  end)

  -- scope `git` ---------------------------------------------------------------
  with_folders(function(literal, other)
    vim.fn.mkdir(literal .. "/.git", "p")
    vim.fn.mkdir(literal .. "/sub", "p")
    vim.fn.mkdir(other .. "/.git", "p")
    -- not nvim_set_current_dir: that resolves the name itself
    vim.uv.chdir(literal .. "/sub")
    H.eq(
      context.resolve("git", "terminal", {}).path,
      literal,
      "git: the repository of the current directory"
    )
  end)

  -- a file that is not on disk ------------------------------------------------
  with_folders(function(literal, other)
    H.write(other .. "/new.md", "foreign")
    local missing = literal .. "/new.md"
    for _, c in ipairs({
      { "%", { buffer_path = missing } },
      { nil, { buffer_path = missing } },
      { nil, { tree_path = missing } },
      { "path=$" .. VAR .. "_BASE/new.md", {} },
    }) do
      local ctx = context.resolve(c[1], "split", c[2])
      H.eq(ctx.path, nil, "nothing is found for a file that is not saved")
      H.eq(registry.dispatch("split", ctx), false, "and no other file is opened for it")
    end
    H.eq(
      context.resolve("path=" .. missing, "split", {}).path,
      other .. "/new.md",
      "a typed path resolves $VAR"
    )
    H.eq(
      context.resolve("cfile", "split", { cfile = missing }).path,
      other .. "/new.md",
      "a path in the text of a buffer resolves $VAR"
    )
  end)

  -- viewer --------------------------------------------------------------------
  with_folders(function(literal, other)
    H.write(literal .. "/page.md", "mine")
    H.write(other .. "/page.md", "foreign")
    H.eq(
      scan.resolve("page.md", literal),
      literal .. "/page.md",
      "viewer: a link beside the file it was found in"
    )
    H.eq(
      scan.resolve(literal .. "/page.md", nil),
      other .. "/page.md",
      "viewer: $VAR in an absolute link is resolved"
    )
    vim.env[VAR .. "_ROOT"] = "$" .. VAR
    H.eq(
      scan.resolve(vim.fs.dirname(literal) .. "/$" .. VAR .. "_ROOT/page.md", nil),
      literal .. "/page.md",
      "viewer: and only once"
    )
    vim.env[VAR .. "_ROOT"] = nil
    vim.uv.chdir(vim.fs.dirname(literal))
    H.eq(
      require("open.viewer").display_target({ target = literal .. "/page.md" }),
      "$" .. VAR .. "/page.md",
      "viewer: the list shows the name as it is"
    )
    local found = scan.from_line("see ./page.md there", 1, { paths = true, base_dir = literal })
    H.eq(found[1].target, literal .. "/page.md", "viewer: a path in the text beside its file")
  end)
end
