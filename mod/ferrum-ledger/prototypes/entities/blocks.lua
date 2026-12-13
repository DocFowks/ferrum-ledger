-- Network blocks: core (electric energy interface), line (cable), rack (cartridge container), desk (terminal).
local cfg = require("prototypes.config.blocks")
local Shapes = require("prototypes.config.line_shapes")
local Retint = require("prototypes.retint")
local Art = require("prototypes.art")

local function line_pictures()
  local own = Art.line_pictures()
  if own then return own end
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

local KIND = {} -- prototype name -> block key ("core", "rack"...), the key of its art
for _, key in ipairs(cfg.order) do KIND[cfg[key].name] = key end

local function look(def, vanilla) return Art.picture(KIND[def.name]) or Retint.copy(vanilla, def.tint) end
local function icons(def) return Art.icons(KIND[def.name]) or Retint.icon(def.icon, def.tint) end

local function corpse(r)
  local anim = Art.remnants(r.art)
  if not anim then return r.fallback end
  local c = table.deepcopy(data.raw.corpse[r.fallback])
  c.name, c.animation = r.name, anim
  data:extend({ c })
  return r.name
end
local CORPSE = { small = corpse(cfg.remnants.small), large = corpse(cfg.remnants.large) }

local function common(def, extra)
  local proto = {
    name = def.name,
    icons = icons(def),
    flags = { "placeable-player", "player-creation" },
    minable = { mining_time = 0.3, result = def.name },
    max_health = def.health,
    collision_box = box(def.size),
    selection_box = { { -def.size / 2, -def.size / 2 }, { def.size / 2, def.size / 2 } },
    corpse = CORPSE.small,
    open_sound = data.raw[cfg.rack.source.type][cfg.rack.source.name].open_sound,
    close_sound = data.raw[cfg.rack.source.type][cfg.rack.source.name].close_sound,
  }
  for k, v in pairs(extra) do proto[k] = v end
  return proto
end

data:extend({
  common(cfg.core, {
    type = "electric-energy-interface",
    corpse = CORPSE.large,
    gui_mode = "none",
    energy_source = { type = "electric", usage_priority = "secondary-input", buffer_capacity = "1MJ",
      input_flow_limit = "10MW", output_flow_limit = "0W" },
    energy_usage = "0W",
    energy_production = "0W",
    picture = look(cfg.core, src(cfg.core).chargable_graphics.picture),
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
    picture = look(cfg.rack, src(cfg.rack).picture),
  }),
  common(cfg.desk, {
    type = "simple-entity-with-owner",
    picture = look(cfg.desk, src(cfg.desk).sprites.north),
  }),
  common(cfg.importer, {
    type = "simple-entity-with-owner",
    picture = look(cfg.importer, src(cfg.importer).picture),
  }),
  common(cfg.exporter, {
    type = "simple-entity-with-owner",
    picture = look(cfg.exporter, src(cfg.exporter).picture),
  }),
})

-- glow overlays (played by scripts/net/glow.lua while the network is online)
local overlays = {}
for _, key in ipairs(cfg.order) do
  local a = cfg[key].glow_speed and Art.overlay(key, cfg[key].glow_speed)
  if a then overlays[#overlays + 1] = a end
end
if #overlays > 0 then data:extend(overlays) end

local group_icons = Art.icons(cfg.group.art)
if group_icons then
  data:extend({ { type = "item-group", name = cfg.group.name, order = cfg.group.order, icons = group_icons } })
end
data:extend({ { type = "item-subgroup", name = cfg.subgroup, group = group_icons and cfg.group.name or cfg.group.fallback,
  order = "b-ldg" } })

local items = {}
for i, key in ipairs(cfg.order) do
  local def = cfg[key]
  items[#items + 1] = {
    type = "item", name = def.name, icons = icons(def),
    subgroup = cfg.subgroup, order = "a" .. i, place_result = def.name, stack_size = 50,
  }
end
data:extend(items)
