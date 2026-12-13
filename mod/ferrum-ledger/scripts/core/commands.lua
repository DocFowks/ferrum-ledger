-- Dev / test command `/<prefix>-dev <sub> [args]` (admins and RCON only). Output: one JSON line via rcon.print / print.
-- Thin wrappers over the same functions the GUI uses, so RCON scenarios exercise the real paths.
local ID = require("prototypes.config.identity")
local Registry = require("scripts.net.registry")
local Actions = require("scripts.net.actions")
local Desk = require("scripts.gui.desk")
local Ledger = require("scripts.logic.ledger")
local ccfg = require("prototypes.config.cartridges")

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
    local block = player and storage.players[player.index] and storage.players[player.index].desk
    local net = block and Registry.net_of_block(block.block)
    if not net then return out(e, { error = "no open desk" }) end
    local n, why = Actions.withdraw(player, net, a[2], a[3] or "stack")
    Desk.refresh(player)
    out(e, { moved = n, reason = why })
  end,
  -- deposit <player>: the player's cursor stack
  deposit = function(e, a)
    local player = game.get_player(tonumber(a[1]))
    local block = player and storage.players[player.index] and storage.players[player.index].desk
    local net = block and Registry.net_of_block(block.block)
    if not net then return out(e, { error = "no open desk" }) end
    local n, why = Actions.deposit_stack(net, player.cursor_stack)
    Desk.refresh(player)
    out(e, { moved = n, reason = why })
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
  if not sub then return out(e, { error = "subcommands: nets carts scan power resync put take withdraw deposit open search" }) end
  sub(e, args)
end

return Commands
