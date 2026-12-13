-- Importers / exporters at runtime: target lookup (an adjacent entity with an inventory), arrow, batched work
-- spread over the ticks (round robin over storage.io.list). Only online networks move items.
local IO = require("scripts.logic.io")
local Graph = require("scripts.logic.graph")
local Ledger = require("scripts.logic.ledger")
local Accept = require("scripts.logic.accept")
local Registry = require("scripts.net.registry")
local Actions = require("scripts.net.actions")
local bcfg = require("prototypes.config.blocks")
local ccfg = require("prototypes.config.cartridges")
local acfg = require("prototypes.config.accept")
local ncfg = require("prototypes.config.network")

local Io = {}
local cfg = ncfg.io

local function inventory_of(e)
  return e.get_output_inventory() or e.get_inventory(defines.inventory.chest)
end

--- {[side] = entity}: entities touching the block's tile on that side that have an inventory (not ledger blocks).
function Io.targets(block)
  local e = block.entity
  local x, y = block.tiles[1][1], block.tiles[1][2]
  local found = e.surface.find_entities_filtered({ area = { { x - 1, y - 1 }, { x + 2, y + 2 } } })
  local sides = {}
  for _, other in ipairs(found) do
    if other ~= e and other.valid and not Registry.KIND_BY_NAME[other.name] and other.type ~= "character"
      and inventory_of(other) then
      for _, t in ipairs(Graph.tiles_from_box(other.bounding_box)) do
        local s = IO.side(x, y, t[1], t[2])
        if s and not sides[s] then sides[s] = other end
      end
    end
  end
  return sides
end

local function draw_arrow(block)
  if block.arrow and block.arrow.valid then block.arrow.destroy() end
  block.arrow = nil
  if block.target and block.target.valid then
    block.arrow = rendering.draw_sprite({ sprite = cfg.arrow_sprite, target = block.entity, surface = block.entity.surface,
      orientation_target = block.target, x_scale = cfg.arrow_scale, y_scale = cfg.arrow_scale })
  end
end

--- Picks the target (keeps the chosen side when it still has one). `advance` moves to the next side.
function Io.retarget(block, advance)
  local sides = Io.targets(block)
  local set = {}
  for s in pairs(sides) do set[s] = true end
  local side = advance and IO.next_side(set, block.side) or IO.pick(set, block.side)
  local target = side and sides[side] or nil
  if side then block.side = side end
  if target ~= block.target then
    block.target = target
    draw_arrow(block)
  elseif advance then
    draw_arrow(block)
  end
  return target
end

--- Rebuilds the sorted list of io blocks (on add / remove).
function Io.reindex()
  local list = {}
  for id, b in pairs(storage.graph.blocks) do if bcfg.io_kinds[b.kind] then list[#list + 1] = id end end
  table.sort(list)
  storage.io.list = list
  if storage.io.cursor > #list then storage.io.cursor = 0 end
end

function Io.on_added(block)
  block.filters = block.filters or {}
  Io.retarget(block)
  Io.reindex()
end

local function filters_list(block)
  local out = {}
  for i = 1, cfg.filter_slots do
    local f = block.filters[i]
    if f and f.name then out[#out + 1] = f end
  end
  return out
end

local function import(block, net, target)
  local inv = inventory_of(target)
  if not inv then return 0 end
  local carts, left, moved = Registry.cart_records(net), cfg.batch, 0
  local filters = filters_list(block)
  for i = 1, #inv do
    if left <= 0 then break end
    local stack = inv[i]
    if stack.valid_for_read and IO.wants(filters, stack.name) and Accept.check(Actions.describe(stack), acfg) then
      local n = Ledger.insert(net, carts, ccfg.by_key, stack.name, math.min(stack.count, left))
      if n > 0 then
        if n >= stack.count then stack.clear() else stack.count = stack.count - n end
        left, moved = left - n, moved + n
      end
    end
  end
  return moved
end

local function export(block, net, target)
  local filters = filters_list(block)
  if #filters == 0 then return 0 end
  local have = {}
  for _, f in ipairs(filters) do have[f.name] = target.get_item_count(f.name) end
  local carts, moved = Registry.cart_records(net), 0
  for _, step in ipairs(IO.export_plan(filters, have, net.items, cfg.batch)) do
    local n = target.insert({ name = step.name, count = step.count })
    if n > 0 then
      Ledger.extract(net, carts, step.name, n)
      moved = moved + n
    end
  end
  return moved
end

--- One work pass of an io block. Returns items moved.
function Io.work(block)
  if not (block.entity and block.entity.valid) then return 0 end
  local net = storage.graph.nets[block.net]
  if not net or net.state ~= "online" then return 0 end
  local target = block.target
  if not (target and target.valid) then target = Io.retarget(block) end
  if not target then return 0 end
  local moved = block.kind == "importer" and import(block, net, target) or export(block, net, target)
  if moved > 0 then net.revision = (net.revision or 0) + 1 end
  block.moved = (block.moved or 0) + moved
  return moved
end

function Io.tick(e)
  local list = storage.io.list
  local n = #list
  if n == 0 then return end
  if e.tick % IO.step(n, cfg.cycle_ticks) ~= 0 then return end
  local idx
  idx, storage.io.cursor = IO.slice(n, storage.io.cursor, cfg.cycle_ticks)
  for _, i in ipairs(idx) do
    local b = storage.graph.blocks[list[i]]
    if b then Io.work(b) end
  end
end

return Io
