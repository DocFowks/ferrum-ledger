-- Storage cartridges (drives). items = max item count, types = max distinct item names.
local ID = require("prototypes.config.identity")
local P = ID.prefix .. "-"

local tiers = {
  { key = "t1", items = 4000, types = 16, tint = { r = 0.85, g = 0.65, b = 0.35, a = 1 } },
  { key = "t2", items = 16000, types = 32, tint = { r = 0.45, g = 0.75, b = 0.95, a = 1 } },
  { key = "t3", items = 64000, types = 64, tint = { r = 0.95, g = 0.45, b = 0.35, a = 1 } },
  { key = "t4", items = 256000, types = 128, tint = { r = 0.75, g = 0.5, b = 0.95, a = 1 } },
}
local by_key, by_item = {}, {}
for i, t in ipairs(tiers) do
  t.item = P .. "cartridge-" .. t.key
  t.order = i
  by_key[t.key] = t
  by_item[t.item] = t
end

return {
  tiers = tiers,
  by_key = by_key,    -- the shape Ledger expects: by_key[tier] = {items, types}
  by_item = by_item,
  icon = "__base__/graphics/icons/battery.png",
  tag = P:gsub("-", "_") .. "id", -- item tag holding the cartridge id
}
