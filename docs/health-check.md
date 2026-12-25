# open.nvim — Health Check

```
:checkhealth open
```

Reports:
- Neovim version and `vim.system` availability
- `lib.nvim.notify` and `lib.nvim.bindings.usercmd.composer` presence (the `:Open`
  command is built on the composer), and `lib.nvim.fs.foreign_host`, which says
  which paths a menu, a preview or a list of links must not look at by itself;
  a warning when lib.nvim is too old to ask about a `file:` address
- Detected platform (Windows / WSL / macOS / Linux)
- Per-platform tool availability (explorer.exe, xdg-open, rundll32.exe, …)
- `setup()` options: unrecognized keys (with a "did you mean" hint) and
  values that did not fit their option — each falls back to its default
  instead of aborting `setup()` or being silently ignored
- `office_open` auto-redirect status and its configured extensions
- Optional plugins found: images.nvim, urlview.nvim, telescope.nvim
- All registered handlers and their descriptions
- The tools declared in [install.json](install.json) (none)
