-- Opening the terminal: linked to the game's open-gui control (fires on the click that opens entity GUIs).
local ID = require("prototypes.config.identity")
data:extend({
  { type = "custom-input", name = ID.prefix .. "-open", key_sequence = "", linked_game_control = "open-gui" },
})
