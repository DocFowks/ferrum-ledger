-- Ledger Desk terminal: search (internal and translated names), sort, item-group filter, capacity bar, item grid.
-- Clicks withdraw, a held stack is deposited, one button deposits the whole main inventory.
-- Per-player state in storage.players[i].desk = {block, search, sort, descending, group, net, revision, dirty}.
local View = require("scripts.logic.view")
local Registry = require("scripts.net.registry")
local Actions = require("scripts.net.actions")
local Translate = require("scripts.gui.translate")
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
Desk.pstate = pstate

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

local function groups_of(items)
  local out = {}
  for name in pairs(items) do out[name] = prototypes.item[name].group.name end
  return out
end

local function refresh_groups(frame, d, groups_present)
  local drop = find(frame, "ldg_group")
  local entries, selected = { { "ldg-gui.all-groups" } }, 1
  for i, g in ipairs(groups_present) do
    entries[i + 1] = { "item-group-name." .. g }
    if g == d.group then selected = i + 1 end
  end
  if selected == 1 then d.group = nil end
  d.group_list = groups_present
  drop.items = entries
  drop.selected_index = selected
end

function Desk.refresh(player)
  local p = pstate(player)
  local frame = player.gui.screen[ROOT]
  if not (p.desk and frame) then return end
  local d = p.desk
  local net = Registry.net_of_block(d.block)
  d.net, d.revision, d.dirty = net and net.id, net and net.revision, false
  find(frame, "ldg_header").caption = header_caption(net)
  local bar = find(frame, "ldg_bar")
  bar.value = (net and (net.capacity or 0) > 0) and net.used / net.capacity or 0
  local grid = find(frame, "ldg_grid")
  grid.clear()
  if not net then return end
  local items = net.items or {}
  Translate.request(player, items)
  local groups = groups_of(items)
  refresh_groups(frame, d, View.groups(items, groups))
  local list = View.list(items, { search = d.search, sort = d.sort, descending = d.descending, limit = gcfg.max_buttons,
    translations = Translate.known(player.index), group = d.group, groups = groups })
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
  local filler = bar.add({ type = "empty-widget", style = "draggable_space_header" })
  filler.style.horizontally_stretchable = true
  filler.style.height = 24
  filler.drag_target = frame
  bar.add({ type = "sprite-button", style = "frame_action_button", sprite = "utility/close",
    tags = { [TAG] = "close" } })

  local inner = frame.add({ type = "frame", style = "inside_shallow_frame_with_padding", direction = "vertical" })
  inner.add({ type = "label", name = "ldg_header" })
  local progress = inner.add({ type = "progressbar", name = "ldg_bar", tooltip = { "ldg-gui.bar-tip" } })
  progress.style.horizontally_stretchable = true
  local tools = inner.add({ type = "flow", direction = "horizontal" })
  local search = tools.add({ type = "textfield", name = "ldg_search", tags = { [TAG] = "search" },
    tooltip = { "ldg-gui.search-tip" } })
  search.style.width = gcfg.search_width
  local sorts = {}
  for i, s in ipairs(SORTS) do sorts[i] = { "ldg-gui.sort-" .. s } end
  tools.add({ type = "drop-down", name = "ldg_sort", items = sorts, selected_index = 1, tags = { [TAG] = "sort" } })
  tools.add({ type = "sprite-button", name = "ldg_dir", sprite = "utility/speed_up", style = "tool_button",
    tooltip = { "ldg-gui.direction" }, tags = { [TAG] = "direction" } })
  tools.add({ type = "drop-down", name = "ldg_group", items = { { "ldg-gui.all-groups" } }, selected_index = 1,
    tags = { [TAG] = "group" } })
  local actions = inner.add({ type = "flow", direction = "horizontal" })
  actions.add({ type = "button", caption = { "ldg-gui.deposit-cursor" }, tooltip = { "ldg-gui.deposit-cursor-tip" },
    tags = { [TAG] = "deposit" } })
  actions.add({ type = "button", caption = { "ldg-gui.deposit-inventory" }, tooltip = { "ldg-gui.deposit-inventory-tip" },
    tags = { [TAG] = "deposit_inventory" } })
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

--- Runs a terminal action for a player (GUI clicks and the dev command share it). Returns moved, reason.
function Desk.act(player, action, args)
  local net = current_net(player)
  if not net then return 0, "offline" end
  local moved, why = 0, nil
  if action == "direction" then
    local d = pstate(player).desk
    d.descending = not d.descending
  elseif action == "deposit" then
    moved, why = Actions.deposit_stack(net, player.cursor_stack)
  elseif action == "deposit_inventory" then
    moved, why = Actions.deposit_inventory(player, net)
    if moved > 0 then
      player.create_local_flying_text({ text = { "ldg-gui.deposited", moved }, create_at_cursor = true })
    end
  elseif action == "item" then
    moved, why = Actions.withdraw(player, net, args.item, args.mode)
  end
  Desk.refresh(player)
  return moved, why
end

function Desk.on_click(e)
  local el = e.element
  local action = el.valid and el.tags and el.tags[TAG]
  if not action then return end
  local player = game.get_player(e.player_index)
  if action == "close" then Desk.close(player) return end
  if not current_net(player) then return end
  if action == "item" and player.cursor_stack and player.cursor_stack.valid_for_read then action = "deposit" end
  if action ~= "direction" and action ~= "deposit" and action ~= "deposit_inventory" and action ~= "item" then return end
  local _, why = Desk.act(player, action, { item = el.tags.item, mode = click_mode(e) })
  notify(player, why)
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
  local action = el.valid and el.tags and el.tags[TAG]
  if action ~= "sort" and action ~= "group" then return end
  local player = game.get_player(e.player_index)
  local d = pstate(player).desk
  if not d then return end
  if action == "sort" then d.sort = SORTS[el.selected_index] or SORTS[1]
  else d.group = (d.group_list or {})[el.selected_index - 1] end
  Desk.refresh(player)
end

function Desk.on_closed(e)
  if e.element and e.element.valid and e.element.name == ROOT then Desk.close(game.get_player(e.player_index)) end
end

--- A translation arrived: refresh that player's terminal if a search is typed.
function Desk.on_translated(player_index)
  local p = storage.players[player_index]
  if p and p.desk and p.desk.search ~= "" then p.desk.dirty = true end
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

--- Refreshes open terminals whose network changed (revision), vanished or got translations; closes those whose desk is gone.
function Desk.refresh_tick()
  for index, p in pairs(storage.players) do
    if p.desk then
      local player = game.get_player(index)
      local block = storage.graph.blocks[p.desk.block]
      if not (player and player.valid) or not block then
        if player and player.valid then Desk.close(player) else p.desk = nil end
      else
        local net = Registry.net_of_block(p.desk.block)
        if p.desk.dirty or not net or net.id ~= p.desk.net or net.revision ~= p.desk.revision then Desk.refresh(player) end
      end
    end
  end
end

return Desk
