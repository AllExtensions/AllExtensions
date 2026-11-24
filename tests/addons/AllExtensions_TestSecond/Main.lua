-- For the offline tests: what this module declares is decided by the scenario, which sets the
-- global TestSecond before the login (tests\scenarios.lua).

local ADDON, ns = ...
local hook = rawget(_G, "TestSecond")
local unit = AllExtensions:Module(ADDON)
ns.unit = unit
if hook then hook(unit, ADDON, ns) end
