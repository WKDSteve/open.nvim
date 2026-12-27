---@module 'open.handlers.image'
---@brief Handler that renders an image inside the terminal instead of handing
---       it to an external application.
---@description
--- `:Open image [scope]` draws the target with
--- [images.nvim](https://github.com/WKDSteve/images.nvim) — the image
--- appears in the Neovim window, no external viewer opens.
---
--- Why a dedicated handler rather than routing through "default": the default
--- handler asks the OS to pick an application, which for an image means a
--- separate window stealing focus. This one keeps you in the editor.
---
--- images.nvim is a soft dependency. Without it, or when `images.show` fails,
--- the handler falls back to the system default application, so `:Open image`
--- never dead-ends.

local notify = require("lib.nvim.notify").create("[open.image]")
local util = require("open.util")

local M = {}

---Draw it, or give it to the system application.
---@internal
---@param ctx OpenNvim.Context
---@return boolean|nil
local function show(ctx)
  local ok, images = pcall(require, "images")
  if ok and type(images.show) == "function" then
    local called, shown = pcall(images.show, ctx.path or ctx.text)
    if called and shown then return true end
    -- images.nvim reports its own reason (file missing, terminal incapable);
    -- a second message here would only duplicate it. A thrown error has not
    -- been reported by anyone, so that one is.
    if not called then notify.warn("images.show failed: " .. tostring(shown)) end
  else
    notify.info("images.nvim not installed — opening in the system application")
  end

  local missing = util.missing_path(ctx)
  if missing then
    notify.error("Path does not exist: " .. missing)
    return false
  end

  return util.ask(ctx, function()
    local opened, err = require("lib.nvim.cross.open_default")(ctx.path or ctx.text)
    if not opened then
      notify.error(util.redact(err or ("Cannot determine how to open: " .. ctx.text)))
    end
    return opened
  end)
end

---Shared run() body for the "image" handler key.
---@internal
---@param ctx OpenNvim.Context
---@return boolean|nil
local function run(ctx)
  if ctx.path then return show(ctx) end
  -- drawing reads the file, so the computer is asked about before that; a program only matters to the system
  return util.ask(ctx, function()
    return show(vim.tbl_extend("force", ctx, { host_asked = true }))
  end, true)
end

---@param register_fn fun(h: OpenNvim.Handler): boolean
function M.register_all(register_fn)
  register_fn({
    key = "image",
    desc = "Render an image inside the terminal (via images.nvim)",
    run = run,
  })
end

return M
