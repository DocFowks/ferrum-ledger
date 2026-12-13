local T = require("lib.t")
local IO = require("scripts.logic.io")

T.suite("io")

T.it("side of a neighbour tile: N=1 E=2 S=3 W=4, diagonals and self are none", function()
  T.eq(IO.side(0, 0, 0, -1), 1); T.eq(IO.side(0, 0, 1, 0), 2)
  T.eq(IO.side(0, 0, 0, 1), 3); T.eq(IO.side(0, 0, -1, 0), 4)
  T.eq(IO.side(0, 0, 1, 1), nil); T.eq(IO.side(0, 0, 0, 0), nil)
end)

T.it("pick keeps the preferred side when it has a target, else the first side that has one", function()
  T.eq(IO.pick({ [2] = true, [4] = true }, 4), 4)
  T.eq(IO.pick({ [2] = true, [4] = true }, 1), 2)
  T.eq(IO.pick({}, 1), nil)
end)

T.it("next side cycles through sides that have a target", function()
  T.eq(IO.next_side({ [1] = true, [3] = true }, 1), 3)
  T.eq(IO.next_side({ [1] = true, [3] = true }, 3), 1)
  T.eq(IO.next_side({ [2] = true }, 2), 2)
  T.eq(IO.next_side({}, 2), nil)
end)

T.it("import filter: none set means everything", function()
  T.truthy(IO.wants({}, "coal"))
  T.truthy(IO.wants({ { name = "coal" } }, "coal"))
  T.eq(IO.wants({ { name = "coal" } }, "iron-ore"), false)
  T.truthy(IO.wants({ {}, {} }, "x"), "empty slots count as no filter")
end)

T.it("export plan keeps stock up to the amount, bounded by the network and the batch", function()
  local filters = { { name = "a", amount = 100 }, { name = "b", amount = 50 }, { name = "c" } }
  local have = { a = 30, b = 80, c = 0 }
  local net = { a = 1000, b = 1000, c = 7 }
  local plan = IO.export_plan(filters, have, net, 40)
  T.eq(#plan, 1)                                     -- b already above its amount; batch used up by a
  T.eq(plan[1].name, "a"); T.eq(plan[1].count, 40)   -- wants 70, batch 40
end)

T.it("export plan: no amount = push what the batch and network allow; batch is shared", function()
  local plan = IO.export_plan({ { name = "c" }, { name = "d" } }, {}, { c = 7, d = 100 }, 40)
  T.eq(plan[1].count, 7)
  T.eq(plan[2].count, 33)
end)

T.it("export plan skips items the network lacks", function()
  T.eq(#IO.export_plan({ { name = "a", amount = 10 } }, {}, {}, 40), 0)
end)

T.it("slice spreads a list over a cycle, one window per tick, wrapping", function()
  -- 10 entries, cycle 5 ticks -> 2 per tick
  local a, c1 = IO.slice(10, 0, 5)
  T.same(a, { 1, 2 }); T.eq(c1, 2)
  local b, c2 = IO.slice(10, 9, 5)
  T.same(b, { 10, 1 }); T.eq(c2, 1)
  local e = IO.slice(0, 0, 5)
  T.eq(#e, 0)
  local f = IO.slice(3, 0, 60)
  T.eq(#f, 1)
end)

T.it("step x slice serves each entry about once per cycle", function()
  for _, n in ipairs({ 1, 3, 7, 60, 61, 500 }) do
    local cycle, served, cursor = 60, {}, 0
    for tick = 1, cycle do
      if tick % IO.step(n, cycle) == 0 then
        local idx
        idx, cursor = IO.slice(n, cursor, cycle)
        for _, i in ipairs(idx) do served[i] = (served[i] or 0) + 1 end
      end
    end
    for i = 1, n do T.truthy((served[i] or 0) >= 1, "n=" .. n .. " entry " .. i .. " never served") end
    for i = 1, n do T.truthy(served[i] <= 2, "n=" .. n .. " entry " .. i .. " served " .. served[i]) end
  end
end)
