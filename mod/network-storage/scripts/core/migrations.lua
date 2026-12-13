-- Ordered storage migrations. migrations[n] upgrades a table from version n-1 to n.
-- Rules: append only, never edit a released migration, each one idempotent.
return {
  -- v1: initial schema (skeleton). Network tables arrive with M1.
  function(st)
    st.players = st.players or {} -- [player_index] = per-player GUI state
    st.debug = st.debug or false
  end,
}
