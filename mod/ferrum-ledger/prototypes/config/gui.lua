-- Terminal layout.
local ID = require("prototypes.config.identity")
return {
  root = ID.prefix .. "_desk",  -- top frame name in player.gui.screen (prefix keeps it unique)
  columns = 10,
  grid_height = 400,
  max_buttons = 400,  -- items listed at most (search narrows it)
  search_width = 200,
  translations_per_refresh = 200, -- item names sent for translation per terminal refresh
  rack_root = ID.prefix .. "_rack", -- rack panel in player.gui.relative
  rack_width = 280,
  io_root = ID.prefix .. "_io",     -- importer / exporter settings frame in player.gui.screen
  amount_width = 80,
  rack_side = "left", -- defines.relative_gui_position key: the rack GUI is wide, "right" leaves a 1280 px screen
}
