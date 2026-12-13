local T = require("lib.t")
local Accept = require("scripts.logic.accept")

T.suite("accept")

local CFG = { rejected_types = { armor = true, blueprint = true }, quality = "normal" }

local function d(t)
  local base = { type = "item", quality = "normal", has_data = false, health = 1 }
  for k, v in pairs(t or {}) do base[k] = v end
  return base
end

T.it("accepts a plain stack", function() T.truthy(Accept.check(d(), CFG)) end)

T.it("rejects listed prototype types", function()
  local ok, why = Accept.check(d({ type = "armor" }), CFG)
  T.eq(ok, false); T.eq(why, "type")
end)

T.it("rejects stacks carrying data", function()
  T.eq(select(2, Accept.check(d({ has_data = true }), CFG)), "data")
end)

T.it("a damaged stack reports wear even if it also carries data", function()
  T.eq(select(2, Accept.check(d({ health = 0.4, has_data = true }), CFG)), "damaged")
end)

T.it("rejects other qualities", function()
  T.eq(select(2, Accept.check(d({ quality = "rare" }), CFG)), "quality")
end)

T.it("rejects damaged items", function()
  T.eq(select(2, Accept.check(d({ health = 0.5 }), CFG)), "damaged")
end)

T.it("rejects partial magazines and worn tools, accepts full ones", function()
  T.eq(select(2, Accept.check(d({ ammo = 3, magazine = 10 }), CFG)), "partial")
  T.eq(select(2, Accept.check(d({ durability = 5, max_durability = 300 }), CFG)), "partial")
  T.truthy(Accept.check(d({ ammo = 10, magazine = 10 }), CFG))
  T.truthy(Accept.check(d({ durability = 300, max_durability = 300 }), CFG))
end)
