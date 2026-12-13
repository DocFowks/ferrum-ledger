local T = require("lib.t")
local Storage = require("scripts.core.storage")

T.suite("storage")

T.it("init on an empty table creates the full current schema", function()
  local st = {}
  Storage.init(st)
  T.eq(st.version, Storage.current_version())
  T.eq(type(st.players), "table")
end)

T.it("migrate is idempotent and keeps existing data", function()
  local st = {}
  Storage.migrate(st)
  st.players[1] = { tab = "x" }
  T.eq(Storage.migrate(st), 0)
  T.eq(st.players[1].tab, "x")
end)

T.it("migrate only runs pending migrations", function()
  local log = {}
  local migrations = {
    function(st) log[#log + 1] = 1 end,
    function(st) log[#log + 1] = 2 end,
  }
  local st = { version = 1 }
  T.eq(Storage.migrate(st, migrations), 1)
  T.same(log, { 2 })
  T.eq(st.version, 2)
end)

T.it("refuses gaps and downgrades", function()
  T.raises(function() Storage.migrate({}, { [1] = function() end, [3] = function() end }) end, "contiguous")
  T.raises(function() Storage.migrate({ version = 5 }, { function() end }) end, "newer")
end)
