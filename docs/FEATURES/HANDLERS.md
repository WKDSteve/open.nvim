# Handlers

Each `:Open <target>` handler, and the pieces around handler dispatch that
aren't specific to any one of them.

## System default app handler

`:Open default` hands the target to the OS the way a double-click would —
extension/scheme-based dispatch, so a PDF opens in your PDF viewer and a
`.docx` in Word. The cross-platform dispatch (including WSL→Windows path
translation) lives in `lib.nvim.cross.open_default`, shared rather than
duplicated in this plugin.

Only a web or mail address (`http://`, `https://`, `mailto:`, `www.host`) is
handed on without a look. A `file:` address and a path are judged as below. Every
other address (`url:`, `shell:`, `ms-settings:`, `ftp:`, …) is asked about, since
the system alone decides what it starts; a named browser just shows it. The question
is lib.nvim's, or open.nvim's own with a lib.nvim that does not ask about schemes. A search of
the default browser is not asked about: what is opened there is the search address.
No file is looked for behind an address: `file://host/x.exe#/../../README.md` is an
address, not the README beside it.

A `file:` address on another computer is asked about first, with the name of the
computer, and one the system would run instead of showing is asked about, too.
Both questions start on "No". The `browser` and `image` handlers do the same. A
named browser (`firefox`, …) only asks about the computer, because it shows a
file and runs none; when it is not found and `start` gets the address, both are
asked. Nothing is opened where nobody can be asked, or with a lib.nvim that is
too old to ask.

A path in the text (under the cursor, or selected) that leads to a file the system
would run is asked about first by these handlers: the question shows the full path
and starts on "No". A file you name yourself (`path=…`, `%`) or one from a tree is
opened without a question.

- **Module:** `open/handlers/default.lua`, `lib.nvim.fs.open.ask_program`
- **Usercmds:** `:Open default`

## Office document auto-redirect

