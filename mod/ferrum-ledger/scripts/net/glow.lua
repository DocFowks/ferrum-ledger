-- Glow overlays: a block whose own art exists (prototypes/config/art.lua) shows its lit animation while its
-- network is online. The overlay is a render object stored on the block (storage), destroyed when off.
local ID = require("prototypes.config.identity")
local art = require("prototypes.config.art")
local bcfg = require("prototypes.config.blocks")

local Glow = {}

local function name_of(kind) return ID.prefix .. "-" .. kind .. "-glow" end -- same as prototypes/art.lua

--- Kinds that have an overlay (art present and a speed configured).
local HAS = {}
for kind, _ in pairs(art.entities) do
  if bcfg[kind] and bcfg[kind].glow_speed then HAS[kind] = true end
end

function Glow.off(block)
  if block.glow and block.glow.valid then block.glow.destroy() end
  block.glow = nil
end

--- Shows or hides a block's overlay. `on` = its network is online.
function Glow.set(block, on)
  if not HAS[block.kind] then return end
  local alive = block.glow and block.glow.valid
  if on and not alive and block.entity and block.entity.valid then
    block.glow = rendering.draw_animation({ animation = name_of(block.kind), target = block.entity,
      surface = block.entity.surface, render_layer = "higher-object-under" })
  elseif not on and alive then
    Glow.off(block)
  end
end

--- Every block of a network follows the network's state.
function Glow.sync(net, blocks)
  if not next(HAS) then return end
  local on = net.state == "online"
  for bid in pairs(net.blocks) do
    local b = blocks[bid]
    if b then Glow.set(b, on) end
  end
end

return Glow
