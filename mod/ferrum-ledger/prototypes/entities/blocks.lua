-- Network blocks: core (electric energy interface), line (cable), rack (cartridge container), desk (terminal).
local cfg = require("prototypes.config.blocks")
local Shapes = require("prototypes.config.line_shapes")
local Retint = require("prototypes.retint")

local function line_pictures()
  local sprites = data.raw[Shapes.source.type][Shapes.source.name].connection_sprites
  local out = {}
  for mask = 0, 15 do out[mask + 1] = Retint.copy(sprites[Shapes.keys[mask]][1], cfg.line.tint) end
  return out
end

local function box(size)
  local h = size / 2 - 0.1
  return { { -h, -h }, { h, h } }
end

local function src(def) return data.raw[def.source.type][def.source.name] end

local function common(def, extra)
  local proto = {
    name = def.name,
    icons = Retint.icon(def.icon, def.tint),
    flags = { "placeable-player", "player-creation" },
    minable = { mining_time = 0.3, result = def.name },
    max_health = def.health,
    collision_box = box(def.size),
    selection_box = { { -def.size / 2, -def.size / 2 }, { def.size / 2, def.size / 2 } },
    corpse = "small-remnants",
    open_sound = data.raw[cfg.rack.source.type][cfg.rack.source.name].open_sound,
    close_sound = data.raw[cfg.rack.source.type][cfg.rack.source.name].close_sound,
  }
  for k, v in pairs(extra) do proto[k] = v end
  return proto
end

data:extend({
  common(cfg.core, {
    type = "electric-energy-interface",
    corpse = "medium-remnants",
    gui_mode = "none",
    energy_source = { type = "electric", usage_priority = "secondary-input", buffer_capacity = "1MJ",
      input_flow_limit = "10MW", output_flow_limit = "0W" },
    energy_usage = "0W",
    energy_production = "0W",
    picture = Retint.copy(src(cfg.core).chargable_graphics.picture, cfg.core.tint),
  }),
  common(cfg.line, {
    type = "simple-entity-with-owner",
    render_layer = "floor-mechanics",
    pictures = line_pictures(),
    random_variation_on_create = false,
  }),
  common(cfg.rack, {
    type = "container",
    inventory_size = cfg.rack.slots,
    inventory_type = "normal",
    picture = Retint.copy(src(cfg.rack).picture, cfg.rack.tint),
  }),
  common(cfg.desk, {
    type = "simple-entity-with-owner",
    picture = Retint.copy(src(cfg.desk).sprites.north, cfg.desk.tint),
  }),
  common(cfg.importer, {
    type = "simple-entity-with-owner",
    picture = Retint.copy(src(cfg.importer).picture, cfg.importer.tint),
  }),
  common(cfg.exporter, {
    type = "simple-entity-with-owner",
    picture = Retint.copy(src(cfg.exporter).picture, cfg.exporter.tint),
  }),
})

data:extend({ { type = "item-subgroup", name = cfg.subgroup, group = "logistics", order = "b-ldg" } })

local items = {}
for i, key in ipairs(cfg.order) do
  local def = cfg[key]
  items[#items + 1] = {
    type = "item", name = def.name, icons = Retint.icon(def.icon, def.tint),
    subgroup = cfg.subgroup, order = "a" .. i, place_result = def.name, stack_size = 50,
  }
end
data:extend(items)
