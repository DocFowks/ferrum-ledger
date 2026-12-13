local T = require("lib.t")
local View = require("scripts.logic.view")

T.suite("view")

local ITEMS = { ["iron-plate"] = 50, ["copper-plate"] = 200, ["iron-gear-wheel"] = 7 }

local function names(list) local o = {} for i, e in ipairs(list) do o[i] = e.name end return o end

T.it("sorts by name ascending by default", function()
  T.same(names(View.list(ITEMS, {})), { "copper-plate", "iron-gear-wheel", "iron-plate" })
end)

T.it("sorts by count descending, ties by name", function()
  local items = { b = 5, a = 5, c = 9 }
  T.same(names(View.list(items, { sort = "count", descending = true })), { "c", "a", "b" })
end)

T.it("filters by search, ignoring case and dashes", function()
  T.same(names(View.list(ITEMS, { search = "IRON" })), { "iron-gear-wheel", "iron-plate" })
  T.same(names(View.list(ITEMS, { search = "gear wheel" })), { "iron-gear-wheel" })
  T.same(names(View.list(ITEMS, { search = "iron-p" })), { "iron-plate" })
end)

T.it("search is plain text, not a pattern", function()
  T.same(names(View.list({ ["a.b"] = 1, axb = 1 }, { search = "a.b" })), { "a.b" })
end)

T.it("can match on translated names when given", function()
  local tr = { ["iron-plate"] = "Plaque de fer" }
  T.same(names(View.list(ITEMS, { search = "plaque", translations = tr })), { "iron-plate" })
end)

T.it("limits the result size", function()
  T.eq(#View.list(ITEMS, { limit = 2 }), 2)
end)
