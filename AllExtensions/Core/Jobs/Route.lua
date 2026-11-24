-- Shared job "route": takes the player to a place.
--
--   local route = M:Job("route")
--   route.Start(spot, onEnd)   starts a route; returns the provider's name, or nil when nobody
--                              can take it. spot = { map = uiMapID or zone = "Westfall",
--                              x =, y = (0 to 1), title =, npc = }. onEnd(reason) runs when the
--                              route is over: "ended", "stopped" or "replaced".
--   route.Stop()               stops the route started here
--   route.Active()             a route started here is still running
--   route.Title()              its title
--   route.HandsBack()          another addon's route resumes when this one ends
--   route.Provider(spot)       who would take this spot: a name, or nil
--
-- There is one route at a time: a new one replaces the old one, whoever asked for it.
--
-- Providers, in order: Shortest Path Forever, TomTom, the game's own map pin.

local _, AE = ...
local Jobs = AE.Jobs

local OWNER = "AllExtensions" -- how our route is named in the other addon

local R = {}
local job = Jobs.Define("route", "Routes", R)

local current -- { provider =, state =, title =, onEnd = }
local ticker

---------------------------------------------------------------------------------------------
-- Places
---------------------------------------------------------------------------------------------

-- "Westfall" -> its map. Almanac names zones; the game and most route addons want a map ID.
local zoneMaps
local function MapForZone(name)
    if type(name) ~= "string" then return nil end
    if not zoneMaps then
        zoneMaps = {}
        local children = C_Map and C_Map.GetMapChildrenInfo
        for _, top in ipairs(children and { 947, 946 } or {}) do -- Azeroth, then everything
            local ok, list = pcall(children, top, nil, true)
            for _, info in ipairs(ok and type(list) == "table" and list or {}) do
                -- two maps may share a name (a zone and a city in it): the zone wins
                if info.name and info.mapID and (not zoneMaps[info.name] or info.mapType == 3) then
                    zoneMaps[info.name] = info.mapID
                end
            end
            if next(zoneMaps) then break end
        end
    end
    return zoneMaps[name]
end

-- A copy of the spot with its map filled in when the zone's name gives one, or nil.
local function Normalize(spot)
    if type(spot) ~= "table" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then return nil end
    local s = { map = spot.map, zone = spot.zone, x = spot.x, y = spot.y, title = spot.title, npc = spot.npc }
    if type(s.map) ~= "number" then s.map = MapForZone(s.zone) end
    if not s.map and type(s.zone) ~= "string" then return nil end
    return s
end

local function Usable(provider, s)
    local ok, yes = pcall(provider.Available)
    return ok and yes and provider.Takes(s) and true or false
end

---------------------------------------------------------------------------------------------
-- The job
---------------------------------------------------------------------------------------------

local function Ended(reason)
    local was = current
    if not was then return end
    current = nil
    if ticker then ticker:Cancel() ticker = nil end
    if was.provider.Ended then pcall(was.provider.Ended, was.state, reason) end
    if was.onEnd then AE.Try("route", was.onEnd, reason) end
end

function R.Stop()
    if not current then return end
    pcall(current.provider.Stop, current.state)
    Ended("stopped")
end

function R.Active()
    if not current then return false end
    local active = current.provider.Active
    return not active or active(current.state)
end

function R.Title()
    return current and current.title or nil
end

function R.HandsBack()
    return current ~= nil and current.state.handBack and true or false
end

function R.Provider(spot)
    local s = Normalize(spot)
    for _, provider in ipairs(s and job.providers or {}) do
        if Usable(provider, s) then return provider.title end
    end
    return nil
end

function R.Start(spot, onEnd)
    local s = Normalize(spot)
    if not s then return nil end
    for _, provider in ipairs(job.providers) do
        if Usable(provider, s) then
            -- The same addon swaps one route of ours for the next. A route in another addon
            -- is taken down first.
            local previous = current and current.provider == provider and current.state or nil
            if current and not previous then R.Stop() end
            local ok, state = pcall(provider.Start, s, previous)
            if ok and state then
                if previous then
                    local was = current
                    current = nil
                    if ticker then ticker:Cancel() ticker = nil end
                    if was.onEnd then AE.Try("route", was.onEnd, "replaced") end
                end
                if not state.untracked then
                    current = { provider = provider, state = state, title = s.title, onEnd = onEnd }
                    if provider.Active then
                        ticker = C_Timer.NewTicker(1, function()
                            if current and not current.provider.Active(current.state) then Ended("ended") end
                        end)
                    end
                end
                return provider.title
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------
-- Shortest Path Forever
---------------------------------------------------------------------------------------------

