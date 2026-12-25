-- TESTS/viewer_linked_folder_spec.lua — the list of links shows a target below the cwd relative to it, also when the
-- text leads there through a link to a folder: the cwd is a resolved path, the target is as written.

return function(H)
  local viewer = require("open.viewer")
  local before = vim.fn.getcwd()
  local root = vim.fn.tempname()
  vim.fn.mkdir(root .. "/real/sub", "p")
  root = vim.fs.normalize(assert(vim.uv.fs_realpath(root)), { expand_env = false })
  local real, link = root .. "/real", root .. "/link"
  local linked, why = vim.uv.fs_symlink(real, link, { dir = true, junction = true })
  if not linked then
    print("n/a  this system lets the account make no link to a folder: " .. tostring(why))
    vim.fn.delete(root, "rf")
    return
  end

  local looked, realpath = {}, vim.uv.fs_realpath
  local ok, err = pcall(function()
    vim.cmd.cd(vim.fn.fnameescape(real))
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.uv.fs_realpath = function(path, ...)
      looked[#looked + 1] = path
      return realpath(path, ...)
    end

    H.eq(viewer.display_target({ target = link .. "/sub/a.md" }), "sub/a.md", "through the link")
    H.eq(viewer.display_target({ target = link .. "/b.md" }), "b.md", "directly in the folder")
    H.eq(viewer.display_target({ target = root .. "/c.md" }), root .. "/c.md", "outside: whole")

    looked = {}
    local links = {}
    for i = 1, 20 do
      links[i] = { kind = "path", lnum = i, col = 0, target = ("%s/sub/%d.md"):format(link, i) }
    end
    links[21] = { kind = "path", lnum = 21, col = 0, target = real .. "/sub/x.md" }
    links[22] = { kind = "path", lnum = 22, col = 0, target = "//open-spec.invalid/s/x.md" }
    links[22].unchecked = true
    local labels = viewer.labels(links, 100)
    H.ok(labels[20]:find(" sub/20.md", 1, true), "the rows of a list are short: " .. labels[20])
    H.eq(#looked, 1, "one look for the whole list: " .. table.concat(looked, ", "))
  end)
  vim.uv.fs_realpath = realpath
  vim.cmd.cd(vim.fn.fnameescape(before))
  vim.fn.delete(root, "rf")
  if not ok then error(err, 0) end
end
