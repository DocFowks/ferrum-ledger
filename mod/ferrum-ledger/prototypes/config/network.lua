-- Network behaviour knobs.
return {
  power = { base_kw = 100, per_block_kw = 5, per_cartridge_kw = 10, buffer_ticks = 10 },
  rack_scan_period = 60,     -- ticks between two rack scan passes
  racks_per_scan = 8,        -- racks rescanned per pass (round robin)
  power_check_period = 30,   -- ticks between core power / state checks
  gui_refresh_period = 10,
  io = {
    cycle_ticks = 60,   -- each importer / exporter works once per cycle (spread over the ticks)
    batch = 120,        -- items moved per importer / exporter per cycle
    filter_slots = 5,
    arrow_sprite = "utility/indication_arrow", -- points at the target (placeholder art)
    arrow_scale = 0.6,
  },   -- ticks between two refreshes of open terminals (only when their network changed)
}
