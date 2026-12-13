-- Mod identity: the single place for the internal id and the prototype-name prefix.
-- Provisional until the mod name is decided (docs/specs). The folder and info.json "name" must match `id`.
return {
  id = "network-storage",
  prefix = "ns",               -- prototype / command / GUI names: <prefix>-<thing>
  log_tag = "[network-storage]",
}
