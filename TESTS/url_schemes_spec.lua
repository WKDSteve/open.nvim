---@diagnostic disable: need-check-nil
-- TESTS/url_schemes_spec.lua — `file://` and an upper-case scheme are URLs: their text, a local path included, is not
-- sent to a search engine.

return function(H)
  require("open").setup({})
  local context = require("open.context")
  local registry = require("open.registry")

  H.no_launch(function(seen)
    for _, url in ipairs({
      "file:///C:/Users/me/secret.html",
      "HTTPS://Example.com/x",
      "Www.example.com",
    }) do
      local ctx = context.resolve(nil, "browser", { cword = url })
      H.ok(ctx.is_url, url .. " is a URL")
      registry.dispatch("browser", ctx)
      local argv = seen[#seen]
      H.falsy(argv[#argv]:find("google.com", 1, true), url .. " is not searched for")
      H.eq(
        context.default_target({ cfile = url }),
        "browser",
        url .. " goes to the browser by default"
      )
    end
  end)
end
