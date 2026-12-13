-- Load-time selftest: cheap invariants checked inside the real game (on_init / on_configuration_changed).
-- Grows with each milestone (pure-logic golden vectors shared with tests/).
local Storage = require("scripts.core.storage")

local Selftest = {}

--- Returns ok, report. `st` is the game's storage table.
function Selftest.run(st)
  local checks, failures = 0, {}
  local function check(cond, label)
    checks = checks + 1
    if not cond then failures[#failures + 1] = label end
  end
  check(st.version == Storage.current_version(), "storage version " .. tostring(st.version))
  check(type(st.players) == "table", "storage.players")
  if #failures > 0 then return false, table.concat(failures, "; ") end
  return true, checks .. " checks"
end

return Selftest
