---@diagnostic disable: need-check-nil
-- TESTS/viewer_hostport_spec.lua — `host:port` is not a scheme: it still gets one.

return function(H)
  require("open").setup({})
  local viewer = require("open.viewer")
  local registry = require("open.registry")

  local orig = registry.dispatch
  local seen
  registry.dispatch = function(_, ctx)
    seen = ctx.text
    return true
  end
  viewer.open({ target = "www.example.com:8080/x", is_url = true })
  H.eq(seen, "https://www.example.com:8080/x", "the viewer adds the scheme")

  local orig_actions = package.loaded["urlview.actions"]
  local actions = {}
  package.loaded["urlview.actions"] = actions
  require("open.integrations.urlview").register_action()
  actions.open_in_browser("localhost:3000/x")
  H.eq(seen, "http://localhost:3000/x", "urlview: host:port gets the scheme")
  actions.open_in_browser("mailto:a@example.com")
  H.eq(seen, "mailto:a@example.com", "urlview: a mail address stays")
  package.loaded["urlview.actions"] = orig_actions
  registry.dispatch = orig
end
