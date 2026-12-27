-- TESTS/context_spec.lua — open.context: M.resolve()'s full branch matrix
-- and M.default_target(). features_spec.lua already covers "git", "cwd", and
-- a keyword resolver returning nil; this spec covers the remaining explicit
-- scope tokens, the PATH_TARGETS split, the no-arg fallback chain (using
-- hand-built signals tables, so none of it needs a real cursor/selection),
-- and the tree-buffer resolvers that had no coverage at all.

return function(H)
  require("open").setup({})
  local context = require("open.context")

  -- resolve(): "%" uses the buffer_path signal --------------------------------
  do
    local ctx = context.resolve("%", "browser", { buffer_path = "/tmp/buf.md" })
    H.eq(ctx.text, "/tmp/buf.md", "'%' resolves to signals.buffer_path")
  end

  -- resolve(): "cfile" uses the cfile signal, not cfile_path -----------------
  do
    local ctx = context.resolve("cfile", "browser", { cfile = "raw-cfile-text" })
    H.eq(ctx.text, "raw-cfile-text", "'cfile' resolves to the raw <cfile> text")
  end

  -- resolve(): "path=" is a literal, expanded path ---------------------------
  H.tmpdir(function(dir)
    local file = dir .. "/target.md"
    H.write(file, "x")
    local ctx = context.resolve("path=" .. file, "browser", {})
    H.contains(ctx.text:gsub("\\", "/"), "target.md", "path= resolves to the literal path")
    H.ok(ctx.is_path, "an existing path= target is flagged is_path")
  end)

  -- resolve(): no arg, target is path-oriented → cfile_path wins over buffer -
  do
    local ctx = context.resolve(nil, "split", {
      cfile_path = "/resolved/cfile.md",
      buffer_path = "/resolved/buffer.md",
    })
    H.eq(ctx.text, "/resolved/cfile.md", "a path-oriented target prefers cfile_path")
  end

  -- resolve(): no arg, path-oriented target, no cfile_path → buffer_path -----
  do
    local ctx = context.resolve(nil, "vsplit", { buffer_path = "/resolved/buffer.md" })
    H.eq(ctx.text, "/resolved/buffer.md", "falls back to buffer_path when cfile_path is absent")
  end

  -- resolve(): no arg, non-path target → visual > cword > buffer_path --------
  do
    local ctx = context.resolve(nil, "browser", {
      visual = "V",
      cword = "C",
      buffer_path = "B",
    })
    H.eq(ctx.text, "V", "visual selection wins over cword and buffer_path")

    local ctx2 = context.resolve(nil, "browser", { cword = "C", buffer_path = "B" })
    H.eq(ctx2.text, "C", "cword wins over buffer_path when there is no visual selection")

    local ctx3 = context.resolve(nil, "browser", { buffer_path = "B" })
    H.eq(ctx3.text, "B", "buffer_path is the last resort")
  end

  -- resolve(): a tree_path signal wins regardless of target, when arg is nil -
  do
    local ctx = context.resolve(nil, "browser", { tree_path = "/tree/node", cword = "ignored" })
    H.eq(ctx.text, "/tree/node", "tree_path overrides even a non-path-oriented target")
  end

  -- resolve(): nothing resolvable → nil, not an error -------------------------
  do
    local ctx = context.resolve(nil, "browser", {})
    H.falsy(ctx, "an empty signals table with no arg resolves to nil")
  end

  -- resolve(): is_url / is_path classification --------------------------------
  do
    local url_ctx = context.resolve(nil, "browser", { cword = "https://example.com" })
    H.ok(url_ctx.is_url, "an http(s) target is flagged is_url")
    H.falsy(url_ctx.is_path, "a URL is not also flagged is_path")

    local www_ctx = context.resolve(nil, "browser", { cword = "www.example.com" })
    H.ok(www_ctx.is_url, "a bare www. target is flagged is_url")
  end

  -- resolve(): a relative candidate falls back to the current buffer's dir --
  H.tmpdir(function(dir)
    H.write(dir .. "/sibling.md", "x")
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/main.md"))
    local ctx = context.resolve("sibling.md", "browser", {})
    H.ok(ctx.is_path, "a relative target existing next to the current buffer resolves as a path")
    vim.cmd("bwipeout!")
  end)

  -- resolve(): a name from the text of a buffer is read from the buffer's folder before the cwd
  H.tmpdir(function(dir)
    H.write(dir .. "/notes.md", "of the cwd")
    H.write(dir .. "/sub/notes.md", "of the buffer's folder")
    H.write(dir .. "/only-cwd.md", "x")
    dir = vim.fs.normalize(vim.uv.fs_realpath(dir))
    local cwd = vim.uv.cwd()
    vim.uv.chdir(dir)
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/sub/main.md"))

    local function found(arg, target, signals)
      local ctx = context.resolve(arg, target, signals)
      return ctx.path and vim.fs.normalize(ctx.path)
    end
    local beside, here = dir .. "/sub/notes.md", dir .. "/notes.md"

    local ok, err = pcall(function()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "notes.md" })
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      local signals = context.gather()
      H.eq(vim.fs.normalize(signals.cfile_path), beside, "<cfile>: the one beside the buffer")
      H.eq(found(nil, "split", signals), beside, "what a path handler opens")
      H.eq(found("cfile", "split", signals), beside, "the scope cfile")
      H.eq(found(nil, "default", { cword = "notes.md" }), beside, "<cWORD>")
      H.eq(found(nil, "default", { visual = "notes.md" }), beside, "a selection")
      H.eq(found("notes.md", "split", {}), here, "a typed name is read from the cwd")
      H.eq(
        found(nil, "default", { cword = "only-cwd.md" }),
        dir .. "/only-cwd.md",
        "a name that is not beside the buffer is looked for in the cwd"
      )
    end)
    vim.cmd("bwipeout!")
    vim.uv.chdir(cwd)
    if not ok then error(err, 0) end
  end)

  -- default_target(): tree_path always means the filemanager -----------------
  do
    H.eq(
      context.default_target({ tree_path = "/x" }),
      "filemanager",
      "a tree node defaults to the filemanager handler"
    )
  end

  -- default_target(): a URL-shaped probe defaults to the browser -------------
  do
    H.eq(
      context.default_target({ cword = "https://x.dev" }),
      "browser",
      "an http probe defaults to browser"
    )
    H.eq(
      context.default_target({ cfile = "www.x.dev" }),
      "browser",
      "a www probe defaults to browser"
    )
  end

  -- default_target(): anything else falls back to the filemanager ------------
  do
    H.eq(
      context.default_target({ buffer_path = "/some/file.lua" }),
      "filemanager",
      "a plain file path defaults to the filemanager"
    )
    H.eq(
      context.default_target({}),
      "filemanager",
      "no signals at all still defaults to the filemanager"
    )
  end

  -- default_target() / candidate_targets() honor configured defaults ---------
  do
    require("open").setup({ default_filemanager = "vsplit", default_browser = "firefox" })
    H.eq(
      context.default_target({ cword = "https://x.dev" }),
      "firefox",
      "default_target reads the configured default_browser"
    )
    H.eq(
      context.default_target({}),
      "vsplit",
      "default_target reads the configured default_filemanager"
    )

    local candidates = context.candidate_targets({ tree_path = "/x" })
    H.eq(
      candidates[1],
      "vsplit",
      "candidate_targets' tree_path branch also reads the configured default"
    )
    require("open").setup({})
  end

  -- gather(): a netrw buffer's node under the cursor becomes tree_path -------
  H.tmpdir(function(dir)
    H.write(dir .. "/entry.txt", "x")
    local buf = H.scratch({ "entry.txt" }, "netrw")
    vim.b[buf].netrw_curdir = dir
    local signals = context.gather()
    H.contains(
      signals.tree_path:gsub("\\", "/"),
      "entry.txt",
      "a netrw buffer resolves tree_path from netrw_curdir + the current line"
    )
  end)

  -- netrw: banner and header lines are no entry; thin and long lists give the bare name -----
  do
    local entry = context._netrw_entry
    H.eq(entry("entry.txt"), "entry.txt", "thin list: the line is the name")
    H.eq(
      entry("  my file.txt  "),
      "my file.txt",
      "thin list: spaces in a name are kept, the edges trimmed"
    )
    H.eq(entry("sub/"), "sub/", "thin list: a directory keeps its slash")
    H.eq(
      entry("my file.txt  1234 Wed Jan 01 12:00:00 2026"),
      "my file.txt",
      "long list: size and timestamp are cut off"
    )
    H.eq(entry("sub/  0 Wed Jan 01 12:00:00 2026"), "sub/", "long list: also for a directory")
    H.eq(
      entry('" ============================================================================'),
      nil,
      "banner rule"
    )
    H.eq(
      entry('" Netrw Directory Listing                                        (netrw v175)'),
      nil,
      "banner title"
    )
    H.eq(entry('"   Sorted by      name'), nil, "banner sort line")
    H.eq(entry(""), nil, "an empty line")

    -- A long list in a locale whose date is not the C shape: the existing file decides the cut.
    local files = { ["my file 2.txt"] = true, ["my file"] = true, ["sub/"] = true }
    local function exists(name)
      return files[name] == true
    end
    H.eq(
      entry("report.txt  1234 15.10.2026 01:52:17", function(n)
        return n == "report.txt"
      end),
      "report.txt",
      "long list, German date: cut at the size column"
    )
    H.eq(
      entry("my file 2.txt      1234 Wed 01 Jan 2026 12:00:00 PM UTC", exists),
      "my file 2.txt",
      "long list, glibc date: the longest existing candidate wins, not the first number"
    )
    H.eq(
      entry("sub/     0 01.01.2026 12:00:00", exists),
      "sub/",
      "long list, German date: directory"
    )
    H.eq(
      entry("my file 2.txt", exists),
      "my file 2.txt",
      "a thin-list name that holds a number is kept whole"
    )
    H.eq(
      entry("ghost.txt  12 15.10.2026 01:52:17", exists),
      "ghost.txt  12 15.10.2026 01:52:17",
      "no candidate exists: the line stands (no guess)"
    )

    -- C locale together with `exists` (what gather() always passes): the existing file decides,
    -- longest candidate first, and a stale C line still falls back to the C pattern cut.
    local c_files = { ["notes 2 final.txt"] = true, ["notes"] = true }
    local function c_exists(name)
      return c_files[name] == true
    end
    H.eq(
      entry("notes 2 final.txt  1234 Wed Jan 01 12:00:00 2026", c_exists),
      "notes 2 final.txt",
      "long list, C date, exists: the longest existing candidate wins over a shorter one"
    )
    H.eq(
      entry("gone.txt  1234 Wed Jan 01 12:00:00 2026", c_exists),
      "gone.txt",
      "long list, C date, exists: a stale line (file deleted) still cuts by the C pattern"
    )

    -- Stale line (file deleted) whose shorter prefix up to a number token exists: resolves to
    -- that neighbour. Kept on purpose: open.nvim only opens or reveals, the case needs a deleted
    -- file plus an unrefreshed listing, and a stricter cut cannot tell a locale's date from the
    -- rest of a name. Pinned so a change to it is a deliberate one.
    H.eq(
      entry("notes 2 draft.txt  1234 15.10.2026 01:52:17", c_exists),
      "notes",
      "stale long line: a shorter existing prefix (the neighbour file) wins"
    )

    H.tmpdir(function(dir)
      H.write(dir .. "/my file 2.txt", "x")
      local buf = H.scratch({ "my file 2.txt      1234 15.10.2026 01:52:17" }, "netrw")
      vim.b[buf].netrw_curdir = dir
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      local signals = context.gather()
      H.eq(
        (signals.tree_path:gsub("\\", "/")),
        dir:gsub("\\", "/") .. "/my file 2.txt",
        "gather(): a long list line in a non-C locale resolves to the bare file"
      )
    end)

    H.tmpdir(function(dir)
      H.write(dir .. "/notes 2 final.txt", "x")
      H.write(dir .. "/notes", "x")
      local buf = H.scratch({ "notes 2 final.txt  1234 Wed Jan 01 12:00:00 2026" }, "netrw")
      vim.b[buf].netrw_curdir = dir
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      local signals = context.gather()
      H.eq(
        (signals.tree_path:gsub("\\", "/")),
        dir:gsub("\\", "/") .. "/notes 2 final.txt",
        "gather(): a C locale long line resolves to the file, not to an existing shorter prefix"
      )
    end)

    H.tmpdir(function(dir)
      local buf = H.scratch({ '" Netrw Directory Listing', "entry.txt" }, "netrw")
      vim.b[buf].netrw_curdir = dir
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      local signals = context.gather()
      H.eq(signals.tree_path, dir, "the cursor on the banner resolves to the directory itself")
    end)
  end

  -- gather(): an unrecognised/soft-dep tree filetype never errors -------------
  do
    H.scratch({ "x" }, "neo-tree")
    local ok, signals = pcall(context.gather)
    H.ok(ok, "gather() does not error when neo-tree.sources.manager is not installed")
    H.falsy(signals.tree_path, "tree_path stays nil when the tree plugin is absent")
  end

  -- gather(): neo-tree node resolved through neo-tree's own state only ---------
  do
    local saved_mgr = package.loaded["neo-tree.sources.manager"]
    local saved_cfg = package.loaded["config.neotree.utils.node"]
    local cfg_called = false
    package.loaded["config.neotree.utils.node"] = {
      get_current = function()
        cfg_called = true
        return {
          get_id = function()
            return "/from/private/config"
          end,
        }
      end,
    }
    package.loaded["neo-tree.sources.manager"] = {
      get_state_for_window = function()
        return {
          tree = {
            get_node = function()
              return {
                get_id = function()
                  return "/from/neo-tree/state"
                end,
              }
            end,
          },
        }
      end,
    }
    local buf = H.scratch({ "x" }, "neo-tree")
    local ok, signals = pcall(context.gather)
    H.ok(ok, "gather() does not error with a stubbed neo-tree state")
    H.eq(signals.tree_path, "/from/neo-tree/state", "the node comes from state.tree:get_node()")
    H.falsy(cfg_called, "the personal config.neotree.utils.node module is never consulted")
    package.loaded["neo-tree.sources.manager"] = saved_mgr
    package.loaded["config.neotree.utils.node"] = saved_cfg
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end

  -- gather(): any explorer registered at lib.nvim.explorer is a tree buffer ----
  do
    local explorer = require("lib.nvim.explorer")
    local asked = nil
    explorer.register({
      name = "spec-tree",
      filetypes = { "spec-tree" },
      current_path = function(buf)
        asked = buf
        return "/from/the/registry"
      end,
    })
    local buf = H.scratch({ "x" }, "spec-tree")
    local signals = context.gather()
    H.eq(signals.tree_path, "/from/the/registry", "a registered explorer answers the node path")
    H.eq(asked, buf, "... asked with the tree buffer")
    H.eq(
      context.default_target(signals),
      require("open.config").get().default_filemanager,
      "... and the default target there is the file manager"
    )
    explorer.register({
      name = "spec-tree",
      filetypes = { "spec-tree" },
      current_path = function()
        error("boom")
      end,
    })
    local ok, raised = pcall(context.gather)
    H.ok(ok, "gather() does not error when an explorer adapter raises")
    H.falsy(raised.tree_path, "... and has no tree_path then")
    explorer.unregister("spec-tree")
    H.falsy(context.gather().tree_path, "an unregistered explorer's buffer is no tree buffer")
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end

  -- gather(): the visual signal is the selection of the running Visual mode
  do
    H.scratch({ "hello world", "second line here" })

    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("v4l<Esc>", true, false, true), "x", false)
    H.eq(vim.fn.mode(), "n", "Visual mode was left")
    H.falsy(context.gather().visual, "a selection that was left is no signal")

    local seen
    vim.keymap.set("v", "<F2>", function()
      seen = context.gather().visual
    end, { buffer = 0 })

    vim.api.nvim_win_set_cursor(0, { 2, 0 })
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("v5l<F2>", true, false, true), "x", false)
    H.eq(seen, "second", "mid-selection, the text selected now, not the previous one")
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "x", false)
  end

  -- gather(): an empty line has no name under the cursor, which is not an error -----
  -- Not every Neovim raises here (0.12.2 answers ""), 0.12.6 does with E446: the stand-in raises like that one.
  do
    H.scratch({ "" })
    local real_expand = vim.fn.expand
    vim.fn.expand = function(what, ...)
      if what == "<cfile>" or what == "<cWORD>" then error("E446: No file name under cursor") end
      return real_expand(what, ...)
    end
    local ok, signals = pcall(context.gather)
    vim.fn.expand = real_expand
    H.ok(ok, "gather() on an empty line does not raise: " .. tostring(signals))
    H.falsy(ok and signals.cfile, "no cfile on an empty line")
    H.falsy(ok and signals.cword, "no cword on an empty line")
  end

  -- with_cache(): the cache is cleared even when the wrapped fn errors -------
  do
    H.scratch({ "x" })
    local orig_bufname = vim.api.nvim_buf_get_name
    local calls = 0
    vim.api.nvim_buf_get_name = function(...)
      calls = calls + 1
      return orig_bufname(...)
    end

    local ok = pcall(context.with_cache, function()
      context.gather()
      error("boom")
    end)
    H.falsy(ok, "the error inside with_cache propagates to the caller")

    calls = 0
    context.gather()
    context.gather()
    H.eq(calls, 2, "a prior error inside with_cache did not leave the cache stuck on")

    vim.api.nvim_buf_get_name = orig_bufname
  end
end
