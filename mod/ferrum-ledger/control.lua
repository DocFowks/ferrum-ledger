-- Entry point: wiring only. Modules register on the shared dispatcher, bind() is called last.
-- Every require stays at file top (require is refused outside control.lua loading).
local Events = require("scripts.core.events")
local Storage = require("scripts.core.storage")
local Log = require("scripts.core.log")
local Selftest = require("scripts.core.selftest")
local Commands = require("scripts.core.commands")
local Registry = require("scripts.net.registry")
local Desk = require("scripts.gui.desk")
local Rack = require("scripts.gui.rack")
local Translate = require("scripts.gui.translate")
local ncfg = require("prototypes.config.network")
local ID = require("prototypes.config.identity")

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
  Registry.resync()
  run_selftest()
end)

events:on_configuration_changed(function()
  Storage.migrate(storage)
  for index in pairs(storage.players) do  -- network ids change on resync: close open terminals
    local player = game.get_player(index)
    if player then Desk.close(player) end
  end
  Registry.resync()
  run_selftest()
end)

-- build / remove
local FILTERS = {}
for _, name in ipairs(Registry.NAMES) do FILTERS[#FILTERS + 1] = { filter = "name", name = name } end

local function built(e) Registry.add_entity(e.entity) end
for _, id in ipairs({ defines.events.on_built_entity, defines.events.on_robot_built_entity,
  defines.events.script_raised_built, defines.events.script_raised_revive }) do
  events:on(id, built, FILTERS)
end

local function removed(e) Registry.remove_entity(e.entity, false) end
for _, id in ipairs({ defines.events.on_player_mined_entity, defines.events.on_robot_mined_entity,
  defines.events.script_raised_destroy }) do
  events:on(id, removed, FILTERS)
end
events:on(defines.events.on_entity_died, function(e) Registry.remove_entity(e.entity, true) end, FILTERS)

-- racks: rescan when a player closes one, and round robin
events:on(defines.events.on_gui_closed, function(e)
  if e.entity and e.entity.valid then
    local block = Registry.block_of(e.entity)
    if block and block.kind == "rack" then
      Registry.scan_rack(block)
      Rack.on_closed(game.get_player(e.player_index))
    end
  end
  Desk.on_closed(e)
end)
events:on(defines.events.on_gui_opened, function(e)
  local block = e.entity and Registry.block_of(e.entity)
  if block and block.kind == "rack" then Rack.on_opened(game.get_player(e.player_index), block) end
end)
events:on_nth_tick(ncfg.rack_scan_period, Registry.scan_tick)
events:on_nth_tick(ncfg.power_check_period, Registry.power_tick)
events:on_nth_tick(ncfg.gui_refresh_period, Desk.refresh_tick)
events:on_nth_tick(ncfg.gui_refresh_period, Rack.refresh_tick)

-- terminal
events:on(ID.prefix .. "-open", Desk.on_open_input)
events:on(defines.events.on_gui_click, Desk.on_click)
events:on(defines.events.on_gui_text_changed, Desk.on_text)
events:on(defines.events.on_gui_selection_state_changed, Desk.on_selection)
events:on(defines.events.on_string_translated, function(e)
  if Translate.on_translated(e) then Desk.on_translated(e.player_index) end
end)
events:on(defines.events.on_player_locale_changed, function(e)
  Translate.reset(e.player_index)
  Desk.on_translated(e.player_index)
end)

commands.add_command(Commands.NAME, { "ldg-cmd.help" }, Commands.run)

events:bind(script)
