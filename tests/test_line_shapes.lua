local T = require("lib.t")
local Shapes = require("prototypes.config.line_shapes")

T.suite("line_shapes")

T.it("maps the 16 neighbour combinations to 16 distinct shapes", function()
  local seen, n = {}, 0
  for mask = 0, 15 do
    local key = Shapes.keys[mask]
    T.truthy(key, "missing shape " .. mask)
    T.eq(seen[key], nil, "duplicate " .. tostring(key))
    seen[key] = true
    n = n + 1
  end
  T.eq(n, 16)
end)

T.it("variation is mask + 1", function()
  T.eq(Shapes.variation(false, false, false, false), 1)
  T.eq(Shapes.variation(true, false, true, false), 6)
  T.eq(Shapes.keys[Shapes.variation(true, false, true, false) - 1], "straight_vertical")
  T.eq(Shapes.keys[Shapes.variation(false, true, false, true) - 1], "straight_horizontal")
  T.eq(Shapes.variation(true, true, true, true), 16)
end)
