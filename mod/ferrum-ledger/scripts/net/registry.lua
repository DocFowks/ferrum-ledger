-- Runtime side of the networks: entities <-> graph blocks, rack scans, cartridge records, power and state.
-- All state lives in `storage` (graph, cartridges); functions run only from events.
local Graph = require("scripts.logic.graph")
local Ledger = require("scripts.logic.ledger")
local Power = require("scripts.logic.power")
local Owners = require("scripts.logic.owners")
local IO = require("scripts.logic.io")
local Glow = require("scripts.net.glow")
local bcfg = require("prototypes.config.blocks")
local ccfg = require("prototypes.config.cartridges")
local ncfg = require("prototypes.config.network")
local Shapes = require("prototypes.config.line_shapes")
local Log = require("scripts.core.log")

local Registry = {}

--- Set by scripts/net/io.lua's owner (control.lua) to avoid a require cycle: called after an io block is added / removed.
Registry.hooks = { io_added = nil, io_removed = nil }

local KIND_BY_NAME = {}
for _, key in ipairs(bcfg.order) do KIND_BY_NAME[bcfg[key].name] = key end
Registry.KIND_BY_NAME = KIND_BY_NAME

Registry.NAMES = {}
for name in pairs(KIND_BY_NAME) do Registry.NAMES[#Registry.NAMES + 1] = name end
table.sort(Registry.NAMES)

local function G() return storage.graph end

local function sorted(set)
  local out = {}
  for k in pairs(set) do out[#out + 1] = k end
  table.sort(out)
  return out
end

--- Cartridge records of a network, in its stable order.
function Registry.cart_records(net)
  local out = {}
  for i, id in ipairs(net.carts or {}) do out[i] = storage.cartridges[id] end
  return out
end

local function describe(stack, record)
  local s = Ledger.summary(record, ccfg.by_key)
  stack.custom_description = { "ldg-desc.cartridge", s.items, s.items_max, s.types, s.types_max }
end

--- Cartridge id of a stack, creating the record the first time a cartridge is seen.
local function cartridge_id(stack)
  local tier = ccfg.by_item[stack.name]
  if not tier then return nil end
  local id = stack.get_tag(ccfg.tag)
  if not id or not storage.cartridges[id] then
    id = storage.next_cartridge
    storage.next_cartridge = id + 1
    storage.cartridges[id] = Ledger.new_cartridge(tier.key)
    stack.set_tag(ccfg.tag, id)
  end
  return id
end
Registry.cartridge_id = cartridge_id

--- Recomputes everything derived from a network's blocks: cores, racks, desks, cartridges, totals, state.
function Registry.rebuild(net_id)
  local net = G().nets[net_id]
  if not net then return end
  local cores, carts, seen, racks = {}, {}, {}, 0
  for _, bid in ipairs(sorted(net.blocks)) do
    local b = G().blocks[bid]
    if b.kind == "core" then cores[#cores + 1] = bid
    elseif b.kind == "rack" then
      racks = racks + 1
      for _, cid in ipairs(b.carts or {}) do
        if not seen[cid] and storage.cartridges[cid] then seen[cid] = true; carts[#carts + 1] = cid end
      end
    end
  end
  net.cores, net.carts = cores, carts
  Ledger.recount(net, Registry.cart_records(net), ccfg.by_key)
  Registry.update_power(net)
  Glow.sync(net, G().blocks)
  net.revision = (net.revision or 0) + 1
end

local function core_entity(net)
  local b = net.cores and #net.cores == 1 and G().blocks[net.cores[1]]
  return b and b.entity and b.entity.valid and b.entity or nil
end

--- Sets the core's draw from the network size and refreshes the state; bumps revision when the state changes.
function Registry.update_power(net)
  local core = core_entity(net)
  local state
  if core then
    local usage = Power.usage_per_tick(ncfg.power, net.size, #net.carts)
    core.power_usage = usage
    core.electric_buffer_size = Power.buffer(ncfg.power, usage)
    state = Power.state(1, core.energy, usage)
  else
    state = Power.state(#(net.cores or {}), 0, 0)
    for _, cid in ipairs(net.cores or {}) do  -- cores in conflict draw nothing
      local e = G().blocks[cid].entity
      if e and e.valid then e.power_usage = 0 end
    end
  end
  if net.state ~= state then
    net.state = state
    net.revision = (net.revision or 0) + 1
    Glow.sync(net, G().blocks)
  end
end

function Registry.power_tick()
  for _, id in ipairs(sorted(G().nets)) do Registry.update_power(G().nets[id]) end
end

--- Reads a rack's slots; returns true when its cartridge list changed (the network is then rebuilt).
--- `describe`: also writes each cartridge's fill level into its description (when a player looks at the rack).
function Registry.scan_rack(block, describe_carts)
  local e = block.entity
  if not (e and e.valid) then return false end
  local inv = e.get_inventory(defines.inventory.chest)
  local carts = {}
  for i = 1, #inv do
    local stack = inv[i]
    if stack.valid_for_read then
      local id = cartridge_id(stack)
      if id then
        carts[#carts + 1] = id
        if describe_carts then describe(stack, storage.cartridges[id]) end
      end
    end
  end
  local old, changed = block.carts or {}, false
  carts = Owners.claim(storage.cart_owner, block.id, carts, old, function(rack, id)
    local b = G().blocks[rack]
    if not b or not b.carts then return false end
    for _, c in ipairs(b.carts) do if c == id then return true end end
    return false
  end)
  if #old ~= #carts then changed = true else
    for i = 1, #carts do if carts[i] ~= old[i] then changed = true break end end
  end
  if changed then
    block.carts = carts
    Registry.rebuild(block.net)
  end
  return changed
end

--- Rebuilds the sorted rack list used by the round-robin scan (on rack add / remove).
function Registry.reindex_racks()
  local list = {}
  for id, b in pairs(G().blocks) do if b.kind == "rack" then list[#list + 1] = id end end
  table.sort(list)
  storage.rack_scan.list = list
  if storage.rack_scan.cursor > #list then storage.rack_scan.cursor = 0 end
end

--- Round-robin rack scan, spread over the ticks (catches cartridges moved by inserters or robots).
function Registry.scan_tick(e)
  local list = storage.rack_scan.list
  local n = #list
  if n == 0 then return end
  if e.tick % IO.step(n, ncfg.rack_cycle_ticks) ~= 0 then return end
  local idx
  idx, storage.rack_scan.cursor = IO.slice(n, storage.rack_scan.cursor, ncfg.rack_cycle_ticks)
  for _, i in ipairs(idx) do
    local b = G().blocks[list[i]]
    if b then Registry.scan_rack(b) end
  end
end

--- Sets a line's picture from the blocks around it.
local function shape_line(block)
  if block.kind ~= "line" or not (block.entity and block.entity.valid) then return end
  local x, y, s = block.tiles[1][1], block.tiles[1][2], block.surface
  local at = function(dx, dy) return Graph.block_at(G(), s, x + dx, y + dy) ~= nil end
  block.entity.graphics_variation = Shapes.variation(at(0, -1), at(1, 0), at(0, 1), at(-1, 0))
end

local function shape_lines(ids)
  for _, id in ipairs(ids) do
    local b = G().blocks[id]
    if b then shape_line(b) end
  end
end

function Registry.block_of(entity)
  return entity and entity.valid and entity.unit_number and G().blocks[entity.unit_number] or nil
end

function Registry.add_entity(entity, keep)
  local kind = KIND_BY_NAME[entity.name]
  if not kind or not entity.unit_number or G().blocks[entity.unit_number] then return end
  local block = { id = entity.unit_number, surface = entity.surface.index, kind = kind, entity = entity,
    tiles = Graph.tiles_from_box(entity.bounding_box) }
  for k, v in pairs(keep or {}) do block[k] = v end -- settings kept across a resync, before the io hook runs
  local r = Graph.add(G(), block)
  local near = Graph.neighbours(G(), block.id)
  near[#near + 1] = block.id
  shape_lines(near)
  if kind == "rack" then
    block.carts = {}
    Registry.scan_rack(block) -- rebuilds when it holds cartridges
    Registry.reindex_racks()
  end
  Registry.rebuild(r.net)
  if bcfg.io_kinds[kind] and Registry.hooks.io_added then Registry.hooks.io_added(block) end
  return block
end

--- Removes a block. `loot` (on_entity_died) receives nothing: a dying rack's cartridges are spilled with their tags.
function Registry.remove_entity(entity, died)
  local block = Registry.block_of(entity)
  if not block then return end
  if died and block.kind == "rack" then
    local inv = entity.get_inventory(defines.inventory.chest)
    for i = 1, #inv do
      local stack = inv[i]
      if stack.valid_for_read then
        entity.surface.spill_item_stack({ position = entity.position, stack = stack, enable_looted = true,
          allow_belts = false })
        stack.clear()
      end
    end
  end
  if block.kind == "rack" then
    for _, id in ipairs(block.carts or {}) do
      if storage.cart_owner[id] == block.id then storage.cart_owner[id] = nil end
    end
  end
  Glow.off(block)
  local near = Graph.neighbours(G(), block.id)
  local r = Graph.remove(G(), block.id)
  shape_lines(near)
  for _, nid in ipairs(r.parts) do Registry.rebuild(nid) end
  if block.kind == "rack" then Registry.reindex_racks() end
  if bcfg.io_kinds[block.kind] then
    if block.arrow and block.arrow.valid then block.arrow.destroy() end
    if Registry.hooks.io_removed then Registry.hooks.io_removed(block) end
  end
end

--- Rebuilds the whole graph from the world (mod added to a save, migrations). Cartridge records are kept.
--- Per-block settings kept across a resync (keyed by unit number).
local KEEP = { "filters", "side" }

function Registry.resync()
  local old = storage.graph and storage.graph.blocks or {}
  for _, b in pairs(old) do
    if b.arrow and b.arrow.valid then b.arrow.destroy() end
    Glow.off(b)
  end
  storage.graph = Graph.new()
  storage.cart_owner = {} -- racks claim their cartridges again while being re-added
  local n = 0
  for _, surface in pairs(game.surfaces) do
    for _, e in ipairs(surface.find_entities_filtered({ name = Registry.NAMES })) do
      local prev, keep = old[e.unit_number], nil
      if prev then
        keep = {}
        for _, k in ipairs(KEEP) do keep[k] = prev[k] end
      end
      Registry.add_entity(e, keep)
      n = n + 1
    end
  end
  Registry.reindex_racks()
  Log.info("resync: " .. n .. " block(s)")
end

function Registry.net_of_block(block_id)
  local b = G().blocks[block_id]
  return b and G().nets[b.net] or nil
end

return Registry
