-- Entry point. Run through tools/run_tests.py (real Lua 5.2 via lupa).
-- Optional global TEST_FILTER (substring) limits the suites that run.
local T = require("lib.t")

local SUITES = {
  "test_events", "test_storage", "test_selftest",
  "test_graph", "test_ledger", "test_accept", "test_view", "test_power", "test_actions", "test_line_shapes", "test_io", "test_owners",
}

for _, name in ipairs(SUITES) do
  if not TEST_FILTER or name:find(TEST_FILTER, 1, true) then
    local ok, err = pcall(require, name)
    if not ok then
      T.failed = T.failed + 1
      T.failures[#T.failures + 1] = name .. " (load): " .. tostring(err)
    end
  end
end

return T.passed, T.failed, table.concat(T.failures, "\n")
