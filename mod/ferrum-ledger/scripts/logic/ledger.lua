-- Item accounting over a network's cartridges (pure Lua). A cartridge is {tier, items = {[name] = n}, total, types};
-- `tiers[tier] = {items = max items, types = max types}`. `net` caches totals, kept in step incrementally.
local Ledger = {}

function Ledger.new_cartridge(tier)
  return { tier = tier, items = {}, total = 0, types = 0 }
end

--- Full recount of the network cache from its cartridges (on cartridge list changes only).
function Ledger.recount(net, carts, tiers)
  local items, used, cap, types_used, types_cap = {}, 0, 0, 0, 0
  for _, c in ipairs(carts) do
    local t = tiers[c.tier]
    cap = cap + t.items
    types_cap = types_cap + t.types
    used = used + c.total
    types_used = types_used + c.types
    for name, n in pairs(c.items) do items[name] = (items[name] or 0) + n end
  end
  net.items, net.used, net.capacity, net.types_used, net.types_capacity = items, used, cap, types_used, types_cap
  return net
end

local function put(net, c, name, n, room)
  local k = math.min(n, room)
  if k <= 0 then return 0 end
  if not c.items[name] then
    c.types = c.types + 1
    net.types_used = net.types_used + 1
    c.items[name] = 0
  end
  c.items[name] = c.items[name] + k
  c.total = c.total + k
  net.items[name] = (net.items[name] or 0) + k
  net.used = net.used + k
  return k
end

--- Inserts up to n of `name`. Cartridges already holding it first, then cartridges with a free type.
function Ledger.insert(net, carts, tiers, name, n)
  if not n or n <= 0 then return 0 end
  local done = 0
  for _, c in ipairs(carts) do
    if done >= n then break end
    if c.items[name] then done = done + put(net, c, name, n - done, tiers[c.tier].items - c.total) end
  end
  for _, c in ipairs(carts) do
    if done >= n then break end
    local t = tiers[c.tier]
    if not c.items[name] and c.types < t.types then done = done + put(net, c, name, n - done, t.items - c.total) end
  end
  return done
end

--- Extracts up to n of `name`, smallest holders first (frees type slots).
function Ledger.extract(net, carts, name, n)
  if not n or n <= 0 then return 0 end
  local holders = {}
  for i, c in ipairs(carts) do
    if c.items[name] then holders[#holders + 1] = { c = c, i = i } end
  end
  table.sort(holders, function(a, b)
    local na, nb = a.c.items[name], b.c.items[name]
    if na ~= nb then return na < nb end
    return a.i < b.i
  end)
  local done = 0
  for _, h in ipairs(holders) do
    if done >= n then break end
    local c = h.c
    local k = math.min(n - done, c.items[name])
    c.items[name] = c.items[name] - k
    c.total = c.total - k
    if c.items[name] == 0 then
      c.items[name] = nil
      c.types = c.types - 1
      net.types_used = net.types_used - 1
    end
    done = done + k
  end
  if done > 0 then
    local left = (net.items[name] or 0) - done
    net.items[name] = left > 0 and left or nil
    net.used = net.used - done
  end
  return done
end

function Ledger.summary(c, tiers)
  local t = tiers[c.tier]
  return { items = c.total, items_max = t.items, types = c.types, types_max = t.types }
end

return Ledger
