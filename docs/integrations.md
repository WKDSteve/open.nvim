# open.nvim — Integrations

## urlview.nvim (superseded)

> **open.nvim now has this built in.** Use
> [`:Open viewer` / `:UrlView`](commands.md#open-viewer--urlview--mdlinksview) instead —
> it needs no third-party plugin, scans more scopes (files, directories, all
> buffers, a visual range — not just the current buffer), and can export to a
> table, markdown links, the clipboard, or a file in addition to opening a
> pick.

The `open.integrations.urlview` module remains for anyone still running
[urlview.nvim](https://github.com/axieax/urlview.nvim). It is opt-in and is
not loaded by `open.setup()`.

It registers a custom `open_in_browser` action so picked URLs are routed
through the `browser` handler (or whichever handler `default_browser` is set
to) instead of duplicating cross-platform browser-launch logic in a second
place.

```lua
{
  "axieax/urlview.nvim",
  lazy = true,
  cmd = { "UrlView" },
  dependencies = { "WKDSteve/open.nvim" },
  config = function()
    require("open.integrations.urlview").setup()
  end,
}
```

`setup(opts)` registers the `open_in_browser` action, then calls
`urlview.setup(opts)` with `default_action = "open_in_browser"` (and
`default_picker` set to telescope/fzf-lua when one of them is already
loaded — this never triggers a lazy-loaded picker's own load just to probe
for it) unless you already set those yourself. Pass `false` instead of a
table to only register the action without calling `urlview.setup()`.

### Migrating off it

Drop the `axieax/urlview.nvim` spec entirely. `:UrlView` is then provided by
open.nvim itself under the same command name, so existing keymaps and muscle
memory keep working.

Note that both cannot own `:UrlView` at once — whichever registers last wins.
If you want a different name for open.nvim's wrapper, or none at all, set
`viewer.commands.urls` (see [configuration.md](configuration.md)).

## telescope.nvim

`open.integrations.telescope` is an opt-in
[telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) source
that lists every registered handler with a live preview of what it would
open for the current context, and dispatches whichever one you pick — the
same effect as `:Open <key>`, but browsable and previewable first. Not
loaded by `open.setup()`.

```vim
:Telescope open
```

```lua
require("open.integrations.telescope").picker()
```

`:Telescope open` needs no configuration of its own: open.nvim ships
`telescope._extensions.open`, which telescope loads on first use (or with
`require("telescope").load_extension("open")`). With a lazy-loading plugin
manager open.nvim has to be on the runtimepath by then. `extension()` returns
the table that module registers, `{ exports = { open = picker } }`.

Each row shows the handler's key and description; the previewer shows what
that handler would actually open (path or URL) for the buffer you called it
from — so you can tell `notepad` and `filemanager` apart before committing.
`<CR>` dispatches the handler exactly like `:Open <key>` would.

## Context menu

`open.integrations.menu` contributes context-aware entries in the context-menu entry shape — it does **not**
depend on `menu` and never opens it itself. The entries are built with
[ui.nvim](https://github.com/WKDSteve/ui.nvim)'s `ui.contextmenu` helpers;
without ui.nvim installed, `M.items()`/`M.submenu()` simply return no
entries, same as when `menu.enable = false`. A host, typically your own
`<RightMouse>` dispatcher, composes the entries into its own menu:

`integrations.ui_menu = false` keeps ui.nvim's right-click menu (`ui.menu`)
from showing the fly-out while `items()`/`submenu()` keep working for any other
host. The module also answers `enabled()`, which is what `ui.menu` asks first
(`false` when that switch or `menu.enable` is off).

```lua
local items = require("open.integrations.menu").items()
-- prepend/append `items` to your own menu table, then menu.open(composed)

-- or a single fly-out entry:
local sub = require("open.integrations.menu").submenu()  -- { name = "Open", items = {…} } | nil
```

Since open.nvim acts on any buffer — including a focused Neo-tree / nvim-tree
/ netrw buffer — entries self-gate against the same `open.context`
resolution `:Open` itself uses: "Open in Browser" only appears when the
resolved target is a URL, "Reveal in File Manager" / "Open in Terminal" only
when it resolves to an existing path. On Windows a path on another computer
(`//server/share/x`) is offered without a look at it: the look alone connects to
that computer. The look comes with the choice, as it does with
`:Open` and the keys. The computers of the current file and of the working
directory are looked at right away. A handler switched off via `handlers` gets no
entry. "List Links Here" (`:Open viewer %`) is
always offered. Opt out entirely with `menu = { enable = false }` in
`setup()` — see [docs/configuration.md](configuration.md#menu).
