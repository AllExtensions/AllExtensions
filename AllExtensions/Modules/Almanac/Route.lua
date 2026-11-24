-- Almanac: Alt-click (or Ctrl-click) a quest in Almanac's list to travel to it with Shortest
-- Path Forever.
--
-- It changes none of Almanac's or Shortest Path's files. It reads the "Starts" and "Ends" lines
-- Almanac writes into its own quest tooltip ("Gryan Stoutmantle, Westfall (56.3, 47.5)") and
-- hands them to Shortest Path's "/path way" command, the same line you would type by hand.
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

local _, AE = ...

AE:ModulePart("almanac", function(ns, mod)
    local db = ns.db

    local KEYS = {
        ALT = { hint = "Alt-click", down = IsAltKeyDown },
        CTRL = { hint = "Ctrl-click", down = IsControlKeyDown },
    }
    local PLACE = "^(.*), ([^,]+) %(([%d%.]+), ([%d%.]+)%)$"
    local BLUE = { 0.4, 0.8, 1 }
    local GREY = { 0.6, 0.6, 0.6 }

    local wrappers = setmetatable({}, { __mode = "k" }) -- row -> the click script set here
    local lastID, lastSpots -- the quest tooltip read last

    local function Key()
        return KEYS[db.modifier] or KEYS.ALT
    end

    local function IsOurLine(label)
        for _, key in pairs(KEYS) do
            if label:sub(1, #key.hint) == key.hint then return true end
        end
        return false
    end

    -- Shortest Path Forever's /path command, while it is loaded.
    local function PathCommand()
        return SlashCmdList and SlashCmdList.SHORTESTPATHFOREVER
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
                local key = label == "Starts" and "start" or "finish"
                local held = spots[key]
                if zone and (not held or (zone == here and held.zone ~= here)) then
                    spots[key] = { name = who, zone = zone, x = tonumber(x), y = tonumber(y) }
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
                        return { map = map, x = quest.x * 100, y = quest.y * 100 }
                    end
                end
            end
        end
        if C_QuestLog.GetNextWaypoint then
            local map, x, y = C_QuestLog.GetNextWaypoint(id)
            if map and x and y and (x ~= 0 or y ~= 0) then
                return { map = map, x = x * 100, y = y * 100 }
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

    -- Without Shortest Path or a known spot this does nothing; the tooltip line already says why.
    local function Go(row)
        local command = PathCommand()
        local id = row.questID
        local spots = GameTooltip:IsOwned(row) and ReadTooltip(GameTooltip) or (lastID == id and lastSpots) or {}
        local spot = Destination(id, spots)
        if not (command and spot) then
            return
        end
        local where = spot.map and ("#" .. spot.map) or spot.zone
        command(("way %s %.2f %.2f %s"):format(where, spot.x, spot.y, spot.name or ""))
    end

    -- The modifier click on a quest row travels; every other click stays Almanac's own.
    local function Wrap(row)
        local own = row:GetScript("OnClick")
        if not own or own == wrappers[row] then
            return
        end
        local function OnClick(self, ...)
            if Key().down() and type(self.questID) == "number" then
                local ok, problem = pcall(Go, self)
                if not ok then
                    AE.Note("almanac route", problem)
                end
                return
            end
            return own(self, ...)
        end
        wrappers[row] = OnClick
        row:SetScript("OnClick", OnClick)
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
        if not PathCommand() then
            text, color = hint .. ": needs Shortest Path Forever", GREY
        else
            local spot, words = Destination(row.questID, spots)
            if spot then
                text, color = hint .. ": " .. words, BLUE
            else
                text, color = hint .. ": quest location unknown", GREY
            end
        end
        tooltip:AddLine(text, color[1], color[2], color[3], true)
        tooltip:Show()
    end

    hooksecurefunc(GameTooltip, "Show", function(tooltip)
        local ok, problem = pcall(OnTooltipShown, tooltip)
        if not ok then
            AE.Note("almanac tooltip", problem)
        end
    end)

    -- The module's own switch turns routing on and off: it is all the module does.
    mod:AddGroup("Quest routes", {
        {
            kind = "choice", label = "Key to hold", width = 110,
            desc = "Almanac already uses Shift to link quests in chat.",
            options = { { key = "ALT", label = "Alt" }, { key = "CTRL", label = "Ctrl" } },
            get = function() return KEYS[db.modifier] and db.modifier or "ALT" end,
            set = function(key) db.modifier = key end,
        },
    })
    mod:AddGroup("Route destinations", {
        { kind = "note", text = "Quest outside your quest log: route to where you pick it up." },
        { kind = "note", text = "Finished quest in your quest log: route to where you turn it in." },
        { kind = "note", text = "Unfinished quest in your quest log: route to its objective. If the map has no objective location, the route can go to the turn-in or pickup location." },
    })
end)
