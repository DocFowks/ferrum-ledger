-- Terminal list: filter and sort network contents (pure Lua, deterministic: ties broken by internal name).
-- opts = {search?, sort = "name"|"count", descending?, translations? = {[name] = text}, limit?,
--         group? = item group name, groups? = {[name] = group name}}
local View = {}

local function norm(s) return (s:lower():gsub("[-_]", " ")) end

function View.list(items, opts)
  local search = opts.search and opts.search ~= "" and norm(opts.search) or nil
  local tr = opts.translations
  local out = {}
  for name, count in pairs(items) do
    local hit = not search or norm(name):find(search, 1, true)
      or (tr and tr[name] and norm(tr[name]):find(search, 1, true))
    if hit and opts.group and opts.groups then hit = opts.groups[name] == opts.group end
    if hit then out[#out + 1] = { name = name, count = count } end
  end
  local by_count, desc = opts.sort == "count", opts.descending
  table.sort(out, function(a, b)
    if by_count and a.count ~= b.count then
      if desc then return a.count > b.count end
      return a.count < b.count
    end
    if by_count or not desc then return a.name < b.name end
    return a.name > b.name
  end)
  if opts.limit and #out > opts.limit then
    for i = #out, opts.limit + 1, -1 do out[i] = nil end
  end
  return out
end

--- Item groups present in `items` (sorted names).
function View.groups(items, groups)
  local set, out = {}, {}
  for name in pairs(items) do
    local g = groups[name]
    if g and not set[g] then set[g] = true; out[#out + 1] = g end
  end
  table.sort(out)
  return out
end

--- Names with neither a translation nor a request in flight (sorted, so requests go out in a stable order).
function View.untranslated(items, known, pending)
  local out = {}
  for name in pairs(items) do
    if not known[name] and not pending[name] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

return View
