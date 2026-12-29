---@diagnostic disable: duplicate-set-field
-- TESTS/scheme_question_spec.lua -- an address like ssh: is asked about once, whichever lib.nvim is there: one that asks
-- itself says so (`is_program.asks_schemes`), with an older one the question is put here. Nothing is opened: the dialog
-- and the opener are stand-ins.

return function(H)
  require("open").setup({})
  local util = require("open.util")
  local ASK, IS_PROGRAM = "lib.nvim.fs.open.ask_program", "lib.nvim.fs.open.is_program"
  local DIALOG = "lib.nvim.ui.dialog"
  local real_ask, is_program = require(ASK), require(IS_PROGRAM)
  local saved = { dialog = package.loaded[DIALOG], uis = vim.api.nvim_list_uis }
  local mark = is_program.asks_schemes
  local questions, answer, opened, uis = 0, true, 0, { {} }
  package.loaded[DIALOG] = {
    yesno = function(_, _, cb)
      questions = questions + 1
      cb(answer)
    end,
  }
  vim.api.nvim_list_uis = function()
    return uis
  end

  ---As util.ask gets it from a handler.
  local function ask(text)
    return util.ask({ text = text, is_url = true, is_path = false }, function()
      opened = opened + 1
      return true
    end)
  end
  local function reset(reply)
    questions, opened, answer = 0, 0, reply
  end

  local ADDRESSES = { "ssh://far/x", "vscode://file/x", "ms-settings:display", "www.a:b@far/x" }

  local ok, err = pcall(H.no_launch, function()
    -- a lib.nvim that hands every address on without a word
    is_program.asks_schemes = nil
    local passed = 0
    package.loaded[ASK] = function(_, open)
      passed = passed + 1
      return open()
    end
    for _, text in ipairs(ADDRESSES) do
      reset(false)
      H.eq(ask(text), nil, "old lib.nvim: the question is open: " .. text)
      H.eq(questions, 1, "old lib.nvim: asked here: " .. text)
      H.eq(opened, 0, "old lib.nvim: not opened on no: " .. text)
      reset(true)
      ask(text)
      H.eq(opened, 1, "old lib.nvim: opened on yes: " .. text)
    end
    uis = {}
    reset(true)
    H.eq(ask("ssh://far/x"), false, "old lib.nvim: nobody to ask")
    H.eq(opened, 0, "old lib.nvim: nobody to ask, not opened")
    uis = { {} }
    H.eq(passed, 0, "old lib.nvim: the address is not left to it")

    -- one that asks: it gets the address, and nothing is asked here
    is_program.asks_schemes = true
    local seen = {}
    package.loaded[ASK] = function(text)
      seen[#seen + 1] = text
    end
    for i, text in ipairs(ADDRESSES) do
      reset(true)
      H.eq(ask(text), nil, "new lib.nvim: " .. text)
      H.eq(questions + opened, 0, "new lib.nvim: nothing is asked or opened here: " .. text)
      H.eq(seen[i], text, "new lib.nvim: it is asked")
    end
    -- what it takes for a name with a quote in it outside Windows is asked about here
    reset(false)
    ask('"shell:startup"')
    H.eq(questions, 1, "new lib.nvim: a quote in front")
    H.eq(#seen, #ADDRESSES, "new lib.nvim: a quote in front is not left to it")

    -- the lib.nvim that is there, with a caller in front that has it ask first, as gopath.nvim does
    is_program.asks_schemes, package.loaded[ASK] = mark, real_ask
    for _, text in ipairs(ADDRESSES) do
      reset(true)
      real_ask(text, function()
        return ask(text)
      end)
      H.eq(questions, 1, "one question with a caller in front: " .. text)
      H.eq(opened, 1, "opened once: " .. text)
      reset(false)
      real_ask(text, function()
        return ask(text)
      end)
      H.eq(questions, 1, "one question, no: " .. text)
      H.eq(opened, 0, "not opened: " .. text)
    end
  end)
  is_program.asks_schemes, package.loaded[ASK] = mark, real_ask
  package.loaded[DIALOG], vim.api.nvim_list_uis = saved.dialog, saved.uis
  if not ok then error(err, 0) end
end
