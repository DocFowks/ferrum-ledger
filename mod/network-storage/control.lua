-- Entry point: wiring only. Modules register on the shared dispatcher, bind() is called last.
-- Every require stays at file top (require is refused outside control.lua loading).
local Events = require("scripts.core.events")
local Storage = require("scripts.core.storage")
local Log = require("scripts.core.log")
local Selftest = require("scripts.core.selftest")

local events = Events.new()

local function run_selftest()
  local ok, report = Selftest.run(storage)
  if ok then
    Log.info("selftest OK (" .. report .. ")")
  else
    Log.error("selftest FAILED: " .. report)
  end
end

events:on_init(function()
  Storage.init(storage)
  run_selftest()
end)

events:on_configuration_changed(function()
  Storage.migrate(storage)
  run_selftest()
end)

events:bind(script)
