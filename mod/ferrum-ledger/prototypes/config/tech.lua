-- Technologies. No numeric suffix in names (Factorio reads "<name>-3" as level 3).
local ID = require("prototypes.config.identity")
local P = ID.prefix .. "-"
local RG = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 } }
local RGB = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "chemical-science-pack", 1 } }
local RGBY = { { "automation-science-pack", 1 }, { "logistic-science-pack", 1 }, { "chemical-science-pack", 1 },
  { "utility-science-pack", 1 } }
return {
  { name = P .. "ledger-networks", icon = "__base__/graphics/technology/advanced-circuit.png", count = 250, time = 30,
    ingredients = RG, prerequisites = { "advanced-circuit" },
    unlocks = { P .. "core", P .. "line", P .. "rack", P .. "desk", P .. "cartridge-t1" } },
  { name = P .. "ledger-flow", icon = "__base__/graphics/technology/logistics-2.png", count = 300, time = 30,
    ingredients = RG, prerequisites = { P .. "ledger-networks", "logistics-2" },
    unlocks = { P .. "cartridge-t2" } },  -- importer / exporter join in M3
  { name = P .. "dense-cartridges", icon = "__base__/graphics/technology/processing-unit.png", count = 300, time = 30,
    ingredients = RGB, prerequisites = { P .. "ledger-flow", "chemical-science-pack" },
    unlocks = { P .. "cartridge-t3" } },
  { name = P .. "vast-cartridges", icon = "__base__/graphics/technology/low-density-structure.png", count = 500, time = 45,
    ingredients = RGBY, prerequisites = { P .. "dense-cartridges", "utility-science-pack" },
    unlocks = { P .. "cartridge-t4" } },
}
