-- Almanac: Alt-click (or Ctrl-click) a quest in Almanac's list to route to it.
--
-- It changes none of Almanac's files. It reads the "Starts" and "Ends" lines Almanac writes
-- into its own quest tooltip ("Gryan Stoutmantle, Westfall (56.3, 47.5)") and hands the place
-- to the shared route job (M:Job("route")), which passes it to Shortest Path Forever, TomTom
-- or the game's map pin. Almanac names a zone, not a map: a place known only by its zone's
-- name needs Shortest Path Forever when the game cannot say which map that is.
--
-- Where the click goes:
--   a quest you do not have      -> who starts it
--   in your log and finished     -> who takes it back
--   in your log, not finished    -> its objective, from the game's own quest map data
--
-- It relies on three things in Almanac: its window is named AlmanacFrame, each quest row knows
-- its questID, and the tooltip labels its lines "Starts" and "Ends". If an Almanac update changes
-- one of them, the click line disappears from the tooltip and the click does what a plain click
-- does. Nothing else breaks.
--
-- It never writes to chat: the tooltip line says where the click goes, or why it cannot.

local ADDON = ...
local M = AllExtensions:Module(ADDON)
local route = M:Job("route")

do
    -- 1.0.0 kept the key in the module's own table. It is the starting value, once.
    local was = M.data.modifier
    M.data.modifier = nil

    M:Setting({
        id = "modifier", kind = "choice", label = "Key to hold", width = 110,
        desc = "Almanac already uses Shift to link quests in chat.",
        options = { { key = "ALT", label = "Alt" }, { key = "CTRL", label = "Ctrl" } },
        default = was == "CTRL" and "CTRL" or "ALT",
    })
    M:Note("Quest outside your quest log: route to where you pick it up.")
    M:Note("Finished quest in your quest log: route to where you turn it in.")
    M:Note("Unfinished quest in your quest log: route to its objective. If the map has no objective location, the route can go to the turn-in or pickup location.")
    local KEYS = {
        ALT = { hint = "Alt-click", down = IsAltKeyDown },
        CTRL = { hint = "Ctrl-click", down = IsControlKeyDown },
    }
    local PLACE = "^(.*), ([^,]+) %(([%d%.]+), ([%d%.]+)%)$"
    local BLUE = { 0.4, 0.8, 1 }
    local GREY = { 0.6, 0.6, 0.6 }

    local routes -- the handle of the module's one feature, at the end of this file
    local lastID, lastSpots -- the quest tooltip read last

    local function Key()
        return KEYS[M.settings.modifier]
    end

    local function IsOurLine(label)
        for _, key in pairs(KEYS) do
            if label:sub(1, #key.hint) == key.hint then return true end
        end
        return false
    end


    -- The Almanac quest row a tooltip belongs to, or nil.
    local function AlmanacRow(owner)
        local window = _G.AlmanacFrame
        if not window or type(owner) ~= "table" or type(owner.questID) ~= "number" then
            return nil
        end
        local frame = owner
        while frame do
            if frame == window then
                return owner
            end
            frame = frame.GetParent and frame:GetParent() or nil
        end
        return nil
    end

    -- Who starts the quest and who ends it, as Almanac's tooltip names them; with several, the
    -- one in the zone you are in. spots.hinted: our line is already there.
    local function ReadTooltip(tooltip)
        local spots = {}
        local here = GetRealZoneText and GetRealZoneText()
        local prefix = tooltip:GetName()
        for i = 2, tooltip:NumLines() do
            local left, right = _G[prefix .. "TextLeft" .. i], _G[prefix .. "TextRight" .. i]
            local label = left and left:GetText()
            if label and IsOurLine(label) then
                spots.hinted = true
            elseif (label == "Starts" or label == "Ends") and right and right:IsShown() then
                local who, zone, x, y = (right:GetText() or ""):match(PLACE)
                x, y = tonumber(x), tonumber(y)
                local key = label == "Starts" and "start" or "finish"
                local held = spots[key]
                if zone and x and y and (not held or (zone == here and held.zone ~= here)) then
                    spots[key] = { name = who, zone = zone, x = x / 100, y = y / 100 }
                end
            end
        end
        return spots
    end

    -- Where the game's own quest map data puts a quest in your log: its objective, or where it
    -- is handed in once finished. The quest's own zone first, then yours, then the game's next
    -- waypoint.
    local function QuestMapSpot(id)
        local maps = {}
        local own = GetQuestUiMapID and GetQuestUiMapID(id)
        if own and own > 0 then
            maps[#maps + 1] = own
        end
        local here = C_Map.GetBestMapForUnit("player")
        if here and here ~= own then
            maps[#maps + 1] = here
        end
        if C_QuestLog.GetQuestsOnMap then
            for _, map in ipairs(maps) do
                for _, quest in ipairs(C_QuestLog.GetQuestsOnMap(map) or {}) do
                    if quest.questID == id and quest.x and quest.y and (quest.x ~= 0 or quest.y ~= 0) then
                        return { map = map, x = quest.x, y = quest.y }
                    end
                end
            end
        end
        if C_QuestLog.GetNextWaypoint then
            local map, x, y = C_QuestLog.GetNextWaypoint(id)
            if map and x and y and (x ~= 0 or y ~= 0) then
                return { map = map, x = x, y = y }
            end
        end
        return nil
    end

    local function Named(spot, ending)
        local who = spot.name ~= "" and spot.name or "the quest location"
        return spot, ("route to %s (%s)%s"):format(who, spot.zone, ending or "")
    end

    -- Where the click goes for a quest, and the words for it.
    local function Destination(id, spots)
        if C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id) then
            local finished = C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
            if finished and spots.finish then
                return Named(spots.finish, " for turn-in")
            end
            local spot = QuestMapSpot(id)
            if spot then
                spot.name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id) or nil
                return spot, finished and "route to the turn-in location" or "route to the quest objective"
            end
            if spots.finish then
                return Named(spots.finish, " for turn-in")
            end
        end
        if spots.start then
            return Named(spots.start)
        end
        return nil
    end

    -- Without a known spot or anyone to route there this does nothing; the tooltip line
    -- already says why.
    local function Go(row)
        local id = row.questID
        local spots = GameTooltip:IsOwned(row) and ReadTooltip(GameTooltip) or (lastID == id and lastSpots) or {}
        local spot = Destination(id, spots)
        if spot then
            route.Start({ map = spot.map, zone = spot.zone, x = spot.x, y = spot.y, title = spot.name })
        end
    end

    -- The modifier click on a quest row routes; every other click stays Almanac's own.
    local function Wrap(row)
        if not row:GetScript("OnClick") then
            return
        end
        routes:WrapScript(row, "OnClick", function(own, self, ...)
            if Key().down() and type(self.questID) == "number" then
                Go(self)
                return
            end
            return own(self, ...)
        end)
    end

    -- Each Almanac quest tooltip gets one line saying where the click goes.
    local function OnTooltipShown(tooltip)
        local row = AlmanacRow(tooltip:GetOwner())
        if not row then
            return
        end
        Wrap(row)
        local spots = ReadTooltip(tooltip)
        lastID, lastSpots = row.questID, spots
        if spots.hinted then
            return
        end
        local hint = Key().hint
        local text, color
        local spot, words = Destination(row.questID, spots)
        if not spot then
            text, color = hint .. ": quest location unknown", GREY
        elseif not route.Provider(spot) then
            -- only a zone's name is known, and nobody loaded can route by that
            text, color = hint .. ": needs Shortest Path Forever", GREY
        else
            text, color = hint .. ": " .. words, BLUE
        end
        tooltip:AddLine(text, color[1], color[2], color[3], true)
        tooltip:Show()
    end

    -- The module's own switch turns routing on and off: it is all the module does. So its
    -- one feature has no switch of its own.
    M:Feature({
        id = "routes",
        base = true,
        start = function(f)
            routes = f
            f:Hook(GameTooltip, "Show", OnTooltipShown)
        end,
    })
end
