-- For the offline tests: what this module declares is decided by the scenario, which sets the
-- global TestKit before the login (tests\scenarios.lua).

local ADDON, ns = ...
local hook = rawget(_G, "TestKit")
local unit = AllExtensions:Module(ADDON)
ns.unit = unit
if hook then hook(unit, ADDON, ns) end
