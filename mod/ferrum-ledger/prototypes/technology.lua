local techs = require("prototypes.config.tech")
local ID = require("prototypes.config.identity")
local Art = require("prototypes.art")
local PREFIX = ID.prefix .. "-"

local out = {}
for _, t in ipairs(techs) do
  local effects = {}
  for i, r in ipairs(t.unlocks) do effects[i] = { type = "unlock-recipe", recipe = r } end
  out[#out + 1] = {
    type = "technology", name = t.name, effects = effects,
    icons = Art.icons(t.name:sub(#PREFIX + 1), "technology") or { { icon = t.icon, icon_size = 256 } },
    prerequisites = t.prerequisites,
    unit = { count = t.count, time = t.time, ingredients = t.ingredients },
  }
end
data:extend(out)
