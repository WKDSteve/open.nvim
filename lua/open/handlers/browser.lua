---@module 'open.handlers.browser'
---@brief Handlers that open a URL or text in various browsers.
---@description
--- Registered handlers: browser, chrome, chromium, firefox, edge, brave,
--- opera, safari.
--- Non-URL text is treated as a Google search query automatically, except the
--- name of a file that is not on disk: a path is not sent to a search engine.
--- Local file paths are opened with the file:// scheme.

local notify = require("lib.nvim.notify").create("[open.browser]")
local platform = require("open.platform")
local util = require("open.util")

local M = {}

local SEARCH_BASE = "https://www.google.com/search?q="

---Normalise context text to a URL.
---@internal
---@param ctx OpenNvim.Context
---@return string|nil url nil (after a message) for a file that is not on disk
local function to_url(ctx)
  local text = ctx.text

  if ctx.is_url then return text:lower():match("^www%.") and ("https://" .. text) or text end

  -- uri_from_fname: `#`, `?` and `%41` in a file name are not URL syntax
  if ctx.is_path then return vim.uri_from_fname(util.target_path(ctx)) end

  if ctx.names_file then
    notify.warn((ctx.is_buffer and "file is not saved: " or "no such file: ") .. text)
    return nil
  end

  return SEARCH_BASE .. util.url_encode(text)
end

-- File types the system opener runs instead of showing.
local PROGRAMS = {}
for ext in
  ("app appref-ms application bat cmd com command cpl desktop exe gadget hta inf jar js jse lnk msc msi msp pif ps1 reg scf scr sct url vb vbe vbs workflow ws wsc wsf wsh"):gmatch(
    "%S+"
  )
do
  PROGRAMS[ext] = true
end

---Whether `url` is a `file://` link to a program. The protocol handler of Windows starts such a file, so a link in the
---text of a buffer would run what it names.
---@internal
---@param url string
---@return boolean
local function names_program(url)
  if not url:lower():match("^file:") then return false end
  -- with and without what follows a `#` or `?`: either can also be part of the file name
  for _, part in ipairs({ url, (url:gsub("[?#].*$", "")) }) do
    -- Windows ignores dots and spaces at the end of a name
    local path = vim.uri_decode(part):gsub("[%. ]+$", "")
    local ext = path:match("%.([^%./\\]+)$")
    if ext and PROGRAMS[ext:lower()] then return true end
  end
  return false
end

---Build the command vector for the system default browser.
---@internal
---@param url  string
---@param plat OpenNvim.Platform
---@return string[]
local function default_browser_cmd(url, plat)
  -- The protocol handler, as lib.nvim's open_default does: no cmd.exe re-tokenizing in between, and not
  -- explorer.exe, which takes a URL with `?`, `&` or `%xx` for a folder and opens Documents instead.
  local handler = { "rundll32.exe", "url.dll,FileProtocolHandler", url }
  if plat.is_win then
    return handler
  elseif plat.is_wsl then
    if vim.fn.executable("wslview") == 1 then return { "wslview", url } end
    if vim.fn.executable("rundll32.exe") == 1 then return handler end
    return { "cmd.exe", "/C", "start", '""', util.cmd_escape_unquoted(url) }
  elseif plat.is_mac then
    return { "open", url }
  else
    return { "xdg-open", url }
  end
end

---Build the command vector for a specific browser.
---@internal
---@param url              string
---@param plat             OpenNvim.Platform
---@param linux_candidates string[]
---@param mac_app          string
---@param win_token        string
---@return string[]|nil, string|nil
local function named_browser_cmd(url, plat, linux_candidates, mac_app, win_token)
  if plat.is_win then
    -- Launch the resolved exe directly: the URL stays one argv element, with
    -- no cmd.exe tokenizing `&` or expanding `%VAR%` in it. Only when the
    -- browser cannot be located is `cmd.exe /C start <token>` used (the URL
    -- shielded by util.cmd_escape_unquoted).
    local exe = util.find_windows_browser(win_token)
    if exe then return { exe, url }, nil end
    return { "cmd.exe", "/C", "start", win_token, util.cmd_escape_unquoted(url) }, nil
  elseif plat.is_wsl then
    local exec = util.find_exec(linux_candidates)
    if exec then return { exec, url }, nil end
    return { "cmd.exe", "/C", "start", win_token, util.cmd_escape_unquoted(url) }, nil
  elseif plat.is_mac then
    return { "open", "-a", mac_app, url }, nil
  else
    local exec = util.find_exec(linux_candidates)
    if not exec then
      return nil, "None of the candidates found on PATH: " .. table.concat(linux_candidates, ", ")
    end
    return { exec, url }, nil
  end
