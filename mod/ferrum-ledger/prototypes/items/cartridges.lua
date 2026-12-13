-- Storage cartridges: item-with-tags (the tag holds the cartridge id; contents live in storage).
local cfg = require("prototypes.config.cartridges")
local blocks = require("prototypes.config.blocks")
local Retint = require("prototypes.retint")
local Art = require("prototypes.art")

local items = {}
for _, t in ipairs(cfg.tiers) do
  items[#items + 1] = {
    type = "item-with-tags", name = t.item, icons = Art.icons("cartridge-" .. t.key) or Retint.icon(cfg.icon, t.tint),
    subgroup = blocks.subgroup, order = "b" .. t.order, stack_size = 1,
  }
end
data:extend(items)
