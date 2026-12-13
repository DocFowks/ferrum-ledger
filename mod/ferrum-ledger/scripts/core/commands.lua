-- Dev / test command `/<prefix>-dev <sub> [args]` (admins and RCON only). Output: one JSON line via rcon.print / print.
-- Thin wrappers over the same functions the GUI uses, so RCON scenarios exercise the real paths.
local ID = require("prototypes.config.identity")
local Registry = require("scripts.net.registry")
local Desk = require("scripts.gui.desk")
local Io = require("scripts.net.io")
local IoPanel = require("scripts.gui.io_panel")
local Ledger = require("scripts.logic.ledger")
local ccfg = require("prototypes.config.cartridges")
local GUI_ROOT = require("prototypes.config.gui").root

local Commands = {}
Commands.NAME = ID.prefix .. "-dev"

local function out(e, value)
  local text = type(value) == "table" and helpers.table_to_json(value) or tostring(value)
  if e.player_index then game.get_player(e.player_index).print(text) else rcon.print(text) end
end

local function nets_json()
  local list = {}
  for id, n in pairs(storage.graph.nets) do
    list[#list + 1] = { id = id, state = n.state, size = n.size, cores = #(n.cores or {}), carts = n.carts or {},
      used = n.used, capacity = n.capacity, types_used = n.types_used, items = n.items or {}, revision = n.revision }
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return { nets = list }
end

local SUBS = {
  nets = function(e) out(e, nets_json()) end,
  carts = function(e) out(e, { cartridges = storage.cartridges }) end,
  scan = function(e)
    local n = 0
    for _, b in pairs(storage.graph.blocks) do if b.kind == "rack" and Registry.scan_rack(b) then n = n + 1 end end
    Registry.power_tick()
    out(e, { changed = n })
  end,
  power = function(e) Registry.power_tick(); out(e, nets_json()) end,
  resync = function(e) Registry.resync(); out(e, nets_json()) end,
  -- put|take <net id> <item> <count>: ledger accounting without a player (headless scenarios)
  put = function(e, a)
    local net = storage.graph.nets[tonumber(a[1])]
    if not net then return out(e, { error = "no net" }) end
    local n = Ledger.insert(net, Registry.cart_records(net), ccfg.by_key, a[2], tonumber(a[3]))
    net.revision = (net.revision or 0) + 1
    out(e, { moved = n })
  end,
  take = function(e, a)
    local net = storage.graph.nets[tonumber(a[1])]
    if not net then return out(e, { error = "no net" }) end
    local n = Ledger.extract(net, Registry.cart_records(net), a[2], tonumber(a[3]))
    net.revision = (net.revision or 0) + 1
    out(e, { moved = n })
  end,
  -- withdraw <player> <item> <stack|half|all|one>
  withdraw = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    if not (player and storage.players[player.index] and storage.players[player.index].desk) then
      return out(e, { error = "no open desk" })
    end
    local n, why = Desk.act(player, "item", { item = a[2], mode = a[3] or "stack" })
    out(e, { moved = n, reason = why })
  end,
  -- deposit <player>: the player's cursor stack; deposit-inventory <player>: the main inventory
  deposit = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    if not (player and storage.players[player.index] and storage.players[player.index].desk) then
      return out(e, { error = "no open desk" })
    end
    local n, why = Desk.act(player, "deposit")
    out(e, { moved = n, reason = why })
  end,
  ["deposit-inventory"] = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    if not (player and storage.players[player.index] and storage.players[player.index].desk) then
      return out(e, { error = "no open desk" })
    end
    local n, why = Desk.act(player, "deposit_inventory")
    out(e, { moved = n, reason = why })
  end,
  -- group <player> <item group|all>: the terminal's group filter
  group = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    local p = player and storage.players[player.index]
    if not (p and p.desk) then return out(e, { error = "no open desk" }) end
    p.desk.group = (a[2] ~= "all") and a[2] or nil
    Desk.refresh(player)
    out(e, { group = p.desk.group or "all", groups = p.desk.group_list })
  end,
  -- io <unit> filter <slot> <item|none> [amount] | io <unit> next | io <unit> json | io <unit> open <player>
  io = function(e, a)
    local block = storage.graph.blocks[tonumber(a[1])]
    if not (block and block.filters) then return out(e, { error = "not an importer / exporter" }) end
    local sub = a[2]
    if sub == "filter" then
      IoPanel.set_filter(block, tonumber(a[3]), a[4] ~= "none" and a[4] or nil, tonumber(a[5]))
    elseif sub == "next" then
      Io.retarget(block, true)
    elseif sub == "open" then
      IoPanel.open(game.get_player(tonumber(a[3])), block)
    end
    local t = block.target and block.target.valid and block.target
    out(e, { kind = block.kind, side = block.side, target = t and t.name or nil, filters = block.filters,
      moved = block.moved or 0, arrow = block.arrow and block.arrow.valid or false })
  end,
  -- translations <player>: what the terminal knows (debug)
  translations = function(e, a)
    local t = storage.translations[tonumber(a[1])]
    out(e, { known = t and t.known or {}, pending = t and t.pending or {} })
  end,
  -- open <player> <desk unit_number>
  open = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    local block = storage.graph.blocks[tonumber(a[2])]
    if not (player and block and block.kind == "desk") then return out(e, { error = "bad player or desk" }) end
    Desk.open(player, block)
    out(e, { opened = block.id })
  end,
  search = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    local p = player and storage.players[player.index]
    if not (p and p.desk) then return out(e, { error = "no open desk" }) end
    p.desk.search = a[2] or ""
    local function set_field(el)
      if el.name == "ldg_search" then el.text = p.desk.search end
      for _, c in ipairs(el.children) do set_field(c) end
    end
    local frame = player.gui.screen[GUI_ROOT]
    if frame then set_field(frame) end
    Desk.refresh(player)
    out(e, { search = p.desk.search })
  end,
}

function Commands.run(e)
  if e.player_index then
    local player = game.get_player(e.player_index)
    if not player.admin then player.print({ "ldg-cmd.admin-only" }) return end
  end
  local args = {}
  for w in string.gmatch(e.parameter or "", "%S+") do args[#args + 1] = w end
  local sub = SUBS[table.remove(args, 1) or ""]
  if not sub then return out(e, { error = "subcommands: nets carts scan power resync put take withdraw deposit deposit-inventory group translations io open search" }) end
  sub(e, args)
end

return Commands