end

---Build a handler for one named browser.
---@internal
---@param key string
---@param desc string
---@param linux_candidates string[]
---@param mac_app string
---@param win_token string
---@return OpenNvim.Handler
local function make_named_handler(key, desc, linux_candidates, mac_app, win_token)
  return {
    key = key,
    desc = desc,
    run = function(ctx)
      local url = to_url(ctx)
      if not url then return false end
      local plat = platform.get()
      local cmd, err = named_browser_cmd(url, plat, linux_candidates, mac_app, win_token)
      if not cmd then
        notify.error("[" .. key .. "] " .. (err or "unknown error"))
        return false
      end
      local ok, run_err = util.run_detached(cmd, key)
      if ok then
        notify.info("[" .. key .. "] " .. url)
      else
        notify.error(run_err or ("[" .. key .. "] could not launch the browser"))
      end
      return ok
    end,
  }
end

---@param register_fn fun(h: OpenNvim.Handler): boolean
function M.register_all(register_fn)
  -- System default -------------------------------------------------------
  register_fn({
    key = "browser",
    desc = "Open in the system default browser (plain text → Google search)",
    run = function(ctx)
      local url = to_url(ctx)
      if not url then return false end
      if ctx.is_url and names_program(url) then
        notify.warn("not opened, the link names a program: " .. url)
        return false
      end
      local plat = platform.get()
      local cmd = default_browser_cmd(url, plat)
      local ok, err = util.run_detached(cmd, "browser")
      if ok then
        notify.info(url)
      else
        notify.error(err or "could not launch the default browser")
      end
      return ok
    end,
  })

  -- Named browsers -------------------------------------------------------
  register_fn(
    make_named_handler(
      "chrome",
      "Open in Google Chrome",
      { "google-chrome", "google-chrome-stable", "chromium", "chromium-browser" },
      "Google Chrome",
      "chrome"
    )
  )

  register_fn(
    make_named_handler(
      "chromium",
      "Open in Chromium",
      { "chromium", "chromium-browser", "google-chrome" },
      "Chromium",
      "chrome"
    )
  )

  register_fn(
    make_named_handler(
      "firefox",
      "Open in Mozilla Firefox",
      { "firefox", "firefox-esr" },
      "Firefox",
      "firefox"
    )
  )

  register_fn(
    make_named_handler(
      "edge",
      "Open in Microsoft Edge",
      { "microsoft-edge", "microsoft-edge-stable", "microsoft-edge-dev" },
      "Microsoft Edge",
      "msedge"
    )
  )

  register_fn(
    make_named_handler(
      "brave",
      "Open in Brave",
      { "brave-browser", "brave" },
      "Brave Browser",
      "brave"
    )
  )

  register_fn(make_named_handler("opera", "Open in Opera", { "opera" }, "Opera", "opera"))

  -- Safari (macOS only) --------------------------------------------------
  register_fn({
    key = "safari",
    desc = "Open in Safari (macOS only)",
    run = function(ctx)
      if not platform.get().is_mac then
        notify.warn("Safari is only available on macOS")
        return false
      end
      local url = to_url(ctx)
      if not url then return false end
      local ok, err = util.run_detached({ "open", "-a", "Safari", url }, "safari")
      if ok then
        notify.info(url)
      else
        notify.error(err or "could not launch Safari")
      end
      return ok
    end,
  })
end

return M
