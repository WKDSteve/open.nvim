-- TESTS/comspec_spec.lua -- cmd.exe is found through %ComSpec% where neither %SystemRoot% nor the search path leads
-- there. Windows only: elsewhere a program keeps its bare name.

return function(H)
  if vim.fn.has("win32") == 0 then
    print("n/a  cmd.exe is a program of Windows")
    return
  end
  local util = require("open.util")
  local saved = {}
  for _, name in ipairs({ "PATH", "SystemRoot", "windir", "ComSpec" }) do
    saved[name] = vim.env[name]
  end

  local ok, err = pcall(H.tmpdir, function(dir)
    local cmd = dir:gsub("/", "\\") .. "\\cmd.exe"
    H.write(cmd, "")
    vim.env.PATH, vim.env.SystemRoot, vim.env.windir, vim.env.ComSpec = "", nil, nil, cmd
    H.eq(util.system_program("cmd.exe"), cmd, "for a browser that `start` opens")
    H.eq(util.path_program("cmd"), cmd, "for 'shell'")
    H.eq(util.system_program("git"), nil, "nothing else comes from it")

    vim.env.ComSpec = "cmd.exe"
    H.eq(util.system_program("cmd.exe"), nil, "a bare name in it could be the current folder's")
  end)

  for _, name in ipairs({ "PATH", "SystemRoot", "windir", "ComSpec" }) do
    vim.env[name] = saved[name]
  end
  if not ok then error(err, 0) end
end