`.docx`, `.xlsx`, `.pptx` (and their legacy and OpenDocument counterparts,
plus Outlook's `.msg` and `.oft`) are binary containers — Neovim reading one as text just shows garbage. A
`BufReadCmd` autocmd intercepts a read of any configured extension, hands
the path to the same `lib.nvim.cross.open_default` dispatch the `default`
handler uses, and wipes the placeholder buffer Neovim created for the read.
Fires on any read of a matching path — `:e`, `gf`, a picker, a tree
plugin's `<CR>` — not only `:Open default`. A `.msg` or `.oft` is only
redirected when its first 8 bytes are the OLE compound file signature
(`D0 CF 11 E0 A1 B1 1A E1`); a text file with that extension (a ROS message
file, for example) is read into a normal buffer. When that read fails, a
message says so and the empty buffer cannot be written (`buftype` is
`nowrite`), so `:w!` does not empty the file; `:edit` tries again.

- **Module:** `open/office_open.lua`
- **Autocmds:** [`../BINDINGS.md#autocmds`](../BINDINGS.md#autocmds)
- **Config:** `opts.office_open.enabled` (default `true`),
  `opts.office_open.extensions` (default
  `{"doc","docx","xls","xlsx","ppt","pptx","msg","oft","odt","ods","odp"}`)

## Browser handlers

`:Open browser` opens the target in the system default browser; plain text
that isn't a URL becomes a Google search query instead of failing. An address of
any scheme (`mailto:`, `ssh://`, `postgres://`, …) is never searched for, and a
text holding one with a user name or password is not sent anywhere. Messages show `***` in place of such a name and password. Six
named handlers (`chrome`, `chromium`, `firefox`, `edge`, `brave`, `opera`)
target a specific browser instead of whatever's set as default, and
`safari` is registered but refuses to run outside macOS. `chromium` takes
Chromium where it is found and Google Chrome otherwise. A local file path
is opened with the `file://` scheme. Platform dispatch differs by target:
Windows hands the system default to the registered protocol handler
(`rundll32 url.dll,FileProtocolHandler`, no `cmd.exe` re-tokenizing;
`explorer.exe` would open a folder for a URL with a query), while a *named*
browser is resolved to its executable (PATH, then the default install
directories) and started with the URL as a plain argument, so `&` and `%VAR%`
stay untouched. Only when the executable cannot be found does it fall back to
`cmd.exe /C start <token>`, with `&|<>^` caret-escaped and `%` percent-encoded.

On Windows a program is never taken from the current folder, which a cloned
project could fill with a `rundll32.exe`, `notepad.exe`, `chrome.exe` or
`git.exe` of its own: the programs of the system are started by their full path,
and `start` is not used when the folder holds a file it would run instead.

- **Module:** `open/handlers/browser.lua`
- **Usercmds:** `:Open browser` · `:Open chrome` · `:Open chromium` ·
  `:Open firefox` · `:Open edge` · `:Open brave` · `:Open opera` ·
  `:Open safari`

## File manager reveal

`:Open filemanager` opens a path in the system file manager. With the
default `reveal = true`, a *file* target is selected inside its parent
directory (Explorer `/select,`, Finder `open -R`, or a select-capable Linux
manager); with `reveal = false`, or when no select-capable manager is
found, it opens the parent directory instead. A *directory* target is
always navigated into regardless of `reveal`. `xdg-open` is deliberately
never handed a file when revealing, since that launches the file's default
*application*, not a file manager.

- **Module:** `open/handlers/filemanager.lua`, `lib.nvim.cross.reveal_in_fm`
  (shared with filetree.nvim's `<leader>fm`)
- **Usercmds:** `:Open filemanager`
- **Config:** `opts.filemanager.reveal` (default `true`),
  `opts.filemanager.command` (launcher override, default `nil`)

## Notepad / scratch text editor

`:Open notepad` (alias: `:Open editor`) writes the target text to a
temporary file and opens it in the platform's GUI text editor — Notepad on
Windows, TextEdit on macOS, the first of `xdg-open`/gedit/kate/mousepad/
leafpad/pluma/xed found on PATH on Linux. On WSL the temp file's path is
converted through `lib.nvim.cross.fs.wslpath`'s `to_win()` before being
handed to `notepad.exe`, since a Windows binary cannot open a Linux-side
path.

- **Module:** `open/handlers/notepad.lua`
- **Usercmds:** `:Open notepad` · `:Open editor`

## Neovim split / vsplit / tab handlers

`:Open split`, `:Open vsplit`, and `:Open tab` open a file path inside the
current Neovim session via `:split`, `:vsplit`, and `:tabedit`
respectively, instead of handing it to any external program. All three
reject URL targets outright and validate the path exists on disk before
running the ex-command.

- **Module:** `open/handlers/nvim_internal.lua`
- **Usercmds:** `:Open split` · `:Open vsplit` · `:Open tab`

## Terminal-in-directory handler

`:Open terminal` opens a terminal split (`botright split` + `:terminal`,
already in insert mode) rooted in the target's directory via `:lcd`. A
directory target is used as-is; a file target resolves to its parent
directory, so `:Open terminal cfile` on a file path drops you into a shell
next to that file rather than trying to `cd` into it.

On Windows a `'shell'` that names its program bare (`cmd.exe`, the default) is
started by its full path, found in the folders of the search path: Windows
would look in the current folder first, which is the target's folder here, and
run a `cmd.exe` that a cloned project brought along. A `'shell'` that is found
in none of those folders is reported and nothing is started.

- **Module:** `open/handlers/terminal.lua` (`resolve_dir`, `M.register_all`)
- **Usercmds:** `:Open terminal`

## Image handler

`:Open image` renders the target image inside the terminal via
[images.nvim](https://github.com/WKDSteve/images.nvim) instead of
launching an external viewer that steals window focus. images.nvim is a
soft dependency: when it isn't installed, or its `show()` call reports
failure, the handler falls back to the system default application handler
so `:Open image` never dead-ends into an error with nothing happening.

- **Module:** `open/handlers/image.lua`
- **Usercmds:** `:Open image`
- **Config:** included in `opts.handlers` by default (`"image"`)
