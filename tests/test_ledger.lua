local T = require("lib.t")
local Ledger = require("scripts.logic.ledger")

T.suite("ledger")

local TIERS = { t1 = { items = 100, types = 2 }, t2 = { items = 1000, types = 4 } }

local function setup(...)
  local carts = {}
  for i, tier in ipairs({ ... }) do carts[i] = Ledger.new_cartridge(tier) end
  local net = {}
  Ledger.recount(net, carts, TIERS)
  return net, carts
end

T.it("recount sums capacity of all cartridges", function()
  local net = setup("t1", "t2")
  T.eq(net.capacity, 1100); T.eq(net.used, 0)
  T.eq(net.types_capacity, 6); T.eq(net.types_used, 0)
end)

T.it("inserts up to the item limit and reports what fit", function()
  local net, carts = setup("t1")
  T.eq(Ledger.insert(net, carts, TIERS, "iron-plate", 150), 100)
  T.eq(net.items["iron-plate"], 100); T.eq(net.used, 100)
  T.eq(carts[1].total, 100)
  T.eq(Ledger.insert(net, carts, TIERS, "iron-plate", 1), 0)
end)

T.it("respects the type limit per cartridge", function()
  local net, carts = setup("t1")
  T.eq(Ledger.insert(net, carts, TIERS, "a", 1), 1)
  T.eq(Ledger.insert(net, carts, TIERS, "b", 1), 1)
  T.eq(Ledger.insert(net, carts, TIERS, "c", 1), 0)
  T.eq(net.types_used, 2)
end)

T.it("fills cartridges that already hold the item first", function()
  local net, carts = setup("t2", "t1")
  carts[2].items.x = 10; carts[2].total = 10; carts[2].types = 1
  Ledger.recount(net, carts, TIERS)
  Ledger.insert(net, carts, TIERS, "x", 50)
  T.eq(carts[2].items.x, 60)
  T.eq(carts[1].items.x, nil)
end)

T.it("spills over to the next cartridge", function()
  local net, carts = setup("t1", "t1")
  T.eq(Ledger.insert(net, carts, TIERS, "x", 150), 150)
  T.eq(carts[1].items.x, 100); T.eq(carts[2].items.x, 50)
  T.eq(net.items.x, 150); T.eq(net.types_used, 2)
end)

T.it("extracts from the smallest holder first and frees types", function()
  local net, carts = setup("t1", "t1")
  Ledger.insert(net, carts, TIERS, "x", 130)
  T.eq(Ledger.extract(net, carts, "x", 40), 40)
  T.eq(carts[2].items.x, nil)
  T.eq(carts[2].types, 0)
  T.eq(carts[1].items.x, 90)
  T.eq(net.items.x, 90); T.eq(net.used, 90); T.eq(net.types_used, 1)
end)

T.it("extract never goes below zero", function()
  local net, carts = setup("t1")
  Ledger.insert(net, carts, TIERS, "x", 5)
  T.eq(Ledger.extract(net, carts, "x", 50), 5)
  T.eq(net.items.x, nil)
  T.eq(Ledger.extract(net, carts, "y", 1), 0)
end)

T.it("rejects non-positive counts", function()
  local net, carts = setup("t1")
  T.eq(Ledger.insert(net, carts, TIERS, "x", 0), 0)
  T.eq(Ledger.insert(net, carts, TIERS, "x", -3), 0)
  T.eq(Ledger.extract(net, carts, "x", -1), 0)
end)

T.it("recount after cartridge changes matches incremental totals", function()
  local net, carts = setup("t1", "t2")
  Ledger.insert(net, carts, TIERS, "a", 90); Ledger.insert(net, carts, TIERS, "b", 700)
  Ledger.extract(net, carts, "a", 30)
  local fresh = {}
  Ledger.recount(fresh, carts, TIERS)
  T.deep(fresh.items, net.items)
  T.eq(fresh.used, net.used); T.eq(fresh.types_used, net.types_used)
end)

T.it("summary describes one cartridge", function()
  local _, carts = setup("t1")
  local s = Ledger.summary(carts[1], TIERS)
  T.eq(s.items, 0); T.eq(s.items_max, 100); T.eq(s.types_max, 2)
end)
