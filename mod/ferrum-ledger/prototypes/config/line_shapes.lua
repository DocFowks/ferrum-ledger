-- Ledger Line shapes: graphics_variation = mask + 1, mask bits N=1 E=2 S=4 W=8 (a neighbour block on that side).
-- Placeholder art = vanilla heat-pipe connection sprites (keys below), recoloured.
local Shapes = {
  bits = { n = 1, e = 2, s = 4, w = 8 },
  source = { type = "heat-pipe", name = "heat-pipe" },
  keys = {
    [0] = "single", [1] = "ending_up", [2] = "ending_right", [3] = "corner_right_up",
    [4] = "ending_down", [5] = "straight_vertical", [6] = "corner_right_down", [7] = "t_right",
    [8] = "ending_left", [9] = "corner_left_up", [10] = "straight_horizontal", [11] = "t_up",
    [12] = "corner_left_down", [13] = "t_left", [14] = "t_down", [15] = "cross",
  },
}

--- Variation index (1..16) from the four neighbour flags.
function Shapes.variation(n, e, s, w)
  local b = Shapes.bits
  return (n and b.n or 0) + (e and b.e or 0) + (s and b.s or 0) + (w and b.w or 0) + 1
end

return Shapes
