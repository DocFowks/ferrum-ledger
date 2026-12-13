-- Recipes (base-game ingredients). result_count defaults to 1.
local ID = require("prototypes.config.identity")
local P = ID.prefix .. "-"
return {
  { name = P .. "core", energy = 10, ingredients = { { "steel-plate", 20 }, { "advanced-circuit", 10 }, { "electronic-circuit", 20 } } },
  { name = P .. "line", energy = 0.5, count = 2, ingredients = { { "iron-plate", 1 }, { "copper-cable", 2 } } },
  { name = P .. "rack", energy = 5, ingredients = { { "steel-plate", 10 }, { "electronic-circuit", 10 }, { "steel-chest", 1 } } },
  { name = P .. "desk", energy = 5, ingredients = { { "steel-plate", 5 }, { "electronic-circuit", 10 }, { "advanced-circuit", 5 } } },
  { name = P .. "importer", energy = 5, ingredients = { { "steel-plate", 5 }, { "fast-inserter", 2 }, { "advanced-circuit", 2 } } },
  { name = P .. "exporter", energy = 5, ingredients = { { "steel-plate", 5 }, { "fast-inserter", 2 }, { "advanced-circuit", 2 } } },
  { name = P .. "cartridge-t1", energy = 5, ingredients = { { "advanced-circuit", 2 }, { "plastic-bar", 4 }, { "steel-plate", 2 } } },
  { name = P .. "cartridge-t2", energy = 10, ingredients = { { "advanced-circuit", 8 }, { "plastic-bar", 8 }, { "steel-plate", 4 } } },
  { name = P .. "cartridge-t3", energy = 15, ingredients = { { "processing-unit", 4 }, { "plastic-bar", 8 }, { "steel-plate", 4 } } },
  { name = P .. "cartridge-t4", energy = 20, ingredients = { { "processing-unit", 16 }, { "low-density-structure", 4 } } },
}
