---@diagnostic disable: duplicate-set-field
-- TESTS/file_url_program_spec.lua — a `file:` address of a program or of another computer opens only after a yes. A
-- browser that is started itself shows the file and runs nothing: there only the computer is asked about, but both where
-- the system decides who gets the address. Nothing is started: jobstart, vim.system and the dialog are replaced.

return function(H)
  require("open").setup({})
  local open, platform = require("open"), require("open.platform")
  local registry, util = require("open.registry"), require("open.util")
  local uri = require("lib.nvim.uri")
  if type(uri.as_file) ~= "function" then
    print("n/a  this lib.nvim does not ask about a file: address")
    return
  end

  local is_wsl, is_windows = "lib.nvim.cross.platform.is_wsl", "lib.nvim.cross.platform.is_windows"
  local real = {
    dialog = package.loaded["lib.nvim.ui.dialog"],
    images = package.loaded["images"],
    default = package.loaded["lib.nvim.cross.open_default"],
    ask = package.loaded["lib.nvim.fs.open.ask_program"],
    wsl = package.loaded[is_wsl],
    windows = package.loaded[is_windows],
    as_file = uri.as_file,
    uis = vim.api.nvim_list_uis,
    notify = vim.notify,
    get = platform.get,
    find = util.find_windows_browser,
    find_exec = util.find_exec,
  }
  local system, questions, answers, opened, said, uis, browser
  local function on(name)
    system = name
    platform.get = function()
      return { is_win = name == "windows", is_wsl = name == "wsl", is_mac = name == "mac" }
    end
  end
  package.loaded[is_wsl] = function()
    return system == "wsl"
  end
  package.loaded[is_windows] = function()
    return system == "windows"
  end
  package.loaded["lib.nvim.ui.dialog"] = {
    yesno = function(question, _, cb, opts)
      H.eq(opts.unprompted, true, "keys typed before do not count, and it starts on No")
      questions[#questions + 1] = question:find("another computer", 1, true) and "computer"
        or question:find("not clear", 1, true) and "unclear"
        or "program"
      local answer = table.remove(answers, 1)
      cb(answer ~= false)
    end,
  }
  package.loaded["lib.nvim.cross.open_default"] = function(target)
    opened[#opened + 1] = target
    return true
  end
  package.loaded["images"] = nil
  vim.api.nvim_list_uis = function()
    return uis
  end
  vim.notify = function(message)
    said[#said + 1] = message
  end
  util.find_windows_browser = function()
    return browser
  end
  util.find_exec = function()
    return browser
  end

  local ok, err = pcall(H.no_launch, function(seen)
    ---@param key string
    ---@param text string
    ---@param replies? boolean[]  yes where there is none
    ---@param more? table
    ---@return string questions
    ---@return integer started
    local function run(key, text, replies, more)
      questions, answers, opened, said = {}, replies or {}, {}, {}
      local before = #seen
      registry.dispatch(
        key,
        vim.tbl_extend("force", { text = text, is_url = true, is_path = false }, more or {})
      )
      return table.concat(questions, " "), #seen - before + #opened
    end
    ---@param want string
    ---@param key string
    ---@param text string
    ---@param more? table
    local function asks(want, key, text, more)
      local what = ("%s, %s: %s"):format(system, key, text)
      local got, started = run(key, text, nil, more)
      H.eq(got, want, what)
      H.eq(started, 1, what .. ": opened once after a yes")
      if want ~= "" then
        got, started = run(key, text, { false }, more)
        H.eq(got, want:match("^%S+"), what .. ": no")
        H.eq(started, 0, what .. ": nothing is opened after a no")
      end
    end

    uis, browser = { {} }, "browser-stand-in"
    -- a lib.nvim without `computer_only` asks a named browser both
    questions, answers = {}, { false }
    require("lib.nvim.fs.open.ask_program")("file:///none/a.exe", function()
      return true
    end, nil, { computer_only = true })
    local computer_only = #questions == 0
    local system_opener = { "browser", "default", "image" }

    on("windows")
    for _, key in ipairs(system_opener) do
      for _, url in ipairs({
        "file:///C:/none/a.exe",
        "FILE:///C:/none/a.BAT",
        "file:///C:/none/a%2Ejs",
        "file:///C:/none/a.exe.",
        "file:///C:/none/a.exe%20",
        "file:///C:/none/a.cmd?x=1#y",
        "file:///C:/none/a#b.exe",
        "file://localhost/C:/none/a.exe",
      }) do
        asks("program", key, url)
      end
      for _, url in ipairs({
        "file://far/s/a.html",
        "file:////far/s/a.html",
        "file:///%2F%2Ffar/s/a.html",
        "file:%2F%2Ffar/s/a.html",
      }) do
        asks("computer", key, url)
      end
      asks("computer program", key, "file://far/s/a.lnk")
      for _, url in ipairs({
        "file:///C:/none/a.html",
        "file:///C:/none/a.exe.html",
        "file:///C:/none/",
        "https://example.com/a.exe",
        "https://example.com",
      }) do
        asks("", key, url)
      end
    end

    -- a yes that a caller already has is not asked for again
    asks("", "default", "file://far/s/a.html", { host_asked = true })
    asks("program", "default", "file://far/s/a.exe", { host_asked = true })
    for _, opts in ipairs({ { host_asked = true }, {} }) do
      questions, answers, opened = {}, {}, {}
      open.open("default", "file://far/s/a.html", opts)
      H.eq(#questions, opts.host_asked and 0 or 1, "open.open passes it on")
      H.eq(#opened, 1)
      questions, opened = {}, {}
      local kit = package.loaded["ui.kit"]
      package.loaded["ui.kit"] = {
        select = function(menu)
          menu.on_select("default")
        end,
      }
      local signals = require("open.context").gather()
      local picked, why =
        pcall(require("open.picker").select, { "default" }, "file://far/s/a.html", signals, opts)
      package.loaded["ui.kit"] = kit
      if not picked then error(why, 0) end
      H.eq(#questions, opts.host_asked and 0 or 1, "so does the picker")
      H.eq(#opened, 1)
    end

    for _, name in ipairs({ "windows", "wsl", "linux", "mac" }) do
      on(name)
      browser = "browser-stand-in"
      local named = { "firefox", "chrome", "chromium", "edge", "brave", "opera" }
      if name == "mac" then named[#named + 1] = "safari" end
      for _, key in ipairs(named) do
        asks("computer", key, "file://far/s/a.html")
        asks("", key, "file:///none/a.html")
        if computer_only then
          asks("computer", key, "file://far/s/a.exe")
          asks("", key, "file:///none/a.exe")
        end
      end
      for _, key in ipairs(system_opener) do
        asks("computer", key, "file://far/s/a.html")
        asks("computer program", key, "file://far/s/a.exe")
        asks("program", key, "file:///none/a.exe")
        asks("", key, "file:///none/a.html")
      end
    end

    -- the browser is not there: `start` decides who gets the address
    browser = nil
    for _, name in ipairs({ "windows", "wsl" }) do
      on(name)
      asks("computer program", "firefox", "file://far/s/a.exe")
      asks("program", "firefox", "file:///C:/none/a.exe")
      asks("", "firefox", "file:///C:/none/a.html")
    end
    on("linux")
    local got, started = run("firefox", "file://far/s/a.html")
    H.eq(got .. started, "0", "no browser, no question")

    -- images.nvim reads the file: not before the answer
    on("windows")
    local drawn = 0
    package.loaded["images"] = {
      show = function()
        drawn = drawn + 1
        return true
      end,
    }
    H.eq(run("image", "file://far/s/a.png", { false }), "computer")
    H.eq(drawn, 0, "not drawn after a no")
    H.eq(run("image", "file://far/s/a.png"), "computer")
    H.eq(drawn, 1, "drawn after a yes")
    package.loaded["images"] = nil

    -- a file the user names is not asked about
    local svg = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)[/\\]")) .. "/open_typed.svg"
    vim.fn.writefile({ "<svg/>" }, svg)
    browser = "browser-stand-in"
    for _, key in ipairs({ "browser", "default", "image", "firefox" }) do
      questions, opened = {}, {}
      local before = #seen
      open.open(key, "path=" .. svg)
      H.eq(#questions, 0, key .. ": a typed SVG")
      H.eq(#seen - before + #opened, 1, key .. ": is opened")
    end
    vim.fn.delete(svg)

    for _, key in ipairs({ "browser", "default", "image", "firefox" }) do
      got, started = run(key, "file:///C:/none/a%0A.html")
      H.eq(got .. started, "0", key .. ": a control character is refused")
      H.contains(table.concat(said, "\n"), "control character", key)
    end

    -- nobody can be asked
    uis = {}
    for _, key in ipairs({ "browser", "default", "image", "firefox" }) do
      got, started = run(key, "file://far/s/a.html")
      H.eq(got .. started, "0", key .. ": nothing without a screen")
      H.contains(table.concat(said, "\n"), "nobody can be asked", key)
    end
    uis = { {} }

    -- a lib.nvim that does not ask about an address opens it without a word
    uri.as_file = nil
    package.loaded["lib.nvim.fs.open.ask_program"] = function(_, start)
      return start()
    end
    local is_program = require("lib.nvim.fs.open.is_program")
    local link = is_program.link
    is_program.link = function(text)
      return text:find("^file://far") and "names another computer" or nil
    end
    local done, why = pcall(function()
      for _, key in ipairs({ "browser", "default", "image", "firefox" }) do
        got, started = run(key, "file://far/s/a.html")
        H.eq(got .. started, "0", key .. ": refused with an old lib.nvim")
        H.contains(table.concat(said, "\n"), "too old", key)
        got, started = run(key, "file:///C:/none/a.html")
        H.eq(got .. started, "1", key .. ": a document of this computer still opens")
      end
      local warned = {}
      local warn = vim.health.warn
      vim.health.warn = function(message)
        warned[#warned + 1] = message
      end
      local checked, failed = pcall(require("open.health").check)
      vim.health.warn = warn
      if not checked then error(failed, 0) end
      H.contains(table.concat(warned, "\n"), "cannot ask about a file: address")
    end)
    is_program.link = link
    if not done then error(why, 0) end
  end)
  package.loaded["lib.nvim.ui.dialog"], package.loaded["images"] = real.dialog, real.images
  package.loaded["lib.nvim.cross.open_default"] = real.default
  package.loaded["lib.nvim.fs.open.ask_program"] = real.ask
  package.loaded[is_wsl], package.loaded[is_windows] = real.wsl, real.windows
  uri.as_file, vim.api.nvim_list_uis, vim.notify = real.as_file, real.uis, real.notify
  platform.get, util.find_windows_browser, util.find_exec = real.get, real.find, real.find_exec
  if not ok then error(err, 0) end
end
