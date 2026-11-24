-- Start. When the saved settings are in (this addon's ADDON_LOADED) the core reads the addon
-- list and loads the modules that can run. A module whose addon loads later in the login, or
-- much later because it is load on demand itself, starts when that addon has loaded.

local ADDON, AE = ...

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_LOADED" then
        if addon == ADDON then
            AE.Try("start", function()
                AE.Store.Setup()
                AE.Units.Discover()
                AE.Units.EvaluateAll()
            end)
        elseif AE.db then
            AE.Try("start", AE.Units.OnAddonLoaded, addon)
        end
    elseif event == "PLAYER_LOGIN" then
        AE.RunLogin()
        AE.Try("login", AE.Units.OnLogin)
    end
end)
