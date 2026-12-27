---@meta
---@module 'open.@types'
---@brief Shared type definitions for open.nvim.

-- ---------------------------------------------------------------------------
-- Handler keys
-- ---------------------------------------------------------------------------

---@alias OpenNvim.HandlerKey
---| '"default"'       # System default application (like a double-click)
---| '"browser"'       # System default browser
---| '"chrome"'        # Google Chrome / Chromium
---| '"chromium"'      # Chromium
---| '"edge"'          # Microsoft Edge
---| '"firefox"'       # Mozilla Firefox
---| '"brave"'         # Brave
---| '"opera"'         # Opera
---| '"safari"'        # Safari (macOS only)
---| '"filemanager"'   # System file manager
---| '"notepad"'       # System default GUI text editor
---| '"editor"'        # Alias for notepad
---| '"split"'         # Open file in Neovim horizontal split
---| '"vsplit"'        # Open file in Neovim vertical split
---| '"tab"'           # Open file in Neovim new tab
---| '"terminal"'      # Open a terminal split in the target's directory
---| string            # User-registered extension key

-- ---------------------------------------------------------------------------
-- Platform
-- ---------------------------------------------------------------------------

---Platform flags, determined once at startup and cached for the session.
---@class OpenNvim.Platform
---@field is_win   boolean  True on native Windows (win32 / win64)
---@field is_mac   boolean  True on macOS
---@field is_wsl   boolean  True when running inside WSL
---@field is_linux boolean  True on any Linux (including WSL)

-- ---------------------------------------------------------------------------
-- Context
-- ---------------------------------------------------------------------------

---Resolved text and metadata passed to every handler's run() function.
---@class OpenNvim.Context
---@field text    string   The resolved text: path, URL, or plain text
---@field is_url  boolean  True when text looks like a URL (http/https/ftp/www)
---@field is_path boolean  True when text resolves to an existing filesystem path
---@field path?   string   That path, absolute; `text` may be relative to the buffer's directory or hold `~` / `$VAR`
---@field names_file? boolean True when `text` was given as a file or folder (`%`, `path=`, a tree node), on disk or not
---@field is_buffer?  boolean True when that file is the one of the current buffer
---@field from_buffer? boolean True when the text under the cursor or the selection named it, not the user or a tree
---@field host_asked? boolean True when the user has said yes to the computer that `text` names

-- ---------------------------------------------------------------------------
-- Signals
-- ---------------------------------------------------------------------------

---Raw, target-agnostic signals gathered from the current editor state.
---@class OpenNvim.Signals
---@field tree_path   string|nil  Node path when the cursor is in a tree buffer (netrw, or an explorer of lib.nvim.explorer)
---@field cfile       string|nil  Raw <cfile> text under the cursor, if any
---@field cfile_path  string|nil  cfile resolved to an existing path on disk, if any
---@field cword       string|nil  Raw <cWORD> text under the cursor, if any
---@field visual      string|nil  Visual selection text (only set while in Visual mode via <Cmd>)
---@field buffer_path string|nil  Path of the current buffer, if it has a name
---@field unasked     boolean|nil Gathered for a menu or a preview: no path on another computer is looked at
---@field unchecked   boolean|nil cfile may be a path on another computer, and was not looked at

---What `open.open()` is told beside the target and the scope.
---@class OpenNvim.OpenOpts
---@field host_asked? boolean          The user has said yes to the computer that the scope names
---@field signals?    OpenNvim.Signals What was under the cursor or selected when the choice was offered

-- ---------------------------------------------------------------------------
-- Handler
-- ---------------------------------------------------------------------------

---A handler registered in the Open registry.
---@class OpenNvim.Handler
---@field key  string                                  Unique completion key, e.g. "chrome"
---@field desc string                                  Human-readable one-line description
---@field run  fun(ctx: OpenNvim.Context): boolean|nil Returns true when dispatch succeeded, nil while the user is asked

-- ---------------------------------------------------------------------------
-- Viewer
-- ---------------------------------------------------------------------------

---Syntactic kind — how the link was written.
---@alias OpenNvim.Viewer.Kind
---| '"url"'     # bare URL (scheme://… or www.…)
---| '"mdlink"'  # markdown inline link [text](target)
---| '"path"'    # filesystem path that exists on disk

