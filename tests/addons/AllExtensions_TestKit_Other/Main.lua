-- For the offline tests: what this integration declares is decided by the scenario, which sets the
-- global TestKitOther before the login (tests\scenarios.lua).

local ADDON, ns = ...
local hook = rawget(_G, "TestKitOther")
local unit = AllExtensions:Integration(ADDON)
ns.unit = unit
if hook then hook(unit, ADDON, ns) end
