---@module 'open.keywords'
---@brief Built-in named scope aliases for common config and system files.
---@description
--- Each entry in the returned table maps a keyword string to either a static
--- expanded path (string) or a resolver function (fun(): string|nil).
---
--- Functions are called lazily at scope-resolution time so that blocking
--- calls (vim.system, git config …) only run when actually needed.
---
--- Users can override individual entries or disable all built-ins:
---   setup({ builtin_keywords = false })
---   setup({ keywords = { zshrc = "~/dotfiles/.zshrc" } })

local M = {}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

---`name` as it may be started: on Windows its full path, so that no file of the current folder stands in for it.
---@internal
---@param name string
---@return string|nil
local function program(name)
  return require("open.util").system_program(name)
end

---Expand a `~`/env-var path via lib.nvim's cross-platform expander.
---@internal
---@param p string
---@return string
local function expand(p)
  return require("lib.nvim.cross.fs.expand_path")(p)
end

---`$XDG_CONFIG_HOME` when it is set and absolute, as its spec asks.
---@internal
---@return string|nil
local function xdg_config_home()
  local base = vim.env.XDG_CONFIG_HOME
  if base and (base:match("^/") or base:match("^%a:[/\\]")) then return base end
  return nil
end

---Path below the user's config directory: `$XDG_CONFIG_HOME`, else `~/.config`.
---@internal
---@param rel string
---@return string
local function config_path(rel)
  return (xdg_config_home() or expand("~/.config")) .. "/" .. rel
end

---Path below the roaming application data of Windows.
---@internal
---@param rel string
---@return string
local function appdata_path(rel)
  local base = vim.env.APPDATA
  if not base or base == "" then base = expand("~/AppData/Roaming") end
  return base .. "/" .. rel
end

---@internal
---Memo cache for `capture`, keyed by the joined argv.
---@type table<string, string|false>
local capture_cache = {}

---@internal
---Longest wait for one `capture` command, in ms. The editor is blocked for that
---long, so it only has to be above a slow but healthy PowerShell start.
local CAPTURE_TIMEOUT_MS = 10000

---Run a command synchronously and return trimmed stdout, or nil on failure.
---
---Stays synchronous: the resolvers below are stored as functions and called
---lazily by `:Open <keyword>`, which needs the resolved path as a return value.
---
---Memoised instead, because the answers do not change within a session and one
---of them is expensive: `resolve_pwsh_profile` starts PowerShell just to read
---`$PROFILE`, and a PowerShell start alone costs several hundred milliseconds.
---Repeat use of the same keyword is free now. `false` is cached for failures so
---a missing tool is not retried on every invocation either.
---
---A command still running after `CAPTURE_TIMEOUT_MS` is killed and reported.
---Its output is dropped and the second value is true, so that the caller does
---not fall back to a guess. A timeout is not cached: the next use tries again.
---@internal
---@param argv string[]
---@return string|nil out
---@return boolean|nil timed_out
local function capture(argv)
  if not vim.system then return nil end

  local key = table.concat(argv, "\31")
  local hit = capture_cache[key]
  if hit ~= nil then return hit or nil end

  local res = vim.system(argv, { text = true }):wait(CAPTURE_TIMEOUT_MS)
  -- wait() kills at the limit and sets code 124; there is no result at all when
  -- the killed command left a process behind that still holds its pipes
  if not res or res.code == 124 then
    require("lib.nvim.notify").create("[open]").warn(
      ("no answer from `%s` within %d s, nothing opened"):format(
        table.concat(argv, " "),
        CAPTURE_TIMEOUT_MS / 1000
      )
    )
    return nil, true
  end
  -- a killed process reports code 0 and a signal
  if res.code ~= 0 or (res.signal or 0) ~= 0 then
    capture_cache[key] = false
    return nil
  end
  local trimmed = (res.stdout or ""):gsub("\n", ""):gsub("\r", "")
  local out = trimmed ~= "" and trimmed or nil
  capture_cache[key] = out or false
  return out
end

