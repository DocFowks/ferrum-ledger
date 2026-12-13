-- Load-time selftest: invariants and golden values checked inside the real game (on_init / on_configuration_changed).
-- Proves the game's Lua gives what tests/ verified offline, and that every configured prototype exists.
local Storage = require("scripts.core.storage")
local Graph = require("scripts.logic.graph")
local Ledger = require("scripts.logic.ledger")
local bcfg = require("prototypes.config.blocks")
local ccfg = require("prototypes.config.cartridges")
local Shapes = require("prototypes.config.line_shapes")
local IO = require("scripts.logic.io")

local Selftest = {}

--- Returns ok, report. `st` is the game's storage table.
function Selftest.run(st)
  local checks, failures = 0, {}
  local function check(cond, label)
    checks = checks + 1
    if not cond then failures[#failures + 1] = label end
  end
  check(st.version == Storage.current_version(), "storage version " .. tostring(st.version))
  check(type(st.players) == "table", "storage.players")
  check(type(st.graph) == "table" and type(st.cartridges) == "table", "storage.graph / cartridges")

  if prototypes then
    for _, key in ipairs(bcfg.order) do check(prototypes.entity[bcfg[key].name] ~= nil, "entity " .. key) end
    for _, t in ipairs(ccfg.tiers) do check(prototypes.item[t.item] ~= nil, "item " .. t.item) end
  end

  -- golden: a 3-block line split in the middle gives 2 networks
  local G = Graph.new()
  for i = 1, 3 do Graph.add(G, { id = i, surface = 1, tiles = Graph.rect_tiles(i, 0, 1, 1) }) end
  check(#Graph.remove(G, 2).parts == 2, "graph split")

  -- golden: ledger fill across two cartridges
  local carts, net = { Ledger.new_cartridge("t1"), Ledger.new_cartridge("t1") }, {}
  Ledger.recount(net, carts, ccfg.by_key)
  local cap = ccfg.by_key.t1.items
  check(Ledger.insert(net, carts, ccfg.by_key, "iron-plate", cap + 5) == cap + 5, "ledger insert")
  check(carts[2].items["iron-plate"] == 5 and net.used == cap + 5, "ledger spill")

  check(Shapes.variation(true, false, true, false) == 6, "line shapes")
  check(type(st.io) == "table" and type(st.io.list) == "table", "storage.io")
  local plan = IO.export_plan({ { name = "a", amount = 10 } }, { a = 4 }, { a = 100 }, 120)
  check(#plan == 1 and plan[1].count == 6, "io export plan")
  if prototypes then
    local line = prototypes.entity[bcfg.line.name]
    check(line and line.type == "simple-entity-with-owner", "line prototype")
  end

  if #failures > 0 then return false, table.concat(failures, "; ") end
  return true, checks .. " checks"
end

return Selftest
