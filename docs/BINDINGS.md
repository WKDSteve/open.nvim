# open.nvim — Bindings

Full inventory of user commands, keymaps, and autocmds registered by
open.nvim. See [lua/open/bindings/](../lua/open/bindings/) for the
source.

## Table of content

  - [Usrcmds](#usrcmds)
  - [Keymaps](#keymaps)
  - [Autocmds](#autocmds)

---

## Usrcmds

Built via [`lib.nvim.bindings.usercmd.composer`](https://github.com/WKDSteve/lib.nvim)
with `<Tab>` completion, defined in
[lua/open/bindings/usrcmds.lua](../lua/open/bindings/usrcmds.lua).

| Command | Registered in |
|---|---|
| `:Open [target] [scope]` | [lua/open/bindings/usrcmds.lua](../lua/open/bindings/usrcmds.lua) |
| `:Open viewer [kind] [scope] [options]` | [lua/open/bindings/usrcmds.lua](../lua/open/bindings/usrcmds.lua) |
| `:UrlView [scope] [options]` | Shallow wrapper pinning `kind=urls`; name from `viewer.commands.urls`, `false` disables it |
| `:MDLinksView [scope] [options]` | Shallow wrapper pinning `kind=mdlinks`; name from `viewer.commands.mdlinks` |

`viewer.commands.all` (default `false`) adds a third wrapper for every link
kind under the name you give it.

`:Open` tab-completion:
- 1st arg (`target`) → `viewer` and all registered handler keys (see `:Open`
  in [commands.md](commands.md)).
- 2nd arg (`scope`) → `%`, `cfile`, `cwd`, `git`, `path=<file completion>`,
  all named scope keywords, then general file completion.

`:Open viewer` tab-completion:
- 1st arg → kinds (`all`, `urls`, `mdlinks`, `files`, `paths`) **and** scopes
  (`%`, `cwd`, `buffers`, files). The handler disambiguates: a token that
  names a kind is one, anything else is the scope.
- 2nd arg (`scope`) → `%`, `cwd`, `buffers`, then general file completion.
- `sort=` → `none`, `file`, `kind`, `alpha`.
- `out=` → `picker`, `table`, `clipboard`, `mdlinks`, `csv`, `echo`, `file:`.
- Flags → `--paths`, `--anchors`, `--dupes`, `--flat`.

The wrapper commands pin the kind, so their single positional is always the
scope. All of them accept a range.

`viewer` is a reserved handler key: `:Open viewer` matches the literal
subcommand route before the flat `:Open [target]` grammar sees it, so a
handler registered under that key would be unreachable.

See [docs/commands.md](commands.md) for the full command reference and scope
tokens.

## Keymaps

None by default. `setup()` accepts an optional `keymaps` table to register
fixed, common invocations without writing `vim.keymap.set` yourself:

```lua
require("open").setup({
  keymaps = {
    open_default  = "<leader>oo",  -- :Open
    open_browser  = "<leader>ob",  -- :Open browser
    open_manager  = "<leader>of",  -- :Open filemanager
    open_split    = "<leader>os",  -- :Open split
    open_terminal = "<leader>ot",  -- :Open terminal
  },
})
```

**The accepted keys come from the handler registry**, so `open_<handler key>`
works for every registered handler except `default` (`open_default` means the
bare `:Open`) — `split`, `vsplit`, `tab`, `terminal`,
`image`, `notepad`, `filemanager`, `browser`, the named browsers
(`open_firefox`, `open_chrome`, …), and any handler you added through
`custom_handlers`. `open_manager` is kept as a historical alias of
`open_filemanager`.

Registered in [lua/open/bindings/keymaps.lua](../lua/open/bindings/keymaps.lua).
An unrecognized key warns, names the accepted ones, and registers nothing for
it. A
handler you switched off via `opts.handlers` is rejected the same way, rather
than being mapped to a command that would fail when pressed. You can still
map `:Open` (or any other invocation) yourself instead:

```lua
vim.keymap.set("n", "<leader>oo", "<Cmd>Open<CR>")
```

## Autocmds

| Event | Pattern | Registered in |
|---|---|---|
| `BufReadCmd` | `opts.office_open.extensions`, default `*.doc,*.docx,*.xls,*.xlsx,*.ppt,*.pptx,*.msg,*.oft,*.odt,*.ods,*.odp` | [lua/open/office_open.lua](../lua/open/office_open.lua) |

Redirects a read of any matching path to the system default application
(`lib.nvim.cross.open_default` — the same dispatch as the `default`
handler) instead of loading it as a text buffer, then wipes the empty
placeholder buffer Neovim created for the read. Fires for `:e`, `gf`, a
picker result, or a tree plugin's `<CR>` alike — `BufReadCmd` is Neovim's
own read hook, not something any one caller opts into. A read without a
window (`:vimgrep`, `bufload()`) gets the file as text and opens nothing.
`WinNew` (same group) tells a split made for a document, which is closed
again, from a window that was there, which stays. When `setup()` runs before
Neovim's zip reader is loaded (zipPlugin, or `plugin/zip.lua` since 0.13), a
`SourcePost` autocmd waits for it, to take the configured extensions from it.

Set `office_open.enabled = false`, or `office_open.extensions = {}`, to
disable it. See [docs/configuration.md](configuration.md#office_open).
