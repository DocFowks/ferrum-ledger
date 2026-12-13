local T = require("lib.t")

-- scripts.net.actions needs game globals only inside functions; amount() is pure.
local Actions = require("scripts.net.actions")

T.suite("actions")

T.it("click amounts are bounded by what the network has", function()
  T.eq(Actions.amount("stack", 100, 1000), 100)
  T.eq(Actions.amount("half", 100, 1000), 50)
  T.eq(Actions.amount("half", 5, 1000), 3)
  T.eq(Actions.amount("one", 100, 1000), 1)
  T.eq(Actions.amount("all", 100, 1000), 1000)
  T.eq(Actions.amount("stack", 100, 30), 30)
end)
