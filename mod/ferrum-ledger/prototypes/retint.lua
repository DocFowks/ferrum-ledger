-- Copies a vanilla graphics table and tints every non-shadow layer (placeholder art until the mod's own).
local Retint = {}

local function walk(t, tint)
  if type(t) ~= "table" then return end
  if (t.filename or t.filenames or t.stripes) and not t.draw_as_shadow and not t.draw_as_light then
    t.tint = tint
  end
  for _, v in pairs(t) do walk(v, tint) end
end

function Retint.copy(graphics, tint)
  local g = table.deepcopy(graphics)
  walk(g, tint)
  return g
end

function Retint.icon(path, tint, size)
  return { { icon = path, icon_size = size or 64, tint = tint } }
end

return Retint
