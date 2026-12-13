-- Network topology (pure Lua, no game API). Blocks occupy tiles; two blocks are linked when a tile of one
-- touches a tile of the other by an edge. A network is a connected component of blocks on one surface.
-- State G lives in `storage` in game: plain tables and numbers only.
local Graph = {}

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function key(x, y) return x .. "," .. y end

function Graph.new()
  return { tiles = {}, blocks = {}, nets = {}, next_net = 1 }
end

function Graph.rect_tiles(x, y, w, h)
  local out = {}
  for dx = 0, w - 1 do
    for dy = 0, h - 1 do out[#out + 1] = { x + dx, y + dy } end
  end
  return out
end

--- Tiles covered by an entity bounding box ({left_top = {x, y}, right_bottom = {x, y}}).
function Graph.tiles_from_box(box)
  local eps = 0.01
  local x0, y0 = math.floor(box.left_top.x + eps), math.floor(box.left_top.y + eps)
  local x1, y1 = math.ceil(box.right_bottom.x - eps), math.ceil(box.right_bottom.y - eps)
  return Graph.rect_tiles(x0, y0, math.max(1, x1 - x0), math.max(1, y1 - y0))
end

function Graph.block_at(G, surface, x, y)
  local s = G.tiles[surface]
  return s and s[key(x, y)] or nil
end

local function sorted_keys(set)
  local out = {}
  for k in pairs(set) do out[#out + 1] = k end
  table.sort(out)
  return out
end

--- Ids of the blocks linked to block `b` (sorted).
local function neighbours(G, b)
  local s, found = G.tiles[b.surface], {}
  for _, t in ipairs(b.tiles) do
    for _, d in ipairs(DIRS) do
      local other = s and s[key(t[1] + d[1], t[2] + d[2])]
      if other and other ~= b.id then found[other] = true end
    end
  end
  return sorted_keys(found)
end
Graph.neighbours = function(G, id) return neighbours(G, G.blocks[id]) end

local function new_net(G)
  local id = G.next_net
  G.next_net = id + 1
  G.nets[id] = { id = id, blocks = {}, size = 0 }
  return id
end

local function assign(G, block_id, net_id)
  G.blocks[block_id].net = net_id
  local n = G.nets[net_id]
  n.blocks[block_id] = true
  n.size = n.size + 1
end

--- Adds block {id, surface, tiles, ...}. Returns {net = id, merged = {absorbed net ids}}.
function Graph.add(G, block)
  if G.blocks[block.id] then error("graph: duplicate block " .. tostring(block.id), 2) end
  G.tiles[block.surface] = G.tiles[block.surface] or {}
  local s = G.tiles[block.surface]
  for _, t in ipairs(block.tiles) do
    if s[key(t[1], t[2])] then error("graph: tile occupied " .. key(t[1], t[2]), 2) end
  end
  G.blocks[block.id] = block
  for _, t in ipairs(block.tiles) do s[key(t[1], t[2])] = block.id end

  local nets = {}
  for _, other in ipairs(neighbours(G, block)) do nets[G.blocks[other].net] = true end
  local ids = sorted_keys(nets)
  if #ids == 0 then
    local id = new_net(G)
    assign(G, block.id, id)
    return { net = id, merged = {} }
  end
  local target = ids[1]
  for _, id in ipairs(ids) do
    if G.nets[id].size > G.nets[target].size then target = id end
  end
  local merged = {}
  for _, id in ipairs(ids) do
    if id ~= target then
      merged[#merged + 1] = id
      for _, bid in ipairs(sorted_keys(G.nets[id].blocks)) do assign(G, bid, target) end
      G.nets[id] = nil
    end
  end
  assign(G, block.id, target)
  return { net = target, merged = merged }
end

local function component(G, start, seen)
  local list, queue, head = {}, { start }, 1
  seen[start] = true
  while queue[head] do
    local id = queue[head]
    head = head + 1
    list[#list + 1] = id
    for _, n in ipairs(neighbours(G, G.blocks[id])) do
      if not seen[n] then seen[n] = true; queue[#queue + 1] = n end
    end
  end
  return list
end

--- Removes a block. Returns {old = net id, parts = {net ids now holding its former blocks}}.
--- The largest part keeps the old id (first in parts); a vanished network gives parts = {}.
function Graph.remove(G, id)
  local b = G.blocks[id]
  if not b then return { old = nil, parts = {} } end
  local old = b.net
  local near = neighbours(G, b)
  local s = G.tiles[b.surface]
  for _, t in ipairs(b.tiles) do s[key(t[1], t[2])] = nil end
  G.blocks[id] = nil
  local net = G.nets[old]
  net.blocks[id] = nil
  net.size = net.size - 1
  if net.size == 0 then
    G.nets[old] = nil
    return { old = old, parts = {} }
  end

  local seen, comps = {}, {}
  for _, n in ipairs(near) do
    if not seen[n] then comps[#comps + 1] = component(G, n, seen) end
  end
  if #comps <= 1 then return { old = old, parts = { old } } end

  local keep = 1
  for i, c in ipairs(comps) do if #c > #comps[keep] then keep = i end end
  local parts = { old }
  for i, c in ipairs(comps) do
    if i ~= keep then
      local nid = new_net(G)
      for _, bid in ipairs(c) do
        net.blocks[bid] = nil
        net.size = net.size - 1
        assign(G, bid, nid)
      end
      parts[#parts + 1] = nid
    end
  end
  return { old = old, parts = parts }
end

return Graph
