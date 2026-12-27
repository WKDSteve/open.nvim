---@module 'open.handlers.browser'
---@brief Handlers that open a URL or text in various browsers.
---@description
--- Registered handlers: browser, chrome, chromium, firefox, edge, brave,
--- opera, safari.
--- Non-URL text is treated as a Google search query automatically, except the
--- name of a file that is not on disk (a path is not sent to a search engine),
--- an address of any scheme, and a text that holds one with a user name.
--- Local file paths are opened with the file:// scheme.

local notify = require("lib.nvim.notify").create("[open.browser]")
local platform = require("open.platform")
local util = require("open.util")

local M = {}

local SEARCH_BASE = "https://www.google.com/search?q="

---`ctx` as a URL context when its text is an address the context did not take for one (`mailto:`, `ssh://`, …).
---A search would send the whole of it, a password included, to the search engine.
---@internal
---@param ctx OpenNvim.Context
---@return OpenNvim.Context
local function as_link(ctx)
  if ctx.is_url or ctx.is_path or ctx.names_file then return ctx end
  local text = vim.trim(ctx.text)
  if not util.is_link(text) then return ctx end
  return vim.tbl_extend("force", ctx, { text = text, is_url = true })
end

---Normalise context text to a URL.
---@internal
---@param ctx OpenNvim.Context
---@return string|nil url nil (after a message) for a file that is not on disk and for a text with a password in it
local function to_url(ctx)
  local text = ctx.text

  if ctx.is_url then return text:lower():match("^www%.") and ("https://" .. text) or text end

  -- from_fname: `#`, `?` and `%41` in a file name are not URL syntax
  if ctx.is_path then return require("lib.nvim.uri").from_fname(util.target_path(ctx)) end

  if ctx.names_file then
    notify.warn((ctx.is_buffer and "file is not saved: " or "no such file: ") .. util.redact(text))
    return nil
  end

  -- `KEY=postgres://user:secret@host`: not an address by itself, and nothing to send to a search engine
  if util.redact(text) ~= text then
    notify.warn("not searched: the text holds an address with a user name or password")
    return nil
  end

  return SEARCH_BASE .. util.url_encode(text)
end

---Build the command vector for the system default browser.
---@internal
---@param url  string
---@param plat OpenNvim.Platform
---@return string[]|nil cmd
---@return string|nil err
local function default_browser_cmd(url, plat)
  -- the protocol handler reads no escaped quote: it would end the argument there
  url = url:gsub('"', "%%22")
  -- The protocol handler, as lib.nvim's open_default does: no cmd.exe re-tokenizing in between, and not
  -- explorer.exe, which takes a URL with `?`, `&` or `%xx` for a folder and opens Documents instead.
  local handler = { "rundll32.exe", "url.dll,FileProtocolHandler", url }
  if plat.is_win then
    handler[1] = util.system_program(handler[1])
    if not handler[1] then return nil, "rundll32.exe not found" end
    return handler
  elseif plat.is_wsl then
    -- not wslview: it puts the URL into the text of a PowerShell command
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
---@param win_token        string|string[]  the Windows name, or names in the order they are looked for
---@return string[]|nil cmd
---@return string|nil err
---@return boolean|nil unsure  the browser was not found: what `start` makes of its name is up to the system
local function named_browser_cmd(url, plat, linux_candidates, mac_app, win_token)
  local tokens = win_token
  if type(tokens) == "string" then tokens = { tokens } end

  ---`cmd.exe /C start <name>`, for a browser that is not found. `start` knows the last of the names.
  local function start()
    local name = tokens[#tokens]
    local planted = util.in_current_folder(name)
    if planted then
      return nil, "not started: `start` would run " .. planted .. " of the current folder"
    end
    local cmd = "cmd.exe" ---@type string|nil
    if plat.is_win then
      cmd = util.system_program("cmd.exe")
      if not cmd then return nil, "cmd.exe not found" end
    end
    return { cmd, "/C", "start", name, util.cmd_escape_unquoted(url) }, nil, true
  end

  if plat.is_win then
    -- Launch the resolved exe directly: the URL stays one argv element, with
    -- no cmd.exe tokenizing `&` or expanding `%VAR%` in it. Only when the
    -- browser cannot be located is `cmd.exe /C start <token>` used (the URL
    -- shielded by util.cmd_escape_unquoted).
    for _, token in ipairs(tokens) do
      local exe = util.find_windows_browser(token)
      if exe then return { exe, url }, nil end
    end
    return start()
  elseif plat.is_wsl then
    local exec = util.find_exec(linux_candidates)
    if exec then return { exec, url }, nil end
    return start()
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

---Call `open`, after the questions about a `file:` address. A search and a file the user has are not asked about.
---@internal
---@param ctx OpenNvim.Context
---@param open fun(): boolean
---@param computer_only boolean
---@return boolean|nil
local function ask_address(ctx, open, computer_only)
  if not ctx.is_url then return open() end
  return util.ask(ctx, open, computer_only)
end

---Build a handler for one named browser.
---@internal
---@param key string
---@param desc string
---@param linux_candidates string[]
---@param mac_app string
---@param win_token string|string[]
---@return OpenNvim.Handler
local function make_named_handler(key, desc, linux_candidates, mac_app, win_token)
  return {
    key = key,
    desc = desc,
    run = function(ctx)
      ctx = as_link(ctx)
      local url = to_url(ctx)
      if not url then return false end
      local plat = platform.get()
      local cmd, err, unsure = named_browser_cmd(url, plat, linux_candidates, mac_app, win_token)
      if not cmd then
        notify.error("[" .. key .. "] " .. (err or "unknown error"))
        return false
      end
      return ask_address(ctx, function()
        local ok, run_err = util.run_detached(cmd, key)
        if ok then
          notify.info("[" .. key .. "] " .. util.redact(url))
        else
          notify.error(util.redact(run_err or ("[" .. key .. "] could not launch the browser")))
        end
        return ok
      end, not unsure)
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
      ctx = as_link(ctx)
      local url = to_url(ctx)
      if not url then return false end
      local function start()
        local plat = platform.get()
        local cmd, why = default_browser_cmd(url, plat)
        if not cmd then
          notify.error(why or "could not launch the default browser")
          return false
        end
        local ok, err = util.run_detached(cmd, "browser")
        if ok then
          notify.info(util.redact(url))
        else
          notify.error(util.redact(err or "could not launch the default browser"))
        end
        return ok
      end
      -- a search is not asked about: what is opened is the search address, not the text
      if not ctx.is_url and not ctx.path then return start() end
      -- a file goes to the system's handler too, not to a program that is sure to be a browser
      return util.ask(ctx, start)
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
      { "chromium", "chrome" }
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
      ctx = as_link(ctx)
      local url = to_url(ctx)
      if not url then return false end
      return ask_address(ctx, function()
        local ok, err = util.run_detached({ "open", "-a", "Safari", url }, "safari")
        if ok then
          notify.info(util.redact(url))
        else
          notify.error(err or "could not launch Safari")
        end
        return ok
      end, true)
    end,
  })
end

return M
