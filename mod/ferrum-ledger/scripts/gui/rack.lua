-- Cartridge Rack side panel (relative to the rack's container GUI): one line per cartridge, network state.
-- Rebuilt on open, then whenever the rack's cartridges or its network's revision change while it stays open.
local Registry = require("scripts.net.registry")
local Ledger = require("scripts.logic.ledger")
local bcfg = require("prototypes.config.blocks")
local ccfg = require("prototypes.config.cartridges")
local gcfg = require("prototypes.config.gui")

local Rack = {}

local function pstate(index)
  local p = storage.players[index]
  if not p then p = {}; storage.players[index] = p end
  return p
end

local function build(player, block)
  local root = player.gui.relative[gcfg.rack_root]
  if root then root.destroy() end
  local net = Registry.net_of_block(block.id)
  local frame = player.gui.relative.add({ type = "frame", name = gcfg.rack_root, direction = "vertical",
    caption = { "ldg-gui.rack-title" },
    anchor = { gui = defines.relative_gui_type.container_gui, position = defines.relative_gui_position[gcfg.rack_side],
      name = bcfg.rack.name } })
  frame.style.width = gcfg.rack_width
  local inner = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  inner.add({ type = "label", caption = net and { "ldg-state." .. (net.state or "no_core") } or { "ldg-gui.no-network" } })
  local any = false
  for _, id in ipairs(block.carts or {}) do
    local c = storage.cartridges[id]
    if c then
      any = true
      local s = Ledger.summary(c, ccfg.by_key)
      local row = inner.add({ type = "flow", direction = "horizontal" })
      row.add({ type = "sprite", sprite = "item/" .. ccfg.by_key[c.tier].item })
      local label = row.add({ type = "label", caption = { "ldg-desc.cartridge", s.items, s.items_max, s.types, s.types_max } })
      label.style.single_line = false
    end
  end
  if not any then inner.add({ type = "label", caption = { "ldg-gui.rack-empty" } }) end
  local p = pstate(player.index)
  p.rack = block.id
  p.rack_net, p.rack_rev = net and net.id, net and net.revision
end

function Rack.on_opened(player, block)
  Registry.scan_rack(block, true)
  build(player, block)
end

function Rack.on_closed(player)
  local p = storage.players[player.index]
  if p then p.rack = nil end
end

--- Open racks: rescan (cartridges moved by hand) and rebuild the panel when something changed.
function Rack.refresh_tick()
  for index, p in pairs(storage.players) do
    if p.rack then
      local player = game.get_player(index)
      local block = storage.graph.blocks[p.rack]
      if not (player and player.valid and block) then
        p.rack = nil
      else
        local changed = Registry.scan_rack(block, true)
        local net = Registry.net_of_block(block.id)
        if changed or not net or net.id ~= p.rack_net or net.revision ~= p.rack_rev then build(player, block) end
      end
    end
  end
end

return Rack
