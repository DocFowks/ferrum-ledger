local T = require("lib.t")
local Owners = require("scripts.logic.owners")

T.suite("owners")

local function holds(map) return function(rack, id) return map[rack] and map[rack][id] or false end end

T.it("a rack claims free cartridges", function()
  local owner = {}
  T.same(Owners.claim(owner, 10, { 1, 2 }, {}, holds({})), { 1, 2 })
  T.eq(owner[1], 10); T.eq(owner[2], 10)
end)

T.it("a duplicate held by another rack is ignored", function()
  local owner = { [1] = 10 }
  local kept = Owners.claim(owner, 20, { 1, 3 }, {}, holds({ [10] = { [1] = true } }))
  T.same(kept, { 3 })
  T.eq(owner[1], 10); T.eq(owner[3], 20)
end)

T.it("a cartridge whose owner no longer holds it can be claimed", function()
  local owner = { [1] = 10 }
  T.same(Owners.claim(owner, 20, { 1 }, {}, holds({ [10] = {} })), { 1 })
  T.eq(owner[1], 20)
end)

T.it("the same id twice in one rack counts once", function()
  local owner = {}
  T.same(Owners.claim(owner, 10, { 5, 5 }, {}, holds({})), { 5 })
end)

T.it("cartridges that left the rack are released", function()
  local owner = { [1] = 10, [2] = 10, [3] = 99 }
  Owners.claim(owner, 10, { 2 }, { 1, 2, 3 }, holds({}))
  T.eq(owner[1], nil); T.eq(owner[2], 10); T.eq(owner[3], 99)
end)
