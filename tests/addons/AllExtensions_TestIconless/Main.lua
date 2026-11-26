-- For the offline tests: the scenario sets the global TestIconless before the login
-- (tests\scenarios.lua).

local ADDON, ns = ...
local hook = rawget(_G, "TestIconless")
local unit = AllExtensions:Module(ADDON)
ns.unit = unit
if hook then hook(unit, ADDON, ns) end
