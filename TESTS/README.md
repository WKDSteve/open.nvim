# TESTS/

Headless, framework-free spec suite for open.nvim. Every spec drives a module
directly — no picker interaction, no real network, no real subprocess left
running.

```sh
bash scripts/test.sh                    # every spec
bash scripts/test.sh --file config      # only spec files whose name contains "config"
bash scripts/test.sh --json ir.json     # also write the machine-readable result
```

The runner is [testing.nvim](https://github.com/WKDSteve/testing.nvim)
(configured by `.testing.lua`: dialect `h`, i.e. the specs run on this
directory's own `harness.lua`). It prints one line per spec and exits non-zero
if any spec failed (`OPEN_TESTS_OK` on a full green run). CI
(`.github/workflows/ci.yml`) runs exactly `scripts/test.sh`.

## lib.nvim and ui.nvim

open.nvim depends on `lib.nvim` hard (notify, `usercmd.composer`,
`cross.platform`, `cross.fs.wslpath`, `cross.run`, `harvest`) and on
`ui.nvim` for its opt-in picker (`open.picker`, `ui.kit.select`) and the
`open.integrations.menu` item builders (`ui.contextmenu`). `scripts/test.sh`
resolves each of them (and testing.nvim itself) in this order and exits 1,
naming all four places, when one is missing:

1. `$LIB_NVIM_DIR` / `$UI_NVIM_DIR` / `$TESTING_NVIM_DIR`
2. `.deps/<name>` (what CI checks out)
3. a sibling checkout, `../lib.nvim` / `../ui.nvim` / `../testing.nvim`
4. the lazy.nvim-managed copy under `stdpath("data")/lazy/<name>`

CI checks out all three (see `ci.yml`), which is why this suite can
drive `open.picker.select()` and `open.integrations.menu` for real instead of
stubbing either dependency away.

## The specs

| | |
| --- | --- |
| `harvest_scope_spec.lua` | `lib.nvim.harvest.scope` resolution (buffer/range/path scopes, ignore list, binary/oversized skip, CRLF normalization) |
| `harvest_render_spec.lua` | `lib.nvim.harvest.render` output shapes (markdown table, csv, lines) |
| `viewer_linked_folder_spec.lua` | the list shows a target relative to the cwd, also when a link leads to its folder |
| `disabled_handlers_spec.lua` | a handler switched off via `handlers` is offered neither by the picker nor in the context menu; asking for it by name says that it is switched off |
| `viewer_scan_spec.lua` | `open.viewer.scan`: link extraction — bare URLs, markdown links, code-fence skipping, path resolution, anchors |
| `viewer_spec.lua` | `open.viewer`: collect/filter/sort/labels/rows/as_markdown/open(), end to end against real buffers and temp files |
| `viewer_linked_cwd_spec.lua` | `open.viewer`: a file below the working directory is listed relative to it when either of the two is written through a link to a folder; a share is not looked at |
| `usrcmds_spec.lua` | `open.bindings.usrcmds`: `:Open [target] [scope]` grammar, the `:Open viewer` kind/scope disambiguation, `:UrlView`/`:MDLinksView` wrappers, and the "viewer" reserved-key guard |
| `scheme_question_spec.lua` | an address like `ssh:` is asked about once, by lib.nvim when that asks about schemes (`is_program.asks_schemes`), else by open.nvim; also with a caller in front that has asked |
| `usrcmds_help_spec.lua` | every flag and `key=value` of `:Open viewer`, `:UrlView`, `:MDLinksView` (and the opt-in all-links wrapper) has a line in lib.nvim's option float, and so does every positional argument (the `OPEN_TARGET`/`OPEN_SCOPE`/`VIEWER_KIND`/`VIEWER_SCOPE` type texts): `composer.help.undocumented(<verb>, { args = true })` is empty |
| `features_spec.lua` | roadmap features layered on after the initial suite: `custom_handlers`, the terminal handler, keymap registration, brave/opera handlers, `filemanager.reveal`, debug mode, the picker feature end to end, the telescope integration's no-telescope guard, the context cache, `git`/`cwd` scopes, a keyword resolver returning nil, and `office_open`'s `BufReadCmd` redirect |
| `office_search_spec.lua` | `:vimgrep` and `bufload()` over Office documents start no program |
| `office_window_spec.lua` | an Office document opened beside a tree or a split leaves the window it was opened in |
| `sheets_spec.lua` | the test sheets of `sheets/*.sheet.lua`: typed commands and keys in a child editor, the programs of the system are recording stand-ins. What only a person can see is in each sheet's `manual`. `open-image-drawn` needs images.nvim and `open-msg-filetree` filetree.nvim beside this repository; without it they are a skip, also in CI |
| `name_safety_spec.lua` | a folder for the terminal and a `.msg` text file are opened under their literal name, whatever characters it has (no shell is started) |
| `path_names_spec.lua` | file names such as `a#b.html`, `100%41.html`, `$HOME.md`, `REPORT.DOCX` and targets relative to the buffer reach the launcher as the file on disk; config keywords follow `$XDG_CONFIG_HOME` |
| `foreign_spec.lua` | the context menu, the telescope preview and the list of links look at no path of a text that is on another computer (every look is recorded), whatever spells it; the choice, `:Open` and a project on such a computer do; an older lib.nvim is reported |
| `config_spec.lua` | `open.config`'s `setup()` merge: the built-in/user keyword split (which cannot go through `tbl_deep_extend` because values may be functions), `builtin_keywords=false`, nested-table merges, and that `config/DEFAULTS.lua` survives repeated `setup()` calls unmutated |
| `util_platform_spec.lua` | `open.util` (`run_detached`'s guard and delegate-failure path, `url_encode`, `find_exec`, `cmd_escape_unquoted`) and `open.platform` (cached detection, exactly one OS flag set) |
| `registry_spec.lua` | `open.registry`: every `register()` validation branch, the overwrite warning, `get`/`list_keys`/`list` sorting, `dispatch`'s unknown-target and caught-handler-error paths, and the debug-mode dispatch log |
| `keywords_spec.lua` | `open.keywords`: `builtin()`'s static vs. resolver-function entries, the platform-gated entries, and `capture()`'s subprocess memoization (success and failure), with `vim.system` stubbed throughout — no real subprocess is ever spawned |
| `context_spec.lua` | `open.context`: the full `resolve()` branch matrix (`%`/`cfile`/`path=`, the `PATH_TARGETS` split, the visual/cword/buffer_path fallback chain, the tree_path override) driven with hand-built signals tables, `default_target()`'s three branches, the netrw tree-buffer resolver against a real buffer, the neo-tree soft-dependency guard, `with_cache()`'s error-path cache reset, and a real-cursor regression pinning `gather()`'s visual-signal bug (see Bugs below) |
| `bindings_keymaps_spec.lua` | `open.bindings.keymaps`: the registry-driven `open_<key>` name space (including a handler registered after the fact), the `open_manager`/`open_default` special cases, and the unknown-name warning |
| `handlers_spec.lua` | the handlers with no coverage before this pass: `default`, `image` (with and without a fake `images.nvim`), `browser` (`to_url`'s three branches, `default_browser_cmd`/`named_browser_cmd`'s per-platform dispatch, the no-candidate-on-PATH failure, the macOS-only Safari guard), `notepad` (per-platform command, the WSL `wslpath` conversion and its failure path, the no-GUI-editor-on-Linux failure), and `nvim_internal` (split/vsplit/tab against a real temp file, the URL-rejection and nonexistent-path guards) |
| `integrations_spec.lua` | `open.integrations.urlview` (URL sanitizing, the registry dispatch, the blank-match warning, `setup()`'s opt-out and picker-detection gating) and `open.integrations.menu` (the `menu.enable` gate, the always-on "List Links Here" entry, the context-gated "Open in Browser" entry, `submenu()`) |
| `picker_spec.lua` | `open.picker.select()`'s own branches driven directly: a cancelled prompt, a choice that resolves to nothing, a real dispatch, and the `format_item` fallback for an unregistered key |
| `health_spec.lua` | `open.health`: one baseline "runs to completion" smoke check, plus a regression pinning the composer-crash bug (see Bugs below) — `health.lua` otherwise stays deliberately untested |
| `harness.lua` | shared assertions (`eq`, `ok`, `falsy`, `contains`) plus `scratch()`/`tmpdir()`/`write()` fixture helpers |
| `minimal_init.lua` | puts the plugin, testing.nvim, lib.nvim and ui.nvim on the runtimepath for isolated child runs; a missing dependency is fatal |

Adding one: write `TESTS/<name>_spec.lua` returning `function(H) ... end`
(use `H.eq`/`H.ok`/`H.falsy`/`H.contains`/`H.scratch`/`H.tmpdir`/`H.write`).
It is picked up by name (`*_spec.lua`); there is no list to maintain.

## Coverage

Every `lua/open/**/*.lua` file with real logic or branching now has a
dedicated real-assertion spec (or a section of one): the config merge, the
handler registry, `open.util`/`open.platform`, the built-in scope-keyword
table and its memoized resolvers, `open.context`'s full resolution matrix,
every handler (`default`, `browser`, `filemanager`, `notepad`,
`nvim_internal`, `terminal`, `image`), the `:Open`/`:UrlView`/`:MDLinksView`
command grammar, the optional-keymap generator, the viewer subsystem
(scan/collect/filter/sort/render), the opt-in picker, and the opt-in
integrations (`urlview`, `menu`; `telescope`'s own no-telescope guard and
extension shape).

### Deliberately left untested

- **`health.lua`** — a declarative `:checkhealth` reporter: each branch maps
  a runtime probe (an external binary on PATH, an optional plugin, the
  detected platform) straight to one `vim.health.*` call with no computed
  value to assert on. Exercising every branch would mean mocking every
  external it probes and mostly asserting "the right `vim.health.*` method
  got called," which tests the mocks more than the code — the same call this
  repo's siblings (`debugging.nvim`, `language.nvim`) made for their own
  `health.lua`. `health_spec.lua` is the one exception: a targeted regression
  for the composer-crash bug below, not a branch-by-branch audit.
- **`@types/init.lua`** — a `---@meta` type-anchor file (`return {}`); no
  runtime behavior to test.
- **`integrations/telescope.lua`'s actual picker internals** (the
  `finders`/`previewers`/`attach_mappings` wiring inside `M.picker()`) —
  telescope.nvim itself is not checked out in this repo's CI (only
  `lib.nvim` and `ui.nvim` are, per `ci.yml`), so a spec exercising the real
  finder/previewer would pass locally wherever telescope happens to be
  installed and fail in CI. `features_spec.lua` and `integrations_spec.lua`
  cover what is reachable without it: `M.picker()`'s clean no-telescope
  guard and `M.extension()`'s returned shape.

Nothing in this suite spawns a real subprocess or touches the network:
`open.util.run_detached`, `vim.system`, and `lib.nvim.cross.run.run_detached`
are stubbed at their call sites in every handler/keyword spec that would
otherwise shell out.

## Bugs found here

Two defects came out of a coverage re-audit. The first is **fixed** and its
assertion stayed on as a regression guard; the second is still pinned with a
`BUG:`-marked assertion, so the suite fails the day that behavior changes,
and the comment above it explains what "fixed" would look like:

1. **`health.lua`'s final call into `lib.nvim.bindings.usercmd.composer`**
   (`health_spec.lua`) — **fixed.** `check_lib_nvim()` already reported a
   missing composer as a `vim.health.error()`, but `M.check()` then called
   `require("lib.nvim.bindings.usercmd.composer").checkhealth("Open")`
   unconditionally at the very end, with no `pcall`. On the one machine that
   needed that error message most, the require threw right after emitting
   it, and `:checkhealth` raised instead of finishing the report. The call
   is guarded now, like every other optional dependency the same check
   probes.
2. **`context.lua`'s visual signal, `gather()`** (`context_spec.lua`) — the
   branch reads the `'<`/`'>` marks, which Neovim commits only once Visual
   mode is *left*, guarded by a check that `mode()` is *still* `"v"`/`"V"`/
   CTRL-V. Those two conditions never hold for the same selection: `:Open`
   itself only ever runs from `:'<,'>Open`, which leaves Visual mode (and
   sets the marks) *before* the command runs, so the branch is always
   skipped there; the only path where `mode()` is still `"v"` during the
   callback — a user's own Visual-mode keymap calling `open()` directly — is
   exactly the path where the current selection is not finished yet, so the
   marks still name whichever selection was last left (or nothing at all).
   In practice `signals.visual` is either `nil` or a stale, unrelated
   string, never the selection the user is actually making. Fixing it means
   reading `vim.fn.getpos("v")` (the live selection's anchor) plus the
   cursor instead of `'<`/`'>`, which this re-audit left as a pinned `BUG:`
   rather than changing quietly.
