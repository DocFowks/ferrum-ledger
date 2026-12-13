-- Network blocks: names, sizes, look (vanilla sprites recoloured until the mod's own art exists).
local ID = require("prototypes.config.identity")
local P = ID.prefix .. "-"

local AMBER = { r = 1.0, g = 0.72, b = 0.25, a = 1 }
local STEEL = { r = 0.62, g = 0.66, b = 0.72, a = 1 }

return {
  tints = { amber = AMBER, steel = STEEL },
  core = {
    name = P .. "core", size = 2, health = 400,
    source = { type = "accumulator", name = "accumulator" }, -- 2x2 body
    icon = "__base__/graphics/icons/accumulator.png", tint = AMBER,
  },
  line = {
    name = P .. "line", size = 1, health = 60,
    -- pictures: prototypes/config/line_shapes.lua (one variation per neighbour combination)
    icon = "__base__/graphics/icons/copper-cable.png", tint = AMBER,
  },
  rack = {
    name = P .. "rack", size = 1, health = 300, slots = 8,
    source = { type = "container", name = "steel-chest" },
    icon = "__base__/graphics/icons/steel-chest.png", tint = AMBER,
  },
  desk = {
    name = P .. "desk", size = 1, health = 150,
    source = { type = "constant-combinator", name = "constant-combinator" },
    icon = "__base__/graphics/icons/constant-combinator.png", tint = AMBER,
  },
  importer = {
    name = P .. "importer", size = 1, health = 150,
    source = { type = "container", name = "iron-chest" },
    icon = "__base__/graphics/icons/iron-chest.png", tint = { r = 0.45, g = 0.9, b = 0.5, a = 1 },
  },
  exporter = {
    name = P .. "exporter", size = 1, health = 150,
    source = { type = "container", name = "iron-chest" },
    icon = "__base__/graphics/icons/iron-chest.png", tint = { r = 1.0, g = 0.45, b = 0.35, a = 1 },
  },
  io_kinds = { importer = true, exporter = true },
  order = { "core", "line", "rack", "desk", "importer", "exporter" }, -- item-subgroup order
  subgroup = P .. "ledger",
}
