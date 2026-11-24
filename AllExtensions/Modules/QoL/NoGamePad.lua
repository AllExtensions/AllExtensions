-- Quality of Life: keeps gamepad input switched off.
--
-- Some PCs show Windows a game controller that is not there (Razer Synapse and Logitech G HUB
-- add virtual ones). The game then switches GamePadEnable on at every start; it is not kept in
-- Config.wtf, so "/console GamePadEnable 0" does not last. Addons that check for a gamepad back
-- off: OneForAll stops its herb and ore sparkle, for example.
--
-- With the option on, GamePadEnable is set to 0 as early as possible (when this addon's saved
-- settings load, before any addon's PLAYER_LOGIN) and again at the later start-up events, in
-- case the game sets it afterwards. Off by default: anyone playing with a real gamepad needs it.

local _, AE = ...

AE:ModulePart("qol", function(ns, mod)
    local db = ns.db

    local function Off()
        if not db.noGamePad then return end
        local get = (C_CVar and C_CVar.GetCVar) or GetCVar
        local set = (C_CVar and C_CVar.SetCVar) or SetCVar
        if get and set and get("GamePadEnable") ~= "0" then pcall(set, "GamePadEnable", "0") end
    end

    Off()

    local f = CreateFrame("Frame")
    f:RegisterEvent("VARIABLES_LOADED")
    f:RegisterEvent("PLAYER_LOGIN")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(self, event)
        Off()
        if event == "PLAYER_ENTERING_WORLD" then self:UnregisterAllEvents() end
    end)

    mod:AddGroup("Gamepad", {
        {
            kind = "toggle", label = "Keep gamepad input off",
            desc = "Turns off gamepad input now and at startup.",
            tip = "Use this if addons act as if a gamepad is connected when none is, for example if OneForAll's herb and ore sparkle stops. Leave it off if you play with a gamepad. Turning this option off leaves gamepad input as it is. The game turns input on again at its next start if it sees a controller.",
            get = function() return db.noGamePad and true or false end,
            set = function(on)
                db.noGamePad = on
                Off()
            end,
        },
    })
end)
