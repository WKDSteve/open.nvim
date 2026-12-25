# open.nvim — Installation

## Table of content

- [Requirements](#requirements)
- [Installing](#installing)

## Requirements

| | |
| --- | --- |
| Neovim | **0.11+** |
| [lib.nvim](https://github.com/WKDSteve/lib.nvim) | required — the `:Open` command layer, with completion over both arguments |

Everything else is resolved from the platform at runtime — Explorer, Finder or
`xdg-open`, whichever browser is installed, the system default application.
Optional, each degrading to nothing when absent:

| | |
| --- | --- |
| [images.nvim](https://github.com/WKDSteve/images.nvim) | An inline image viewer instead of the system one |
| telescope.nvim | An opt-in picker that lists the registered handlers (`open.integrations.telescope`) |
| [ui.nvim](https://github.com/WKDSteve/ui.nvim) | Backs the handler-choice picker (`opts.picker.enabled = true`) and the `open.integrations.menu` context-menu entries |

No external tool is declared in [install.json](install.json), which is read by lib.nvim's
[deps module](https://github.com/WKDSteve/lib.nvim/blob/main/lua/lib/nvim/deps/README.md),
so there is nothing to install and no first-run popup.

See `:checkhealth open`, documented in [health-check.md](health-check.md), for
which platform tools resolved.

## Installing

open.nvim only does anything once `:Open` is actually invoked, so it should be
loaded lazily on that command rather than eagerly at startup (`lazy = false`)
or on a UI event (`event = "VeryLazy"`) — those would just load the plugin
sooner for no benefit.

```lua
-- lazy.nvim
{
  "WKDSteve/open.nvim",
  cmd  = { "Open", "UrlView", "MDLinksView" },
  dependencies = { "WKDSteve/lib.nvim" },
  opts = {},
}
```

```lua
-- packer
use {
  "WKDSteve/open.nvim",
  requires = { "WKDSteve/lib.nvim" },
  cmd = { "Open", "UrlView", "MDLinksView" },
  config = function()
    require("open").setup()
  end,
}
```

See [docs/configuration.md](configuration.md) for all available `setup()` options.
