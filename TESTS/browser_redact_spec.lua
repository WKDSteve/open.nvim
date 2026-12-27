-- TESTS/browser_redact_spec.lua -- a user name or password of an address is in no message and in no search.

return function(H)
  require("open").setup({})
  local util = require("open.util")

  for text, shown in pairs({
    ["https://user:secret@host.example/x"] = "https://***@host.example/x",
    ["postgres://u:pa/ss@db:5432/n"] = "postgres://***@db:5432/n",
    ["https://ghp_token@github.com/a/b"] = "https://***@github.com/a/b",
    ["KEY=redis://:secret@cache"] = "KEY=redis://***@cache",
    ["user:secret@host.example"] = "***@host.example",
    ["connect with admin:pw1@srv.internal.de now"] = "connect with ***@srv.internal.de now",
  }) do
    H.eq(util.redact(text), shown, text)
  end

  for _, text in ipairs({
    "https://host.example:8080/a?b=c#d",
    "http://localhost:3000/@vite/client",
    "https://unpkg.com/@scope/pkg",
    "mailto:someone@example.com",
    "git@github.com:a/b.git",
    "what time: 12 @ home",
    "std::vector<int>",
  }) do
    H.eq(util.redact(text), text, text)
  end

  local messages = {}
  local real_notify = vim.notify
  vim.notify = function(message)
    messages[#messages + 1] = message
  end
  local ok, err = pcall(H.no_launch, function(seen)
    local registry = require("open.registry")
    for _, key in ipairs({ "browser", "default" }) do
      local before = #seen
      H.eq(
        registry.dispatch(key, { text = "https://user:secret@host.example/x", is_url = true }),
        true,
        key
      )
      H.eq(#seen, before + 1, key .. " opens the address")
    end
    local before = #seen
    H.eq(registry.dispatch("browser", { text = "user:secret@host.example" }), false, "no scheme")
    H.eq(#seen, before, "nothing is searched for")
    vim.wait(100)
  end)
  vim.notify = real_notify
  H.ok(ok, tostring(err))

  local all = table.concat(messages, "\n")
  H.contains(all, "host.example", "the messages arrived")
  H.falsy(all:find("secret", 1, true), "no message holds the password: " .. all)
end
