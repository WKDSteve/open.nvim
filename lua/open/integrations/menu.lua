---@module 'open.integrations.menu'
---@brief Context-aware menu entries (soft, opt-in integration).
---@description
--- open.nvim does not depend on a menu plugin. It *provides* a list of
--- entries in the context-menu entry shape, built with
--- `ui.contextmenu`'s helpers, and a host — typically the user's own
--- RightMouse dispatcher — composes them into its own menu for the current
--- buffer, e.g.:
--- >
---   local items = require("open.integrations.menu").items()
---   -- prepend/append `items` to your own menu table, then menu.open(composed)
--- <
--- open.nvim is meant to be useful from *any* buffer — including a Neo-tree /
--- nvim-tree / netrw tree buffer, which `open.context` already resolves the
--- node under the cursor for — so entries self-gate against that same
--- resolution instead of always showing all of them regardless of what is
--- under the cursor: "Open in Browser" only appears when the resolved target
--- is actually a URL, "Reveal in File Manager" / "Open in Terminal" only
--- when it resolves to an existing path. A path on another computer is offered
--- without a look at it (`open.foreign`): the look comes with the choice. Opt out entirely via
--- `config.menu.enable = false`.
---
--- The entry builders are ui.nvim's `ui.contextmenu` (`group`/`entry`/
--- `submenu`). ui.nvim degrades to nothing when absent, same as every other
--- optional dependency in docs/installation.md: `M.items()` returns an empty
--- list and `M.submenu()` returns nil, exactly as when the integration is
--- disabled or nothing in the context resolves to anything.

local M = {}

---@internal
--- One glyph per entry, drawn in the renderer's icon column (`opts.icon`), never in the
--- label: a label that starts with spaces or a glyph indents its row past every other one.
--- ASCII fallback without a declared Nerd Font. Built on first use, not at load.
---@return table<string, string>
local function icons()
  local nerd = require("lib.nvim.ui.nerd_font")
  return {
    open = nerd.glyph("F03CC", "o"), -- open-in-new
    browser = nerd.glyph("F059F", "w"), -- web
    manager = nerd.glyph("F024B", "d"), -- folder
    terminal = nerd.glyph("F018D", ">"), -- console
    links = nerd.glyph("F0337", "L"), -- link
  }
end

---@internal
---Lazily load ui.contextmenu. This module is itself opt-in (never required
---by `open.setup()`); without ui.nvim there is nothing to build entries
---with, not a hard error.
---@return table|nil
local function contextmenu()
  local ok, mod = pcall(require, "ui.contextmenu")
  return ok and mod or nil
end

--- Whether a host that asks first (ui.nvim's `ui.menu`) may show this
--- plugin's fly-out: `integrations.ui_menu` is not false and the `menu` group
--- is not switched off. `items()`/`submenu()` themselves stay governed by
--- `menu` alone, so other hosts are unaffected by `ui_menu`.
---@return boolean
function M.enabled()
  local cfg = require("open.config").get()
  if (cfg.integrations or {}).ui_menu == false then return false end
  return (cfg.menu or {}).enable ~= false
end

--- Build the open.nvim menu entries for the current cursor/buffer context.
--- Returns an empty list when ui.nvim is not installed, the integration is
--- disabled, or nothing in the current context resolves to anything, so a
--- host can safely `vim.list_extend` it unconditionally.
---@param _opts? table  reserved for future use
---@return table[]  context-menu entry list (possibly empty)
function M.items(_opts)
  local cm = contextmenu()
  if not cm then return {} end

  local cfg = require("open.config").get()
  local mcfg = cfg.menu or {}
  if mcfg.enable == false then return {} end

  local context = require("open.context")
  local keymaps = cfg.keymaps or {}
  local icon = icons()
  local out = {}

  context.with_cache(function()
    local signals = context.gather({ unasked = true })

    local default_target = context.default_target(signals)
    local default_ctx = context.resolve(nil, default_target, signals)
    local browser_ctx = context.resolve(nil, cfg.default_browser, signals)
    local fm_ctx = context.resolve(nil, cfg.default_filemanager, signals)
    local term_ctx = context.resolve(nil, "terminal", signals)

    -- A handler switched off via `opts.handlers` gets no entry. Looked up in lower case, as
    -- `open.open()` does with the key an entry hands it: `default_browser = "Firefox"` works here.
    local registry = require("open.registry")
    local function has(key)
      return registry.get(key:lower()) ~= nil
    end

    -- An entry runs after the menu has closed, and Visual mode is over by then: a selection it was offered for is
    -- kept, else the word under the cursor is opened in its place. Without one `open()` looks again.
    local kept = signals.visual and signals or nil
    ---@param target string
    local function open(target)
      require("open").open(target, nil, kept and { signals = context.asked(kept) } or nil)
    end

    cm.group(
      out,
      cm.entry(has(default_target) and default_ctx ~= nil, "Open", function()
        open(default_target)
      end, keymaps.open_default, { icon = icon.open })
    )

    cm.group(
      out,
      cm.entry(
        has(cfg.default_browser) and browser_ctx ~= nil and browser_ctx.is_url,
        "Open in Browser",
        function()
          open(cfg.default_browser)
        end,
        keymaps.open_browser,
        { icon = icon.browser }
      ),
      cm.entry(
        has(cfg.default_filemanager) and (signals.unchecked or (fm_ctx ~= nil and fm_ctx.is_path)),
        "Reveal in File Manager",
        function()
          open(cfg.default_filemanager)
        end,
        keymaps.open_manager,
        { icon = icon.manager }
      ),
      cm.entry(
        has("terminal") and (signals.unchecked or (term_ctx ~= nil and term_ctx.is_path)),
        "Open in Terminal",
        function()
          open("terminal")
        end,
        nil,
        { icon = icon.terminal }
      )
    )

    -- Always available: scans the current buffer for links regardless of
    -- what is under the cursor, so it does not need context.resolve at all.
    cm.group(
      out,
      cm.entry(true, "List Links Here", function()
        require("open.viewer").run({ scope = "%" })
      end, nil, { icon = icon.links })
    )
  end)

  return out
end

--- Convenience: the open.nvim entries wrapped as a single nested submenu
--- entry, for hosts that prefer an "Open ▸" fly-out instead of inline
--- entries. Returns nil when there is nothing to show (including when
--- ui.nvim is not installed).
---@param label? string  submenu label (default "Open")
---@return table|nil
function M.submenu(label)
  local cm = contextmenu()
  if not cm then return nil end
  return cm.submenu(label or "Open", M.items(), { icon = icons().open })
end

return M
