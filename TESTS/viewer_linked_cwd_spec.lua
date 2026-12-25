-- TESTS/viewer_linked_cwd_spec.lua — the list of links names a file below the working directory relative to it, also
-- when one of the two is written through a link to a folder.

return function(H)
  local viewer = require("open.viewer")
  local before = vim.fn.getcwd()

  H.tmpdir(function(dir)
    dir = vim.fs.normalize(assert(vim.uv.fs_realpath(dir)), { expand_env = false })
    local real, link = dir .. "/real", dir .. "/link"
    H.write(real .. "/sub/a.md", "a")
    H.write(dir .. "/other/a.md", "a")
    local linked, why = vim.uv.fs_symlink(real, link, { dir = true, junction = true })
    if not linked then
      print("n/a  this system lets the account make no link to a folder: " .. tostring(why))
      return
    end

    local function shown(target)
      return viewer.display_target({ target = target })
    end

    -- Windows keeps the link in the working directory, elsewhere Neovim resolves it: both ways to go there
    for _, cwd in ipairs({ real, link }) do
      vim.cmd.cd(vim.fn.fnameescape(cwd))
      local ok, err = pcall(function()
        H.eq(shown(real .. "/sub/a.md"), "sub/a.md", "the real name, below " .. cwd)
        H.eq(shown(link .. "/sub/a.md"), "sub/a.md", "the name through the link, below " .. cwd)
        H.eq(shown(link .. "/new.md"), "new.md", "a file that is not there yet, below " .. cwd)
        H.eq(shown(dir .. "/other/a.md"), dir .. "/other/a.md", "a file elsewhere stays whole")
      end)
      -- out of the folder before it is deleted: Windows keeps the working directory of a process
      vim.cmd.cd(vim.fn.fnameescape(before))
      if not ok then error(err, 0) end
    end

    -- the cwd as Windows reports it: no other system can be brought to keep the link, so the answer is made up here
    local getcwd = vim.fn.getcwd
    vim.fn.getcwd = function()
      return link
    end
    local fine, why_not = pcall(function()
      H.eq(shown(real .. "/sub/a.md"), "sub/a.md", "the real name, the cwd through the link")
      H.eq(shown(link .. "/sub/a.md"), "sub/a.md", "both through the link")
      H.eq(shown(dir .. "/other/a.md"), dir .. "/other/a.md", "a file elsewhere stays whole")
    end)
    vim.fn.getcwd = getcwd
    if not fine then error(why_not, 0) end

    -- a target on another computer is not looked at, and a folder is looked up once for the whole list
    local realpath, asked = vim.uv.fs_realpath, {}
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.uv.fs_realpath = function(path, ...)
      asked[#asked + 1] = path
      return realpath(path, ...)
    end
    local folders = {}
    local ok, err = pcall(function()
      viewer.display_target({ target = "//open-spec.invalid/share/a.md" }, folders)
      for _, path in ipairs(asked) do
        H.eq(path:find("open-spec.invalid", 1, true), nil, "no look at the share")
      end
      viewer.display_target({ target = link .. "/sub/a.md" }, folders)
      local first = #asked
      viewer.display_target({ target = link .. "/sub/b.md" }, folders)
      H.eq(#asked, first, "the second file of a folder costs no look")
    end)
    vim.uv.fs_realpath = realpath
    if not ok then error(err, 0) end
    vim.uv.fs_unlink(link)
  end)
end
