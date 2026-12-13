local T = require("lib.t")
local Graph = require("scripts.logic.graph")

T.suite("graph")

local function blk(id, x, y, w, h, surface)
  return { id = id, surface = surface or 1, tiles = Graph.rect_tiles(x, y, w or 1, h or 1) }
end

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

T.it("rect_tiles lists every tile of a box", function()
  T.eq(#Graph.rect_tiles(0, 0, 2, 2), 4)
  T.eq(#Graph.rect_tiles(-3, 5, 1, 1), 1)
end)

T.it("tiles_from_box floors a 2x2 entity box to 4 tiles", function()
  local tiles = Graph.tiles_from_box({ left_top = { x = 9.1, y = -0.9 }, right_bottom = { x = 10.9, y = 0.9 } })
  T.eq(#tiles, 4)
  T.eq(tiles[1][1], 9); T.eq(tiles[1][2], -1)
end)

T.it("an isolated block forms its own network", function()
  local G = Graph.new()
  local r = Graph.add(G, blk(1, 0, 0))
  T.truthy(r.net)
  T.eq(G.blocks[1].net, r.net)
  T.eq(G.nets[r.net].size, 1)
end)

T.it("orthogonal neighbours join, diagonals do not", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0)).net
  T.eq(Graph.add(G, blk(2, 1, 0)).net, a)
  T.truthy(Graph.add(G, blk(3, 2, 1)).net ~= a, "diagonal must not connect")
end)

T.it("surfaces are separate", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0, 1, 1, 1)).net
  T.truthy(Graph.add(G, blk(2, 1, 0, 1, 1, 2)).net ~= a)
end)

T.it("a bridge merges two networks, the larger keeps its id", function()
  local G = Graph.new()
  local big = Graph.add(G, blk(1, 0, 0)).net
  Graph.add(G, blk(2, 1, 0)); Graph.add(G, blk(3, 2, 0))
  local small = Graph.add(G, blk(4, 4, 0)).net
  local r = Graph.add(G, blk(5, 3, 0))
  T.eq(r.net, big)
  T.same(r.merged, { small })
  T.eq(G.nets[small], nil)
  T.eq(G.nets[big].size, 5)
  T.eq(G.blocks[4].net, big)
end)

T.it("multi-tile blocks connect through any edge tile", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0, 2, 2)).net
  T.eq(Graph.add(G, blk(2, 1, 2)).net, a)
end)

T.it("removing a middle block splits, the larger part keeps the id", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0)).net
  Graph.add(G, blk(2, 1, 0)); Graph.add(G, blk(3, 2, 0)); Graph.add(G, blk(4, 3, 0)); Graph.add(G, blk(5, 4, 0))
  -- 1 - 2 [3] 4 - 5 plus a tail on the left: make left bigger
  Graph.add(G, blk(6, -1, 0))
  local r = Graph.remove(G, 3)
  T.eq(r.old, a)
  T.eq(#r.parts, 2)
  T.eq(G.blocks[1].net, a)
  T.eq(G.blocks[2].net, a)
  T.truthy(G.blocks[4].net ~= a)
  T.eq(G.blocks[4].net, G.blocks[5].net)
  T.eq(G.nets[a].size, 3)
  T.eq(G.nets[G.blocks[4].net].size, 2)
  T.eq(G.blocks[3], nil)
  T.eq(Graph.block_at(G, 1, 2, 0), nil)
end)

T.it("removing the last block deletes the network", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0)).net
  local r = Graph.remove(G, 1)
  T.eq(r.old, a); T.eq(#r.parts, 0)
  T.eq(G.nets[a], nil)
  T.eq(count(G.nets), 0)
end)

T.it("removing a leaf keeps one network", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0)).net
  Graph.add(G, blk(2, 1, 0))
  local r = Graph.remove(G, 2)
  T.same(r.parts, { a })
  T.eq(G.nets[a].size, 1)
end)

T.it("a loop does not split", function()
  local G = Graph.new()
  local a
  for i, p in ipairs({ { 0, 0 }, { 1, 0 }, { 1, 1 }, { 0, 1 } }) do a = Graph.add(G, blk(i, p[1], p[2])).net end
  local r = Graph.remove(G, 2)
  T.same(r.parts, { a })
  T.eq(G.nets[a].size, 3)
end)

T.it("refuses overlapping or duplicate blocks", function()
  local G = Graph.new()
  Graph.add(G, blk(1, 0, 0))
  T.raises(function() Graph.add(G, blk(1, 5, 5)) end, "duplicate")
  T.raises(function() Graph.add(G, blk(2, 0, 0)) end, "occupied")
end)

T.it("network ids are never reused", function()
  local G = Graph.new()
  local a = Graph.add(G, blk(1, 0, 0)).net
  Graph.remove(G, 1)
  T.truthy(Graph.add(G, blk(2, 0, 0)).net ~= a)
end)
