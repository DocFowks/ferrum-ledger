-- Cartridge ownership (pure Lua): one cartridge id counts in one rack only, even if an item was duplicated
-- (editor, cheats). owner[id] = rack id. still_holds(rack, id) tells whether that rack still lists the id.
local Owners = {}

--- Returns the ids `rack` may use (in order, no repeats). `previous` = the rack's former list (released when gone).
function Owners.claim(owner, rack, ids, previous, still_holds)
  local kept, seen = {}, {}
  for _, id in ipairs(ids) do
    if not seen[id] then
      seen[id] = true
      local o = owner[id]
      if o == nil or o == rack or not still_holds(o, id) then
        owner[id] = rack
        kept[#kept + 1] = id
      end
    end
  end
  for _, id in ipairs(previous) do
    if not seen[id] and owner[id] == rack then owner[id] = nil end
  end
  return kept
end

return Owners
