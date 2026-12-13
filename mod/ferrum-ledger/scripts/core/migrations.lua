-- Ordered storage migrations. migrations[n] upgrades a table from version n-1 to n.
-- Rules: append only, never edit a released migration, each one idempotent.
return {
  -- v1: initial schema (skeleton).
  function(st)
    st.players = st.players or {} -- [player_index] = per-player GUI state
    st.debug = st.debug or false
  end,

  -- v2: networks (M1). graph = scripts/logic/graph.lua state; blocks carry kind/entity (+ carts for racks);
  -- graph.nets[id] carries carts (ids), item totals, cores, state, revision.
  function(st)
    st.graph = st.graph or { tiles = {}, blocks = {}, nets = {}, next_net = 1 }
    st.cartridges = st.cartridges or {} -- [id] = {tier, items, total, types}
    st.next_cartridge = st.next_cartridge or 1
    st.rack_cursor = st.rack_cursor or 0 -- round-robin position of the rack scan
  end,

  -- v3: terminal translations (M2). translations[player_index] = {known = {[item] = text}, pending = {[item] = true},
  -- ids = {[request id] = item}}.
  function(st)
    st.translations = st.translations or {}
  end,

  -- v4: importers / exporters (M3). io = {list = {block ids, sorted}, cursor}; the block carries
  -- filters = {[slot] = {name, amount?}}, side (1..4), target (entity), arrow (render object).
  function(st)
    st.io = st.io or { list = {}, cursor = 0 }
    for _, b in pairs(st.graph.blocks) do
      if b.kind == "importer" or b.kind == "exporter" then b.filters = b.filters or {} end
    end
  end,

  -- v5: cartridge ownership (M4). cart_owner[cartridge id] = rack block id; a duplicated cartridge counts once.
  -- rack_scan = {list = sorted rack ids, cursor}: round-robin rescan spread over the ticks (replaces rack_cursor).
  function(st)
    st.rack_scan = st.rack_scan or { list = {}, cursor = 0 }
    st.rack_cursor = nil
    st.cart_owner = st.cart_owner or {}
    local ids = {}
    for id, b in pairs(st.graph.blocks) do if b.kind == "rack" then ids[#ids + 1] = id end end
    table.sort(ids)
    for _, id in ipairs(ids) do
      for _, c in ipairs(st.graph.blocks[id].carts or {}) do
        if st.cart_owner[c] == nil then st.cart_owner[c] = id end
      end
    end
  end,
}