---Filter token — which links to keep. Deliberately overlapping: `urls`
---selects on the *target* (a markdown link to https:// counts), `mdlinks`
---selects on the *syntax* (a markdown link to a local file counts).
---@alias OpenNvim.Viewer.Filter
---| '"all"'      # everything
---| '"urls"'     # target is a URL, however it was written
---| '"mdlinks"'  # markdown-syntax links, whatever they point at
---| '"files"'    # target is a local file or directory
---| '"paths"'    # bare filesystem paths (requires --paths)

---One link found by `:Open viewer`, with enough provenance to jump back to it.
---@class OpenNvim.Viewer.Link
---@field target     string                 Resolved target: a URL, or an absolute path
---@field raw_target string                 Target exactly as written in the source
---@field kind       OpenNvim.Viewer.Kind   How it was recognized
---@field is_url     boolean                True when `target` is browser-openable
---@field is_anchor  boolean                True for a bare in-document anchor ("#heading")
---@field display    string                 Text as it appeared in the source
---@field text       string|nil             Label, for markdown links only
---@field lnum       integer                1-based line number in its file/buffer
---@field col        integer                0-based byte column
---@field file       string|nil             Absolute source path, when known
---@field bufnr      integer|nil            Source buffer, when it came from one
---@field unchecked  boolean|nil            The target is on another computer and was not looked at yet
---@field base_dir   string|nil             With `unchecked`: the directory a relative target is resolved against

--- What `:Open viewer` (and its wrapper commands) hand to `viewer.run`, and
--- what `bindings/usrcmds.lua` builds out of the parsed command line.
---
--- Declared because `M.run` took a bare `table`, which says nothing about the
--- twelve keys it actually reads -- and left every one of them undefined to a
--- caller, a reader, and the spec that asserts on them.
---@class OpenNvim.Viewer.RunOpts
---@field kind?      OpenNvim.Viewer.Filter  Which links to keep (default "all").
---@field scope?     string   Scope token: a buffer, "cwd", a path, ... (default: the current buffer).
---@field sort?      string   "none"|"file"|"kind"|"alpha"; falls back to `viewer.sort`.
---@field out?       string   "picker"|"table"|"clipboard"|"mdlinks"|"csv"|"echo"|"file:<path>"; falls back to `viewer.output`.
---@field match?     string   Lua pattern the target must match.
---@field paths?     boolean  Also recognize bare filesystem paths (`--paths`).
---@field anchors?   boolean  Keep bare in-document anchors (`--anchors`).
---@field unique?    boolean  De-duplicate by target; `--dupes` turns it off (default true).
---@field recursive? boolean  Descend into subdirectories for a directory scope; `--flat` turns it off (default true).
---@field range?     boolean  A range was actually typed. False means `line1`/`line2` are nvim's cursor-line default and must be ignored.
---@field line1?     integer  First line of the typed range.
---@field line2?     integer  Last line of the typed range.

--- The subset `M.collect` takes, plus the range it applies. `M.run` builds one
--- of these out of the above.
---@class OpenNvim.Viewer.CollectOpts
---@field kind?      OpenNvim.Viewer.Filter
---@field paths?     boolean
---@field unique?    boolean
---@field recursive? boolean
---@field match?     string
---@field anchors?   boolean
---@field range?     boolean
---@field line1?     integer
---@field line2?     integer

---@class OpenNvim.Viewer.Commands
---@field urls    string|false|nil  Command listing URL targets (default "UrlView")
---@field mdlinks string|false|nil  Command listing markdown links (default "MDLinksView")
---@field all     string|false|nil  Command listing everything (default false — use `:Open viewer`)

---@class OpenNvim.Viewer.Config
---@field commands OpenNvim.Viewer.Commands  Standalone wrapper commands per filter
---@field sort      string|nil  Default sort: "none"|"file"|"kind"|"alpha" (default "none")
---@field output    string|nil  Default output: "picker"|"table"|"clipboard"|"mdlinks"|"csv" (default "picker")
---@field mdlinks_output string|nil  Sink for `out=mdlinks` (default "clipboard")
---@field open_file string|nil  Handler used when a picked link is a local file (default "split")

-- ---------------------------------------------------------------------------
-- Config
-- ---------------------------------------------------------------------------

--- The resolved configuration: `OpenNvim.Config` after the merge over
--- `config/DEFAULTS.lua`, where the fields that have a default are guaranteed.
--- `config.get()` returns this; `setup()` takes the optional-everything form
--- above. Consumers that read `cfg.default_browser` and hand it straight to a
--- function wanting a string need the difference.
---@class OpenNvim.Config.Resolved : OpenNvim.Config
---@field command             string
---@field default_filemanager string
---@field default_browser     string
---@field handlers            string[]
---@field builtin_keywords    boolean
---@field keywords            table<string, string|fun(): string|nil>
---@field custom_handlers     OpenNvim.Handler[]
---@field keymaps             OpenNvim.Keymaps

---@class OpenNvim.Config
---@field command?             string    User command name (default "Open")
---@field default_filemanager? string    Handler key for path-default (default "filemanager")
---@field default_browser?     string    Handler key for URL-default (default "browser")
---@field handlers?            string[]  Handler module keys to load
---@field builtin_keywords?    boolean   Load built-in scope keywords (default true)
---@field keywords?            table<string, string|fun(): string|nil>  Named scope aliases: keyword → path or resolver
---@field custom_handlers?     OpenNvim.Handler[]  User-defined handlers, registered alongside `handlers`
---@field keymaps?             OpenNvim.Keymaps  Optional keymaps for common invocations (default: none)
---@field filemanager?         OpenNvim.Filemanager.Config  `filemanager` handler settings
---@field office_open?         OpenNvim.OfficeOpen.Config  Auto-redirect MS Office documents to the system app on read
---@field debug?               boolean   Log every context-gather/resolve/dispatch step to :messages (default false)
---@field picker?              OpenNvim.Picker.Config  Handler-choice picker for ambiguous no-target invocations
---@field viewer?              OpenNvim.Viewer.Config  `:Open viewer` / `:UrlView` / `:MDLinksView` settings
---@field menu?                OpenNvim.Menu.Config  `open.integrations.menu` (context-menu entries) opt-out
---@field integrations?        OpenNvim.Integrations.Config  Which hosts may drive this plugin (`ui_menu`)

---@class OpenNvim.Picker.Config
---@field enabled boolean  When true, an ambiguous no-target `:Open` shows a picker (`ui.kit.select`, honoring any `vim.ui.select` override) (default false)

---Opt-out for `open.integrations.menu`. open.nvim never opens a context menu
---itself; this only gates whether `M.items()`/`M.submenu()` return entries.
---@class OpenNvim.Menu.Config
---@field enable boolean  Set false to make `open.integrations.menu` always return no entries (default true)

---@class OpenNvim.Integrations.Config
---@field ui_menu boolean  Let ui.nvim's right-click menu (`ui.menu`) compose the Open fly-out (default true)

---Redirects reads of matching extensions to the system default app via a
---BufReadCmd autocmd, so `.docx`/`.xlsx`/`.pptx` never load as garbled text.
---@class OpenNvim.OfficeOpen.Config
---@field enabled? boolean  Install the BufReadCmd redirect (default true)
---@field extensions? string[]  Bare extensions, no leading dot (default {"doc","docx","xls","xlsx","ppt","pptx","msg","oft","odt","ods","odp"})

---@class OpenNvim.Filemanager.Config
---@field reveal boolean  true (default): reveal/select a file; false: navigate to its parent dir
---@field command (string|string[])|nil  Launcher override, e.g. "thunar" or { "dolphin", "--select" }. The path is appended as the last argument and platform dispatch is skipped (default: nil)

---Optional keymaps registered by setup(). Unset keys register nothing.
---
---Accepted keys are derived from the live handler registry, not from this
---list: `open_<handler key>` works for every registered handler, including
---one added through `custom_handlers`. The fields below are the built-in
---handlers, spelled out so completion and hover have something to offer.
---A target switched off via `cfg.handlers` is rejected with a warning.
---@class OpenNvim.Keymaps
---@field open_default string|nil  lhs for `:Open` (context-aware default)
---@field open_browser string|nil  lhs for `:Open browser`
---@field open_filemanager string|nil  lhs for `:Open filemanager`
---@field open_manager string|nil  lhs for `:Open filemanager` (historical alias of open_filemanager)
---@field open_split string|nil  lhs for `:Open split`
---@field open_vsplit string|nil  lhs for `:Open vsplit`
---@field open_tab string|nil  lhs for `:Open tab`
---@field open_terminal string|nil  lhs for `:Open terminal`
---@field open_image string|nil  lhs for `:Open image`
---@field open_notepad string|nil  lhs for `:Open notepad`

return {}
