-- Importer / exporter settings: item filters (exporter: amount to keep, empty = push), target side, status.
-- Per-player state: storage.players[i].io = block id.
local Io = require("scripts.net.io")
local Registry = require("scripts.net.registry")
local ncfg = require("prototypes.config.network")
local gcfg = require("prototypes.config.gui")
local ID = require("prototypes.config.identity")

local Panel = {}
local ROOT = gcfg.io_root
local TAG = ID.prefix

local function pstate(index)
  local p = storage.players[index]
  if not p then p = {}; storage.players[index] = p end
  return p
end

function Panel.close(player)
  pstate(player.index).io = nil
  local f = player.gui.screen[ROOT]
  if f then f.destroy() end
end

local function status(block)
  local net = Registry.net_of_block(block.id)
  local target = block.target and block.target.valid and block.target or nil
  return { "", net and { "ldg-state." .. (net.state or "no_core") } or { "ldg-gui.no-network" }, "   ",
    target and { "ldg-gui.target", target.localised_name } or { "ldg-gui.no-target" } }
end

function Panel.refresh(player)
  local p = pstate(player.index)
  local frame = player.gui.screen[ROOT]
  local block = p.io and storage.graph.blocks[p.io]
  if not (frame and block) then return end
  frame.ldg_io_inner.ldg_io_status.caption = status(block)
end

function Panel.open(player, block)
  Panel.close(player)
  Io.retarget(block)
  pstate(player.index).io = block.id
  local frame = player.gui.screen.add({ type = "frame", name = ROOT, direction = "vertical",
    caption = block.entity.localised_name })
  frame.auto_center = true
  local inner = frame.add({ type = "frame", name = "ldg_io_inner", style = "inside_shallow_frame_with_padding",
    direction = "vertical" })
  inner.add({ type = "label", name = "ldg_io_status" })
  inner.add({ type = "button", caption = { "ldg-gui.next-target" }, tags = { [TAG] = "io_next" } })
  inner.add({ type = "label", caption = { block.kind == "importer" and "ldg-gui.import-help" or "ldg-gui.export-help" } })
  local grid = inner.add({ type = "table", column_count = block.kind == "exporter" and 2 or 1 })
  for i = 1, ncfg.io.filter_slots do
    local f = block.filters[i] or {}
    grid.add({ type = "choose-elem-button", elem_type = "item", item = f.name, tags = { [TAG] = "io_filter", slot = i } })
    if block.kind == "exporter" then
      local field = grid.add({ type = "textfield", text = f.amount and tostring(f.amount) or "", numeric = true,
        allow_decimal = false, allow_negative = false, tooltip = { "ldg-gui.amount-tip" },
        tags = { [TAG] = "io_amount", slot = i } })
      field.style.width = gcfg.amount_width
    end
  end
  player.opened = frame
  Panel.refresh(player)
end

local function current(player)
  local p = storage.players[player.index]
  return p and p.io and storage.graph.blocks[p.io]
end

--- Sets one filter slot (GUI and dev command). name nil clears; amount nil = push / import everything named.
function Panel.set_filter(block, slot, name, amount)
  if slot < 1 or slot > ncfg.io.filter_slots then return end
  if not name then block.filters[slot] = nil return end
  block.filters[slot] = { name = name, amount = amount }
end

function Panel.on_click(e)
  local el = e.element
  if not (el.valid and el.tags and el.tags[TAG] == "io_next") then return end
  local player = game.get_player(e.player_index)
  local block = current(player)
  if block then Io.retarget(block, true); Panel.refresh(player) end
end

function Panel.on_elem(e)
  local el = e.element
  if not (el.valid and el.tags and el.tags[TAG] == "io_filter") then return end
  local block = current(game.get_player(e.player_index))
  if not block then return end
  local slot = el.tags.slot
  local prev = block.filters[slot]
  Panel.set_filter(block, slot, el.elem_value, prev and prev.amount)
end

function Panel.on_text(e)
  local el = e.element
  if not (el.valid and el.tags and el.tags[TAG] == "io_amount") then return end
  local block = current(game.get_player(e.player_index))
  if not block then return end
  local f = block.filters[el.tags.slot]
  if f then f.amount = tonumber(el.text) end
  if not f then block.filters[el.tags.slot] = { amount = tonumber(el.text) } end -- item chosen next keeps it
end

function Panel.on_closed(e)
  if e.element and e.element.valid and e.element.name == ROOT then Panel.close(game.get_player(e.player_index)) end
end

function Panel.refresh_tick()
  for index, p in pairs(storage.players) do
    if p.io then
      local player = game.get_player(index)
      if not storage.graph.blocks[p.io] then
        if player and player.valid then Panel.close(player) else p.io = nil end
      elseif player and player.valid then
        Panel.refresh(player)
      end
    end
  end
end

return Panel
