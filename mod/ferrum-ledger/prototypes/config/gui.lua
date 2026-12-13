-- Terminal layout.
local ID = require("prototypes.config.identity")
return {
  root = ID.prefix .. "_desk",  -- top frame name in player.gui.screen (prefix keeps it unique)
  columns = 10,
  grid_height = 400,
  max_buttons = 400,  -- items listed at most (search narrows it)
  search_width = 200,
}
