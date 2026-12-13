-- Importer / exporter rules (pure Lua): target side, filters, export amounts, round-robin slices.
-- Sides: 1 = north, 2 = east, 3 = south, 4 = west.
local IO = {}

--- Side of tile (tx, ty) seen from tile (x, y); nil unless edge-adjacent.
function IO.side(x, y, tx, ty)
  local dx, dy = tx - x, ty - y
  if dx == 0 and dy == -1 then return 1 end
  if dx == 1 and dy == 0 then return 2 end
  if dx == 0 and dy == 1 then return 3 end
  if dx == -1 and dy == 0 then return 4 end
  return nil
end

--- `sides` = {[side] = true} where a target exists. Keeps `preferred` when possible.
function IO.pick(sides, preferred)
  if preferred and sides[preferred] then return preferred end
  for s = 1, 4 do if sides[s] then return s end end
  return nil
end

function IO.next_side(sides, current)
  for k = 1, 4 do
    local s = ((current or 0) + k - 1) % 4 + 1
    if sides[s] then return s end
  end
  return nil
end

--- Importer filter: true when `name` passes (no filter set = everything).
function IO.wants(filters, name)
  local any = false
  for _, f in pairs(filters) do
    if f.name then
      any = true
      if f.name == name then return true end
    end
  end
  return not any
end

--- Exporter: list of {name, count} to insert this pass. `have[name]` = count in the target, `net[name]` = in the
--- network. A filter with an amount keeps the target at that amount; without, it pushes. `batch` is shared.
function IO.export_plan(filters, have, net, batch)
  local plan, left = {}, batch
  for _, f in ipairs(filters) do
    if left <= 0 then break end
    if f.name and (net[f.name] or 0) > 0 then
      local want = f.amount and (f.amount - (have[f.name] or 0)) or left
      local n = math.min(want, left, net[f.name])
      if n > 0 then
        plan[#plan + 1] = { name = f.name, count = n }
        left = left - n
      end
    end
  end
  return plan
end

--- Indices (1..n) to serve this tick so that every entry is served once per `cycle` ticks.
--- Returns the indices and the new cursor (index of the last one served).
function IO.slice(n, cursor, cycle)
  local out = {}
  if n == 0 then return out, 0 end
  local per_tick = math.max(1, math.ceil(n / cycle))
  local c = cursor % n
  for _ = 1, math.min(per_tick, n) do
    c = c % n + 1
    out[#out + 1] = c
  end
  return out, c
end

--- Ticks between two slices: with few entries, wait so each one is still served about once per cycle.
function IO.step(n, cycle)
  if n == 0 then return cycle end
  return math.max(1, math.floor(cycle / n))
end

return IO
