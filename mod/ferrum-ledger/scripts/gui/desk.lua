-- Ledger Desk terminal: search, sort, item grid; clicks withdraw, a held stack is deposited.
-- Per-player state in storage.players[i].desk = {block, search, sort, descending, net, revision}.
local View = require("scripts.logic.view")
local Registry = require("scripts.net.registry")
local Actions = require("scripts.net.actions")
local gcfg = require("prototypes.config.gui")
local ID = require("prototypes.config.identity")

local Desk = {}

local ROOT = gcfg.root
local TAG = ID.prefix             -- element tag key: tags[TAG] = action
local SORTS = { "name", "count" } -- dropdown order

local function pstate(player)
  local p = storage.players[player.index]
  if not p then p = {}; storage.players[player.index] = p end
  return p
end

local function find(root, name)
  if root.name == name then return root end
  for _, child in ipairs(root.children) do
    local hit = find(child, name)
    if hit then return hit end
  end
end

function Desk.close(player)
  local p = pstate(player)
  p.desk = nil
  local frame = player.gui.screen[ROOT]
  if frame then frame.destroy() end
end

local function header_caption(net)
  if not net then return { "ldg-gui.no-network" } end
  return { "", { "ldg-state." .. (net.state or "no_core") }, "   ",
    { "ldg-gui.capacity", net.used or 0, net.capacity or 0, net.types_used or 0, net.types_capacity or 0 } }
end

function Desk.refresh(player)
  local p = pstate(player)
  local frame = player.gui.screen[ROOT]
  if not (p.desk and frame) then return end
  local net = Registry.net_of_block(p.desk.block)
  p.desk.net, p.desk.revision = net and net.id, net and net.revision
  find(frame, "ldg_header").caption = header_caption(net)
  local grid = find(frame, "ldg_grid")
  grid.clear()
  if not net then return end
  local list = View.list(net.items or {}, { search = p.desk.search, sort = p.desk.sort,
    descending = p.desk.descending, limit = gcfg.max_buttons })
  for _, e in ipairs(list) do
    grid.add({ type = "sprite-button", sprite = "item/" .. e.name, number = e.count, style = "slot_button",
      elem_tooltip = { type = "item", name = e.name }, tags = { [TAG] = "item", item = e.name } })
  end
end

function Desk.open(player, block)
  Desk.close(player)
  local p = pstate(player)
  p.desk = { block = block.id, search = "", sort = SORTS[1], descending = false }
  local frame = player.gui.screen.add({ type = "frame", name = ROOT, direction = "vertical" })
  frame.auto_center = true
  local bar = frame.add({ type = "flow", direction = "horizontal" })
  bar.drag_target = frame
  bar.add({ type = "label", caption = { "ldg-gui.title" }, style = "frame_title", ignored_by_interaction = true })
  local filler = bar.add({ type = "empty-widget", style = "draggable_space_header", ignored_by_interaction = false })
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  filler.drag_target = frame
  bar.add({ type = "sprite-button", style = "frame_action_button", sprite = "utility/close",
    tags = { [TAG] = "close" } })

  local inner = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  inner.add({ type = "label", name = "ldg_header" })
  local tools = inner.add({ type = "flow", direction = "horizontal" })
  local search = tools.add({ type = "textfield", name = "ldg_search", tags = { [TAG] = "search" } })
  search.style.width = gcfg.search_width
  local items = {}
  for i, s in ipairs(SORTS) do items[i] = { "ldg-gui.sort-" .. s } end
  tools.add({ type = "drop-down", name = "ldg_sort", items = items, selected_index = 1, tags = { [TAG] = "sort" } })
  tools.add({ type = "sprite-button", name = "ldg_dir", sprite = "utility/speed_up", style = "tool_button",
    tooltip = { "ldg-gui.direction" }, tags = { [TAG] = "direction" } })
  tools.add({ type = "button", caption = { "ldg-gui.deposit-cursor" }, tooltip = { "ldg-gui.deposit-cursor-tip" },
    tags = { [TAG] = "deposit" } })
  local scroll = inner.add({ type = "scroll-pane", vertical_scroll_policy = "auto-and-reserve-space" })
  scroll.style.height = gcfg.grid_height
  local slots = scroll.add({ type = "frame", style = "slot_button_deep_frame" })
  slots.add({ type = "table", name = "ldg_grid", column_count = gcfg.columns, style = "filter_slot_table" })
  player.opened = frame
  Desk.refresh(player)
end

local function notify(player, reason)
  if reason then player.create_local_flying_text({ text = { "ldg-reject." .. reason }, create_at_cursor = true }) end
end

local function current_net(player)
  local p = pstate(player)
  return p.desk and Registry.net_of_block(p.desk.block)
end

local function click_mode(e)
  if e.button == defines.mouse_button_type.right then return "half" end
  if e.shift then return "all" end
  if e.control then return "one" end
  return "stack"
end

function Desk.on_click(e)
  local el = e.element
  local action = el.valid and el.tags and el.tags[TAG]
  if not action then return end
  local player = game.get_player(e.player_index)
  if action == "close" then Desk.close(player) return end
  local net = current_net(player)
  if not net then return end
  if action == "direction" then
    local p = pstate(player)
    p.desk.descending = not p.desk.descending
  elseif action == "deposit" or (action == "item" and player.cursor_stack and player.cursor_stack.valid_for_read) then
    local _, why = Actions.deposit_stack(net, player.cursor_stack)
    notify(player, why)
  elseif action == "item" then
    local _, why = Actions.withdraw(player, net, el.tags.item, click_mode(e))
    notify(player, why)
  else
    return
  end
  Desk.refresh(player)
end

function Desk.on_text(e)
  local el = e.element
  if not (el.valid and el.tags and el.tags[TAG] == "search") then return end
  local player = game.get_player(e.player_index)
  local p = pstate(player)
  if p.desk then p.desk.search = el.text; Desk.refresh(player) end
end

function Desk.on_selection(e)
  local el = e.element
  if not (el.valid and el.tags and el.tags[TAG] == "sort") then return end
  local player = game.get_player(e.player_index)
  local p = pstate(player)
  if p.desk then p.desk.sort = SORTS[el.selected_index] or SORTS[1]; Desk.refresh(player) end
end

function Desk.on_closed(e)
  if e.element and e.element.valid and e.element.name == ROOT then Desk.close(game.get_player(e.player_index)) end
end

--- Custom input linked to open-gui: opens the terminal of the selected desk.
function Desk.on_open_input(e)
  local player = game.get_player(e.player_index)
  local entity = player.selected
  local block = Registry.block_of(entity)
  if not (block and block.kind == "desk") then return end
  if not player.can_reach_entity(entity) then
    player.create_local_flying_text({ text = { "cant-reach" }, create_at_cursor = true })
    return
  end
  Desk.open(player, block)
end

--- Refreshes open terminals whose network changed (revision) or vanished; closes those whose desk is gone.
function Desk.refresh_tick()
  for index, p in pairs(storage.players) do
    if p.desk then
      local player = game.get_player(index)
      local block = storage.graph.blocks[p.desk.block]
      if not (player and player.valid) or not block then
        if player and player.valid then Desk.close(player) else p.desk = nil end
      else
        local net = Registry.net_of_block(p.desk.block)
        if not net or net.id ~= p.desk.net or net.revision ~= p.desk.revision then Desk.refresh(player) end
      end
    end
  end
end

return Desk
