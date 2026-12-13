local T = require("lib.t")
local Storage = require("scripts.core.storage")
local Selftest = require("scripts.core.selftest")

T.suite("selftest")

T.it("passes on a freshly initialised storage", function()
  local st = {}
  Storage.init(st)
  local ok, report = Selftest.run(st)
  T.truthy(ok, report)
end)

T.it("fails on an unmigrated storage", function()
  local ok = Selftest.run({})
  T.eq(ok, false)
end)