---Return the first path in `candidates` that exists on disk, else last entry.
---@internal
---@param candidates string[]
---@return string
local function first_existing(candidates)
  for _, p in ipairs(candidates) do
    if vim.uv.fs_stat(p) then return p end
  end
  return candidates[#candidates]
end

-- ---------------------------------------------------------------------------
-- Dynamic resolvers
-- ---------------------------------------------------------------------------

---Prints `$PROFILE` as UTF-8, byte for byte. `[Console]::Write` would send it in the code page of the console, where
---the `ü` of a user's folder is one byte that is no UTF-8; setting the console to UTF-8 would change the terminal's
---code page, too.
local PRINT_PROFILE = "$b = [Text.Encoding]::UTF8.GetBytes([string]$PROFILE); "
  .. "$out = [Console]::OpenStandardOutput(); $out.Write($b, 0, $b.Length); $out.Flush()"

---Resolve PowerShell's `$PROFILE` path, if pwsh/powershell is on PATH.
---@internal
---@return string|nil
local function resolve_pwsh_profile()
  local exe = vim.fn.executable("pwsh") == 1 and program("pwsh")
    or (vim.fn.executable("powershell") == 1 and program("powershell"))
    or nil
  if not exe then return nil end
  return (capture({ exe, "-NoProfile", "-Command", PRINT_PROFILE }))
end

---Resolve `init.lua` or `init.vim`, whichever exists for this platform.
---@internal
---@return string|nil
local function resolve_nvim_init()
  -- stdpath: honours $XDG_CONFIG_HOME and $NVIM_APPNAME
  local base = vim.fn.stdpath("config")
  return first_existing({ base .. "/init.lua", base .. "/init.vim" })
end

---Resolve tmux's config path (XDG location preferred over `~/.tmux.conf`).
---@internal
---@return string|nil
local function resolve_tmux_conf()
  return first_existing({
    config_path("tmux/tmux.conf"),
    expand("~/.tmux.conf"),
  })
end

---Resolve WezTerm's config path.
---@internal
---@return string|nil
local function resolve_wezterm_conf()
  return first_existing({
    config_path("wezterm/wezterm.lua"),
    expand("~/.wezterm.lua"),
  })
end

---Resolve Alacritty's config path (`.toml` preferred, `.yml` fallback).
---On Windows it reads below `%APPDATA%` alone.
---@internal
---@return string|nil
local function resolve_alacritty_conf()
  if require("open.platform").get().is_win then
    local toml = appdata_path("alacritty/alacritty.toml")
    -- the XDG places last, for a file that was written there before; `toml` once more: with none there, it is the one
    -- to write
    return first_existing({
      toml,
      appdata_path("alacritty/alacritty.yml"),
      config_path("alacritty/alacritty.toml"),
      config_path("alacritty/alacritty.yml"),
      toml,
    })
  end
  return first_existing({
    config_path("alacritty/alacritty.toml"),
    config_path("alacritty/alacritty.yml"),
    expand("~/.alacritty.toml"),
    expand("~/.alacritty.yml"),
  })
end

---Resolve the global gitignore path from git config or common fallbacks.
---@internal
---@return string|nil
local function resolve_gitignore_global()
  local git = program("git")
  local from_cfg, timed_out
  if git then
    from_cfg, timed_out = capture({ git, "config", "--global", "core.excludesFile" })
  end
  if timed_out then return nil end
  return from_cfg
    or first_existing({
      config_path("git/ignore"),
      expand("~/.gitignore_global"),
      expand("~/.gitignore"),
    })
end

---Resolve the git commit-message template path from git config or default.
---@internal
---@return string|nil
local function resolve_gitmessage()
  local git = program("git")
  local from_cfg, timed_out
  if git then
    from_cfg, timed_out = capture({ git, "config", "--global", "commit.template" })
  end
  if timed_out then return nil end
  return from_cfg or expand("~/.gitmessage")
end

---Resolve pip's config path for the current platform.
---@internal
---@return string
local function resolve_pip_conf()
  local platform = require("open.platform").get()
  if platform.is_win then
    -- vim.env.APPDATA, not vim.fn.getenv("APPDATA"): getenv() returns
    -- vim.NIL (userdata) for an unset variable, not Lua nil, so `or ""`
    -- never fires and the concatenation below throws.
    local appdata = vim.env.APPDATA or ""
    return appdata .. "\\pip\\pip.ini"
  end
  return config_path("pip/pip.conf")
end

---Resolve the hosts file path for the current platform.
---@internal
---@return string
local function resolve_hosts()
  local platform = require("open.platform").get()
  if platform.is_win then return "C:\\Windows\\System32\\drivers\\etc\\hosts" end
  return "/etc/hosts"
end

---Resolve Docker's `config.json` path.
---@internal
---@return string
local function resolve_docker_config()
  return expand("~/.docker/config.json")
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

---Return the built-in keyword table for the current platform.
---@return table<string, string|fun(): string|nil>
function M.builtin()
  local platform = require("open.platform").get()

  ---@type table<string, string|fun(): string|nil>
  local kw = {}

  -- ── Shell profiles ────────────────────────────────────────────────────────
  kw.pwsh_profile = resolve_pwsh_profile -- PowerShell $PROFILE (all platforms)
  kw.zshrc = expand("~/.zshrc")
  kw.zprofile = expand("~/.zprofile")
  kw.bashrc = expand("~/.bashrc")
  kw.bash_profile = expand("~/.bash_profile")
  kw.profile = expand("~/.profile") -- POSIX sh / many Linux distros
  kw.fish_config = config_path("fish/config.fish")
  -- on Windows nushell reads below `%APPDATA%`, unless `$XDG_CONFIG_HOME` says otherwise
  -- A file at the other of the two places is still found.
  local nushell = config_path("nushell/config.nu")
  if platform.is_win and not xdg_config_home() then
    local roaming = appdata_path("nushell/config.nu")
    nushell = first_existing({ roaming, nushell, roaming })
  end
  kw.nushell_config = nushell

  -- ── Editor / IDE ──────────────────────────────────────────────────────────
  kw.nvim_init = resolve_nvim_init -- init.lua or init.vim
  kw.vimrc = expand("~/.vimrc")

  -- ── Terminal emulators & multiplexers ─────────────────────────────────────
  kw.tmux_conf = resolve_tmux_conf -- ~/.config/tmux/tmux.conf or ~/.tmux.conf
  kw.wezterm_conf = resolve_wezterm_conf -- ~/.config/wezterm/wezterm.lua or ~/.wezterm.lua
  kw.kitty_conf = config_path("kitty/kitty.conf")
  kw.alacritty_conf = resolve_alacritty_conf -- .toml preferred, .yml fallback
  kw.starship_conf = expand("~/.config/starship.toml")

  -- ── Git ───────────────────────────────────────────────────────────────────
  kw.gitconfig = expand("~/.gitconfig")
  kw.gitignore_global = resolve_gitignore_global -- from git config or common fallbacks
  kw.gitmessage = resolve_gitmessage -- from git config or ~/.gitmessage

  -- ── SSH ───────────────────────────────────────────────────────────────────
  kw.ssh_config = expand("~/.ssh/config")
  kw.ssh_known_hosts = expand("~/.ssh/known_hosts")
  kw.ssh_authorized_keys = expand("~/.ssh/authorized_keys")

  -- ── Package managers & runtimes ───────────────────────────────────────────
  kw.npmrc = expand("~/.npmrc")
  kw.yarnrc = expand("~/.yarnrc.yml")
  kw.cargo_config = expand("~/.cargo/config.toml")
  kw.pip_conf = resolve_pip_conf -- platform path
  kw.gemrc = expand("~/.gemrc")
  kw.curlrc = expand("~/.curlrc")

  -- ── System / misc ─────────────────────────────────────────────────────────
  kw.inputrc = expand("~/.inputrc") -- Readline config
  kw.hosts = resolve_hosts -- /etc/hosts or Windows equivalent
  kw.docker_config = resolve_docker_config -- ~/.docker/config.json

  -- Platform-specific --------------------------------------------------------
  if platform.is_wsl then
    kw.wsl_conf = "/etc/wsl.conf" -- WSL Linux-side settings
  end
  if platform.is_win then
    kw.wslconfig = expand("~/.wslconfig") -- WSL2 global settings (Windows side)
  end

  return kw
end

return M
