-- Quality of Life: keeps gamepad input switched off.
--
-- Some PCs show Windows a game controller that is not there (Razer Synapse and Logitech G HUB
-- add virtual ones). The game then switches GamePadEnable on at every start; it is not kept in
-- Config.wtf, so "/console GamePadEnable 0" does not last. Addons that check for a gamepad back
-- off: OneForAll stops its herb and ore sparkle, for example.
--
-- With the feature on, GamePadEnable is set to 0 as early as possible (when AllExtensions'
-- saved settings load, before any addon's PLAYER_LOGIN) and again at the later start-up
-- events, in case the game sets it afterwards. Off by default: anyone playing with a real
-- gamepad needs it.

local ADDON = ...
local M = AllExtensions:Module(ADDON)

local function Off()
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if get and set and get("GamePadEnable") ~= "0" then pcall(set, "GamePadEnable", "0") end
end

-- 1.0.0 kept this switch in the module's own table. It is the starting state, once.
local was = M.data.noGamePad
M.data.noGamePad = nil

M:Feature({
    id = "no-gamepad",
    label = "Keep gamepad input off",
    desc = "Turns off gamepad input now and at startup.",
    tip = "Use this if addons act as if a gamepad is connected when none is, for example if OneForAll's herb and ore sparkle stops. Leave it off if you play with a gamepad. Turning this option off leaves gamepad input as it is. The game turns input on again at its next start if it sees a controller.",
    default = was == true,
    conflicts = { "NoGamePad" },
    start = function(f)
        local entered = false -- the start-up is over once you are in the world
        f:Events({ "VARIABLES_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }, function(event)
            if entered then return end
            entered = event == "PLAYER_ENTERING_WORLD"
            Off()
        end)
    end,
    on = Off,
})
