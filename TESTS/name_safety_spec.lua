-- Test code: when something here comes back nil this file must crash and
-- name it, not silently pass.
---@diagnostic disable: need-check-nil, duplicate-set-field
-- TESTS/name_safety_spec.lua — whatever characters its name has, the folder the terminal starts in and the text file
-- read in place of an Office document are the ones on disk. No terminal is started: `:terminal` is replaced.

return function(H)
  require("open").setup({})
  local context = require("open.context")
  local registry = require("open.registry")

  -- The second list cannot exist on Windows.
  local names = {
    "plain",
    "a b",
    "ä~1",
    "a'b",
    "a`b`c",
    "$(a)",
    "a%b",
    "%",
    "#",
    "[ab]",
    "{a,b}",
    "a,b",
    "-a",
    "+a",
  }
  if vim.fn.has("win32") == 0 then
    vim.list_extend(names, { 'a"b', "a*b", "a?b", "a|b", "a\\b", "<cfile>", "a\nb" })
  end

  H.tmpdir(function(dir)
    dir = vim.fs.normalize(vim.uv.fs_realpath(dir), { expand_env = false })
    local cwd, real = vim.uv.cwd(), vim.cmd

    -- terminal ----------------------------------------------------------------
    local started
    vim.cmd = setmetatable({}, {
      __index = real,
      __call = function(_, cmd)
        if cmd == "terminal" then
          started = vim.uv.cwd()
        elseif cmd ~= "startinsert" then
          real(cmd)
        end
      end,
    })
    local ok, err = pcall(function()
      for _, name in ipairs(names) do
        local folder = dir .. "/" .. name
        vim.fn.mkdir(folder, "p")
        started = nil
        registry.dispatch("terminal", context.resolve(nil, "terminal", { tree_path = folder }))
        H.eq(
          started and vim.fs.normalize(started, { expand_env = false }),
          folder,
          "terminal: starts in the folder called " .. vim.inspect(name)
        )
        real("close")
      end
    end)
    vim.cmd = real
    vim.uv.chdir(cwd)
    if not ok then error(err, 0) end

    -- office_open: a .msg that is text ------------------------------------------
    vim.env.OPEN_NVIM_NAME = "plain"
    for _, name in ipairs(vim.list_extend({ "$OPEN_NVIM_NAME", "a$OPEN_NVIM_NAME" }, names)) do
      local file = dir .. "/" .. name .. ".msg"
      H.write(file, "text of " .. vim.inspect(name))
      vim.api.nvim_cmd({ cmd = "edit", args = { file }, magic = { file = false, bar = false } }, {})
      H.eq(
        (table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "|"):gsub("\r", "")),
        "text of " .. vim.inspect(name),
        "office_open: reads the file called " .. vim.inspect(name)
      )
      vim.cmd("bwipeout!")
    end
    vim.env.OPEN_NVIM_NAME = nil
  end)
end
