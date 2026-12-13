-- Core power draw and network state (pure Lua). cfg: {base_kw, per_block_kw, per_cartridge_kw, buffer_ticks}.
local Power = {}

local TICKS_PER_SECOND = 60

--- Energy the core consumes per tick (joules), for `blocks` blocks and `carts` cartridges.
function Power.usage_per_tick(cfg, blocks, carts)
  local kw = cfg.base_kw + cfg.per_block_kw * blocks + cfg.per_cartridge_kw * carts
  return kw * 1000 / TICKS_PER_SECOND
end

function Power.buffer(cfg, usage) return usage * cfg.buffer_ticks end

--- "no_core" | "conflict" | "unpowered" | "online"
function Power.state(cores, energy, usage)
  if cores == 0 then return "no_core" end
  if cores > 1 then return "conflict" end
  if energy < usage then return "unpowered" end
  return "online"
end

return Power
