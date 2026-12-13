-- Which item stacks the network takes (pure Lua). `desc` describes a stack:
-- {type, quality, has_data, health, ammo?, magazine?, durability?, max_durability?}.
-- Returns true, or false and a reason key (locale: ldg-reject.<reason>).
local Accept = {}

function Accept.check(desc, cfg)
  if cfg.rejected_types[desc.type] then return false, "type" end
  -- wear first: the engine reports a damaged item as carrying data too, the wear reason is the useful one
  if desc.health and desc.health < 1 then return false, "damaged" end
  if desc.ammo and desc.magazine and desc.ammo < desc.magazine then return false, "partial" end
  if desc.durability and desc.max_durability and desc.durability < desc.max_durability then return false, "partial" end
  if desc.has_data then return false, "data" end
  if desc.quality ~= cfg.quality then return false, "quality" end
  return true
end

return Accept
