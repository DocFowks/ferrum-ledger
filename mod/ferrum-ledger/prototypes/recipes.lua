local recipes = require("prototypes.config.recipes")

local out = {}
for _, r in ipairs(recipes) do
  local ingredients = {}
  for i, ing in ipairs(r.ingredients) do ingredients[i] = { type = "item", name = ing[1], amount = ing[2] } end
  out[#out + 1] = {
    type = "recipe", name = r.name, enabled = false, energy_required = r.energy,
    ingredients = ingredients, results = { { type = "item", name = r.name, amount = r.count or 1 } },
  }
end
data:extend(out)
