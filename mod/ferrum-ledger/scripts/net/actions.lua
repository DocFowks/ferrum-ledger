-- Player <-> network transfers. Items only leave their source once the destination took them.
local Ledger = require("scripts.logic.ledger")
local Accept = require("scripts.logic.accept")
local Registry = require("scripts.net.registry")
local ccfg = require("prototypes.config.cartridges")
local acfg = require("prototypes.config.accept")

local Actions = {}

--- Describes a stack for Accept.check.
function Actions.describe(stack)
  local proto = stack.prototype
  local d = { type = proto.type, quality = stack.quality.name, has_data = stack.item ~= nil, health = stack.health }
  if stack.is_ammo then d.ammo, d.magazine = stack.ammo, proto.magazine_size end
  if proto.type == "tool" or proto.type == "repair-tool" then
    d.durability, d.max_durability = stack.durability, proto.get_durability(stack.quality)
  end
  return d
end

local function bump(net) net.revision = (net.revision or 0) + 1 end

--- Moves a whole stack (cursor, inventory slot) into the network. Returns inserted count, or 0 and a reason.
function Actions.deposit_stack(net, stack)
  if net.state ~= "online" then return 0, "offline" end
  if not (stack and stack.valid_for_read) then return 0, "empty" end
  local ok, why = Accept.check(Actions.describe(stack), acfg)
  if not ok then return 0, why end
  local n = Ledger.insert(net, Registry.cart_records(net), ccfg.by_key, stack.name, stack.count)
  if n == 0 then return 0, "full" end
  if n >= stack.count then stack.clear() else stack.count = stack.count - n end
  bump(net)
  return n
end

--- Deposits every accepted stack of the player's main inventory (filtered slots are kept).
--- Returns the item count moved and, when nothing moved, a reason.
function Actions.deposit_inventory(player, net)
  if net.state ~= "online" then return 0, "offline" end
  local inv = player.get_main_inventory()
  if not inv then return 0, "empty" end
  local moved, why = 0, "empty"
  for i = 1, #inv do
    local stack = inv[i]
    if stack.valid_for_read and not inv.get_filter(i) then
      local n, reason = Actions.deposit_stack(net, stack)
      moved = moved + n
      if n == 0 and reason then why = reason end
      if reason == "full" then break end
    end
  end
  if moved > 0 then return moved end
  return 0, why
end

--- Amount for a click mode: "stack" | "half" | "all" | "one".
function Actions.amount(mode, stack_size, available)
  local n = mode == "one" and 1 or mode == "half" and math.ceil(stack_size / 2)
    or mode == "all" and available or stack_size
  return math.min(n, available)
end

--- Withdraws `name` to the player's inventory. Returns the count moved, or 0 and a reason.
function Actions.withdraw(player, net, name, mode)
  if net.state ~= "online" then return 0, "offline" end
  local available = net.items[name] or 0
  if available <= 0 then return 0, "none" end
  local want = Actions.amount(mode, prototypes.item[name].stack_size, available)
  local got = player.insert({ name = name, count = want })
  if got == 0 then return 0, "no_space" end
  Ledger.extract(net, Registry.cart_records(net), name, got)
  bump(net)
  return got
end

return Actions
