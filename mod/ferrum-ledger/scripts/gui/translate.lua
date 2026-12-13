-- Item-name translations for the terminal search. Requests go through player.request_translations; results come
-- back in on_string_translated (a game event, identical on every peer), so storing them in `storage` stays in sync.
local View = require("scripts.logic.view")
local gcfg = require("prototypes.config.gui")

local Translate = {}

local function state(index)
  local t = storage.translations[index]
  if not t then
    t = { known = {}, pending = {}, ids = {} }
    storage.translations[index] = t
  end
  return t
end

function Translate.known(index) return state(index).known end

--- Requests translations for the items of `items` not known yet (bounded per call).
function Translate.request(player, items)
  local t = state(player.index)
  local names = View.untranslated(items, t.known, t.pending)
  if #names == 0 then return end
  local strings = {}
  for i = 1, math.min(#names, gcfg.translations_per_refresh) do
    strings[i] = prototypes.item[names[i]].localised_name
  end
  local ids = player.request_translations(strings)
  if not ids then return end
  for i, id in ipairs(ids) do
    t.ids[id] = names[i]
    t.pending[names[i]] = true
  end
end

--- on_string_translated: returns true when a terminal search may now match differently.
function Translate.on_translated(e)
  local t = storage.translations[e.player_index]
  local name = t and t.ids[e.id]
  if not name then return false end
  t.ids[e.id] = nil
  t.pending[name] = nil
  if e.translated then t.known[name] = e.result end
  return true
end

function Translate.reset(index) storage.translations[index] = nil end

return Translate
