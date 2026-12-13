local T = require("lib.t")
local Power = require("scripts.logic.power")

T.suite("power")

local CFG = { base_kw = 100, per_block_kw = 5, per_cartridge_kw = 10, buffer_ticks = 10 }

T.it("usage in joules per tick grows with the network", function()
  T.eq(Power.usage_per_tick(CFG, 0, 0), 100 * 1000 / 60)
  T.eq(Power.usage_per_tick(CFG, 4, 2), (100 + 20 + 20) * 1000 / 60)
end)

T.it("buffer holds a few ticks of usage", function()
  T.eq(Power.buffer(CFG, 60), 600)
end)

T.it("state: no core, conflict, unpowered, online", function()
  T.eq(Power.state(0, 0, 10), "no_core")
  T.eq(Power.state(2, 1e9, 10), "conflict")
  T.eq(Power.state(1, 5, 10), "unpowered")
  T.eq(Power.state(1, 10, 10), "online")
end)
