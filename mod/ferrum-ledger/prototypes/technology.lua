local techs = require("prototypes.config.tech")

local out = {}
for _, t in ipairs(techs) do
  local effects = {}
  for i, r in ipairs(t.unlocks) do effects[i] = { type = "unlock-recipe", recipe = r } end
  out[#out + 1] = {
    type = "technology", name = t.name, icon = t.icon, icon_size = 256, effects = effects,
    prerequisites = t.prerequisites,
    unit = { count = t.count, time = t.time, ingredients = t.ingredients },
  }
end
data:extend(out)
