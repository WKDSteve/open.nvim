---@module 'open.foreign'
---@brief Which paths of a text may be looked at without the user asking for it.
---@description
--- On Windows a look at `//server/share/x` connects to that computer: the editor waits for it, and the account signs
--- in there. A context menu, a preview and a list of links look at whatever a text names, so they ask here before the
--- first look. `:Open` and the keys do not: there the user means this very path.
---
--- Which computer a path is on says `lib.nvim.fs.foreign_host`, by the text alone. The computers the user works on
--- already, that of the file and of the working directory, are looked at as before.

local M = {}

local MODULE = "lib.nvim.fs.foreign_host"

---@type fun(path: string): string|nil
local lib_host

---What a lib.nvim without the module leaves: a path that is plainly on this computer is, any other one is not looked at.
---@param path string
---@return string|nil
local function careful(path)
  local scheme = path:match("^(%a[%w+.-]*):")
  if scheme then return scheme:lower() == "file" and "" or nil end
  local rooted = path:find("^[/\\]") and path ~= "/"
  return rooted and not path:find("^/[^/\\?]") and "" or nil
end

---The other computer `path` is on; "" when it is not clear which one, nil for this one.
---@param path string
---@return string|nil
function M.host(path)
  if not lib_host then
    local ok, found = pcall(require, MODULE)
    lib_host = ok and type(found) == "function" and found or nil
    if not lib_host then
      lib_host = careful
      vim.schedule(function()
        require("lib.nvim.notify").create("[open]").warn(
          ("lib.nvim is too old, it has no %s: until it is updated, a menu, a preview or a list of links looks at no path that may be on another computer"):format(
            MODULE
          )
        )
      end)
    end
  end
  return lib_host(path)
end

---The computers the user works on: that of the current file, of the working directory and of `path`.
---@param path string|nil
---@return table<string, true>
function M.own(path)
  local own = {}
  if vim.fn.has("win32") == 0 then return own end
  for _, at in ipairs({ vim.api.nvim_buf_get_name(0), vim.fn.getcwd(), path }) do
    local host = M.host(at)
    -- an unclear one is nobody's own
    if host and host ~= "" then own[host] = true end
  end
  return own
end

---Whether `path` is on a computer that is none of `own`. Only on Windows: elsewhere `//x/y` is an ordinary path.
---@param path string
---@param own table<string, true>
---@return boolean
function M.elsewhere(path, own)
  if vim.fn.has("win32") == 0 then return false end
  local host = M.host(path)
  return host ~= nil and not own[host]
end

return M