-- Its route follows RestedXP Guides' waypoint when both are installed (its Core/RestedXP.lua).
-- A route of ours takes that over, so the guide's route is handed back when ours ends.
local GUIDE_OWNER = "RestedXP"

local function SPF()
    local api = ShortestPathForever and ShortestPathForever.API
    return type(api) == "table" and type(api.NavigateRoute) == "function" and api or nil
end

-- Its /path command, for a place known only by its zone's name, and while it has no API.
local function SPFCommand()
    return SlashCmdList and SlashCmdList.SHORTESTPATHFOREVER
end

local function SPFOwns(owner)
    local api = SPF()
    if not (api and api.CurrentStop) then return false end
    local ok, stop = pcall(api.CurrentStop, owner)
    return ok and stop ~= nil and stop ~= false
end

-- Starts the guide's route again the way Shortest Path's own follower does. It only restarts by
-- itself when the guide's waypoint moves.
local function ResumeGuide()
    local api = SPF()
    local arrow = RXP and RXP.arrowFrame
    local element = arrow and arrow.element
    local step = element and element.step
    if not (api and element and step and step.active) or SPFOwns(GUIDE_OWNER) then return end
    if ShortestPathForeverDB and ShortestPathForeverDB.restedxp == false then return end
    local map, x, y = element.zone, element.x, element.y
    if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return end
    local title = (element.title or step.arrowtext or step.title or "RestedXP"):gsub("RXP_[A-Z]+_", "")
    pcall(api.NavigateRoute, GUIDE_OWNER, { { map = map, x = x / 100, y = y / 100, title = title, hold = true } })
end

Jobs.Provide("route", {
    title = "Shortest Path Forever",
    addon = "ShortestPathForever",
    Available = function() return SPF() ~= nil or SPFCommand() ~= nil end,
    Takes = function() return true end,
    Start = function(s, previous)
        local api = SPF()
        if api and s.map then
            local handBack = SPFOwns(GUIDE_OWNER) or (previous and previous.handBack) or false
            local ok, started = pcall(api.NavigateRoute, OWNER, {
                { map = s.map, x = s.x, y = s.y, title = s.title, npc = s.npc },
            })
            return ok and started and { handBack = handBack } or nil
        end
        local command = SPFCommand()
        if not command then return nil end
        -- the line you would type by hand: /path way <zone> <x> <y> <name>
        command(("way %s %.2f %.2f %s"):format(s.map and ("#" .. s.map) or s.zone, s.x * 100, s.y * 100, s.title or ""))
        return { untracked = true }
    end,
    Active = function() return SPFOwns(OWNER) end,
    Stop = function()
        local api = SPF()
        if api and api.Cancel then pcall(api.Cancel, OWNER) end
    end,
    Ended = function(state)
        if not state.handBack then return end
        local api, reason = SPF(), nil
        if api and api.Ended then
            local ok, why = pcall(api.Ended, OWNER)
            if ok then reason = why end
        end
        -- Arrived or cleared: the guide gets its route back. Replaced: another route took over.
        if reason ~= "replaced" then ResumeGuide() end
    end,
})

---------------------------------------------------------------------------------------------
-- TomTom
---------------------------------------------------------------------------------------------

Jobs.Provide("route", {
    title = "TomTom",
    addon = "TomTom",
    Available = function() return TomTom ~= nil and type(TomTom.AddWaypoint) == "function" end,
    Takes = function(s) return s.map ~= nil end,
    Start = function(s)
        return { uid = TomTom:AddWaypoint(s.map, s.x, s.y, { title = s.title, from = OWNER }) }
    end,
    -- no Active: the waypoint stays until it is stopped here or removed in TomTom
    Stop = function(state)
        if TomTom and TomTom.RemoveWaypoint and state.uid then pcall(TomTom.RemoveWaypoint, TomTom, state.uid) end
    end,
})

---------------------------------------------------------------------------------------------
-- The game's map pin
---------------------------------------------------------------------------------------------

Jobs.Provide("route", {
    title = "Map pin",
    Available = function() return C_Map ~= nil and C_Map.SetUserWaypoint ~= nil and UiMapPoint ~= nil end,
    Takes = function(s) return s.map ~= nil end,
    Start = function(s)
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.map, s.x, s.y))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
        return {}
    end,
    Active = function() return C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() or false end,
    Stop = function()
        if C_Map.ClearUserWaypoint then C_Map.ClearUserWaypoint() end
    end,
})
