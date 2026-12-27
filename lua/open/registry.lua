---@module 'open.registry'
---@brief Central handler registry for :Open.
---@description
--- Handlers are registered once during setup() and looked up by key at
--- command invocation time. Duplicate keys produce a warning to allow
--- user overrides without hard errors.

local notify = require("lib.nvim.notify").create("[open.registry]")

local M = {}

---@type table<string, OpenNvim.Handler>
local _handlers = {}

-- ---------------------------------------------------------------------------
-- Write API
-- ---------------------------------------------------------------------------

---Register a handler. Overwrites an existing registration with a warning.
---@param handler OpenNvim.Handler
---@return boolean success
function M.register(handler)
  if type(handler) ~= "table" then
    notify.error("handler must be a table")
    return false
  end
  if type(handler.key) ~= "string" or handler.key == "" then
    notify.error("handler.key must be a non-empty string")
    return false
  end
  if type(handler.run) ~= "function" then
    notify.error("handler '" .. handler.key .. "': run must be a function")
    return false
  end
  if type(handler.desc) ~= "string" then handler.desc = "(no description)" end
  if _handlers[handler.key] then
    notify.warn("'" .. handler.key .. "' already registered — overwriting")
  end
  _handlers[handler.key] = handler
  return true
end

-- ---------------------------------------------------------------------------
-- Read API
-- ---------------------------------------------------------------------------

---Look up a handler by key.
---@param key string
---@return OpenNvim.Handler|nil
function M.get(key)
  if type(key) ~= "string" then return nil end
  return _handlers[key]
end

---Return a sorted list of all registered handler keys.
---@return string[]
function M.list_keys()
  local keys = {}
  for k in pairs(_handlers) do
    keys[#keys + 1] = k
  end
  table.sort(keys)
  return keys
end

---Return all registered handlers sorted by key.
---@return OpenNvim.Handler[]
function M.list()
  local result = {}
  for _, h in pairs(_handlers) do
    result[#result + 1] = h
  end
  table.sort(result, function(a, b)
    return a.key < b.key
  end)
  return result
end

-- ---------------------------------------------------------------------------
-- Dispatch
-- ---------------------------------------------------------------------------

---The module that would register `target` but is not listed in `opts.handlers`, if any.
---The module is asked for its keys with a recorder: nothing gets registered.
---@param target string
---@return string|nil module_key
local function switched_off_module(target)
  local enabled = require("open.config").get().handlers
  for module_key, mod_path in pairs(require("open").HANDLER_MODULES) do
    if not vim.list_contains(enabled, module_key) then
      local found = false
      local ok, mod = pcall(require, mod_path)
      if ok and type(mod) == "table" and type(mod.register_all) == "function" then
        pcall(mod.register_all, function(h)
          if h.key == target then found = true end
          return true
        end)
      end
      if found then return module_key end
    end
  end
  return nil
end

---Look up and invoke the handler registered for `target`.
---@param target string
---@param ctx    OpenNvim.Context
---@return boolean|nil ok  nil while the handler asks the user: nothing is opened yet, and may never be
---@return string|nil err
function M.dispatch(target, ctx)
  local ok_cfg, cfg = pcall(require, "open.config")
  if ok_cfg and cfg.is_debug() then
    notify.info(
      string.format(
        "dispatch: target=%s text=%q is_url=%s is_path=%s",
        target,
        tostring(ctx and ctx.text),
        tostring(ctx and ctx.is_url),
        tostring(ctx and ctx.is_path)
      )
    )
  end

  local handler = M.get(target)
  if not handler then
    local off = switched_off_module(target)
    local err = off
        and string.format(
          "Handler '%s' is switched off: opts.handlers does not list '%s'",
          target,
          off
        )
      or string.format(
        "Unknown target: '%s'  (available: %s)",
        target,
        table.concat(M.list_keys(), ", ")
      )
    notify.error(err)
    return false, err
  end

  local ok, result = pcall(handler.run, ctx)
  if not ok then
    local err = string.format("Handler '%s' failed: %s", target, tostring(result))
    notify.error(err)
    return false, err
  end

  if result == false then return false, string.format("Handler '%s' reported failure", target) end
  if result == nil then return nil, nil end

  return true, nil
end

return M
