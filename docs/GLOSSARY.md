# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in open.nvim and where to read
more. How to use the commands is in [commands.md](commands.md).

- [Terms of this plugin](#terms-of-this-plugin)
- [Concepts and architecture](#concepts-and-architecture)
- [Neovim](#neovim)
- [Platforms and tools](#platforms-and-tools)

## Terms of this plugin

| Term | Meaning here | More |
| --- | --- | --- |
| **Target** | The first argument of `:Open`: where something is opened (`browser`, `split`, `terminal`, ...). It names a handler. Not to be confused with a link's target in the viewer. | [commands.md](commands.md#commands) |
| **Scope** | The second argument of `:Open`: what is opened (`%`, `cfile`, `cwd`, `git`, `path=...`, a keyword, or any other text used as it is). For the viewer it means where to look for links. | [commands.md](commands.md#scope-2nd-argument) |
| **Handler** | The code behind one target. Which handler modules load is the `handlers` option. | [HANDLERS.md](FEATURES/HANDLERS.md) |
| **Custom handler** | Your own handler (`key`, `desc`, `run`), given in `custom_handlers`; the same key replaces a built-in one. | [configuration.md](configuration.md#custom_handlers) |
| **Keyword** | A named scope for a file you open often, such as `zshrc` or `gitconfig`; your own go into `keywords`. | [keywords.md](keywords.md) |
| **Git root** | What the scope `git` opens: the nearest directory, from the working directory upwards, that contains `.git`. Outside a repository there is nothing to open. | [CORE.md](FEATURES/CORE.md#scope-tokens-including-the-git-scope) |
| **Default** | Two things: `:Open` without a target picks the handler from the context; `:Open default` hands the target to the system's default application. | [HANDLERS.md](FEATURES/HANDLERS.md#system-default-app-handler) |
| **Reveal** | The file manager opens the parent folder with the file selected (`filemanager.reveal`, on by default). | [configuration.md](configuration.md#filemanager) |
| **Named browser** | A target for one browser (`chrome`, `firefox`, `edge`, ...) instead of the system default browser. | [HANDLERS.md](FEATURES/HANDLERS.md#browser-handlers) |
| **Notepad / editor** | Writes the *text* of the target to a temp file and opens that in the platform's GUI editor. `editor` is an alias. | [HANDLERS.md](FEATURES/HANDLERS.md#notepad--scratch-text-editor) |
| **Office redirect** | Reading an office document (`.docx`, `.xlsx`, ...) opens it in the system application instead of showing binary text. `.msg` and `.oft` only when the file really is an Outlook file. | [HANDLERS.md](FEATURES/HANDLERS.md#office-document-auto-redirect) |
| **Viewer** | `:Open viewer`, `:UrlView`, `:MDLinksView`: list the links found in a scope, then open or export them. | [VIEWER.md](FEATURES/VIEWER.md) |
| **Kind** | What the viewer keeps: `all`, `urls` (the link points to a URL), `mdlinks` (written as a markdown link), `files`, `paths` (bare paths, needs `--paths`). | [commands.md](commands.md#kind-1st-argument-of-open-viewer) |
| **Output** (`out=`) | Where the viewer's list goes: picker, table, CSV, markdown links, clipboard, message area or a file. | [commands.md](commands.md#outputs) |

## Concepts and architecture

| Term | Meaning here | More |
| --- | --- | --- |
| **Context-aware** | Without a target, `:Open` looks at where the cursor is: a node in a file tree, a URL or a path. | [CORE.md](FEATURES/CORE.md#context-aware-dispatch) |
| **Dispatch** | Passing the request to the handler of the chosen target. An unknown one reports the available names. | [CORE.md](FEATURES/CORE.md) |
| **Handler picker** | With `picker.enabled = true`, a choice list appears when more than one handler fits the context. Off by default. | [configuration.md](configuration.md#picker) |
| **Soft dependency** | Used when present, skipped or replaced otherwise (images.nvim, ui.nvim); lib.nvim is required. | [installation.md](installation.md#requirements) |

## Neovim

| Term | Meaning here | More |
| --- | --- | --- |
| **`<cfile>` / `<cWORD>`** | The file name, and the run of non-blank characters, under the cursor. Both are read to find out what to open. | [`:help <cfile>`](https://neovim.io/doc/user/cmdline/#%3Ccfile%3E) |
| **Tree buffer** | A file explorer window (netrw, neo-tree, nvim-tree, oil, filetree.nvim's tree); `:Open` takes the node under the cursor. | [CORE.md](FEATURES/CORE.md#context-aware-dispatch) |
| **`BufReadCmd`** | Neovim's read hook, which the office redirect uses; so it applies however the file is opened. | [`:help BufReadCmd`](https://neovim.io/doc/user/autocmd/#BufReadCmd) |
| **Health check** | `:checkhealth open`: platform, available tools, registered handlers and ignored options. | [health-check.md](health-check.md) |

## Platforms and tools

| Term | Meaning here | More |
| --- | --- | --- |
| **WSL** | Windows Subsystem for Linux, detected as its own platform; where needed, paths are converted to Windows paths. | [HANDLERS.md](FEATURES/HANDLERS.md) |
| **wslview** | Optional tool that hands URLs from WSL to the Windows browser intact. | [installation.md](installation.md#requirements) |
| **`xdg-open`** | The Linux "open with the default application" command; it is not used to reveal a file. | [HANDLERS.md](FEATURES/HANDLERS.md#file-manager-reveal) |
| **lib.nvim** | Shared base of the plugins of this family; required, the commands are built on it. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Optional; chooser windows and context-menu entries. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **images.nvim** | Optional; `:Open image` draws the image in the terminal, without it the system viewer opens. | [images.nvim](https://github.com/WKDSteve/images.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
