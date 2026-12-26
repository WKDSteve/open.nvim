---@diagnostic disable: duplicate-set-field
-- TESTS/url_prefix_open_spec.lua -- only a web or mail address goes to the system without a question. Nothing is
-- opened: the dialog, the opener and the start of programs are stand-ins; lib.nvim's ask_program is the real one.

return function(H)
  require("open").setup({})
  local util, registry = require("open.util"), require("open.registry")
  local dialog, uis = package.loaded["lib.nvim.ui.dialog"], vim.api.nvim_list_uis
  local questions, answer, opened = {}, false, 0
  package.loaded["lib.nvim.ui.dialog"] = {
    yesno = function(question, _, cb, opts)
      H.eq(opts.unprompted, true, "keys typed before do not count")
      questions[#questions + 1] = question
      cb(answer)
    end,
  }
  local shown = { {} }
  vim.api.nvim_list_uis = function()
    return shown
  end

  ---@return integer questions
  ---@return integer opened
  local function ask(text, yes, is_url)
    questions, opened, answer = {}, 0, yes or false
    util.ask({ text = text, is_url = is_url or false, is_path = false }, function()
      opened = opened + 1
      return true
    end)
    return #questions, opened
  end

  local ok, err = pcall(H.no_launch, function(started)
    for _, text in ipairs({
      [[url:\\lib-far\share\x.exe]],
      [[url:\\lib-far\share\notes.txt]],
      [[url:C:\lib-none\x.exe]],
      [[ url:C:\lib-none\x.exe]],
      [["shell:startup"]],
      "file:///C:/lib-none/x.exe",
      [[C:\lib-none\x.exe]],
      "shell:System\\calc.exe",
      "shell:startup",
      [[search-ms:query=a&crumb=location:\\lib-far\share]],
      "ms-settings:privacy",
      "ftp://lib-none.example/notes.txt",
      "http:calc",
      [[www.lib-none\..\y.exe]],
      "www.lib-none/../y",
      "www.lib-none\239\188\160evil.example",
      "www.lib-none:pw@evil.example",
    }) do
      local asked, opens = ask(text)
      H.eq(asked, 1, "asked: " .. text)
      H.eq(opens, 0, "not opened on no: " .. text)
      local _, after_yes = ask(text, true)
      H.eq(after_yes, 1, "opened on yes: " .. text)
    end
    for _, text in ipairs({
      "https://example.com/a.exe",
      "HTTP://example.com",
      "mailto:someone@example.com",
      "www.example.com",
      "www.example.com:8080/a?b=1",
      "www.example.com/a/b?c=1",
      "www.example.com/compare/v1...v2",
      "www.my_host.example",
    }) do
      local asked, opens = ask(text, false, true)
      H.eq(asked, 0, "not asked: " .. text)
      H.eq(opens, 1, "opened: " .. text)
    end

    -- Windows finds "README.md" behind such a text; played here, so the case is red on every system without the rule
    local resolver = require("open.context")
    local stat = vim.uv.fs_stat
    vim.uv.fs_stat = function(path, ...)
      if type(path) == "string" and path:find("README%.md$") then return { type = "file" } end
      return stat(path, ...)
    end
    local resolved, why_not = pcall(function()
      for _, text in ipairs({
        "file://far.invalid/share/x.exe#/../../../../README.md",
        "file://far.invalid/share/x.exe?/../../../../README.md",
        "ftp://lib-none/x.exe#/../../../README.md",
        "file:///C:/lib-none/calc.exe#/../../../../README.md",
        "file:/C:/lib-none/calc.exe#/../../../README.md",
        "url:file:///C:/lib-none/calc.exe#/../../../../README.md",
        " url:C:/lib-none/calc.exe#/../../../README.md",
        "shell:startup/../README.md",
      }) do
        for _, signals in ipairs({ {}, { visual = text } }) do
          local ctx = resolver.resolve(signals.visual == nil and text or nil, "browser", signals)
          H.eq(ctx.path, nil, "no file is seen behind: " .. text)
          questions, opened, answer = {}, 0, false
          util.ask(ctx, function()
            opened = opened + 1
            return true
          end)
          H.eq(#questions, 1, "asked: " .. text)
          H.eq(opened, 0, "not opened on no: " .. text)
        end
      end
      H.ok(resolver.resolve("docs/README.md", "browser", {}).path, "a plain path is still found")
    end)
    vim.uv.fs_stat = stat
    if not resolved then error(why_not, 0) end

    shown = {}
    local asked, opens = ask("shell:startup", true)
    H.eq(asked + opens, 0, "nobody to ask: not opened")
    shown = { {} }

    -- the default browser searches for plain text: there is no address to ask about
    questions = {}
    registry.dispatch("browser", { text = "notepad.exe", is_url = false, is_path = false })
    H.eq(#questions, 0, "a search is not asked about")
    H.eq(#started, 1, "the search is started")

    -- a quote in a web address does not end the argument of the protocol handler
    local run = util.run_detached
    local command
    util.run_detached = function(cmd)
      command = cmd
      return true
    end
    local platform = require("open.platform")
    local get = platform.get
    platform.get = function()
      return { is_win = true }
    end
    local quoted, failure = pcall(registry.dispatch, "browser", {
      text = 'https://example.com/"x',
      is_url = true,
      is_path = false,
    })
    platform.get, util.run_detached = get, run
    if not quoted then error(failure, 0) end
    H.eq(command[#command], "https://example.com/%22x", "the quote is encoded")

    -- a link of a document that `open_file = "default"` hands to the system is asked about when it is a program
    H.tmpdir(function(dir)
      local file = dir .. "/setup.exe"
      H.write(file, "")
      local dispatch, context = registry.dispatch, nil
      registry.dispatch = function(_, ctx)
        context = ctx
      end
      local followed, why =
        pcall(require("open.viewer").open, { target = file, raw_target = "./setup.exe" })
      registry.dispatch = dispatch
      if not followed then error(why, 0) end
      H.eq(context.from_buffer, true, "the link is named by a document")
      questions, opened, answer = {}, 0, false
      util.ask(context, function()
        opened = opened + 1
        return true
      end)
      H.eq(#questions, 1, "a program a link names is asked about")
      H.eq(opened, 0, "and not opened on no")
    end)
  end)
  package.loaded["lib.nvim.ui.dialog"], vim.api.nvim_list_uis = dialog, uis
  if not ok then error(err, 0) end
end
