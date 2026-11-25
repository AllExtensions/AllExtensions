-- Shared job "questdata": facts about quests the game does not give an addon: which quest
-- comes before which, where a quest starts and ends, what level it needs.
--
--   local quests = M:Job("questdata")
--   quests.Ready()              a provider has its data loaded
--   quests.Name(id)             the quest's name, or nil
--   quests.Level(id)            its level
--   quests.RequiredLevel(id)    the level a character needs to pick it up
--   quests.ForPlayer(id)        false when your race or class cannot take it
--   quests.Before(id)           two lists of quest IDs: all of the first and any one of the
--                               second must be done first. Do not change the lists.
--   quests.ExclusiveTo(id)      quests that lock this one out once done (a list)
--   quests.Starts(id)           where it is picked up: { { map =, x =, y = (0 to 1), npc =, name = }, ... }
--   quests.Ends(id)             where it is turned in, the same way
--   quests.StartItem(id)        the name of the item that starts it, or nil
--   quests.Items(id)            the item IDs it asks for or uses (a list), or nil when unknown
--   quests.IsDungeon(id)        a dungeon quest
--   quests.XP(id)               its XP at your level, or nil
--   quests.BaseXP(id)           its XP before level scaling, or nil
--   quests.Completed(id)        the provider knows you did it (beyond the game's own flag)
--   quests.All()                every quest ID the provider knows (a list), or nil
--
-- Without a provider every function answers nil, false or an empty list.
--
-- Provider: Questie.

local _, AE = ...
local Jobs = AE.Jobs

local D = {}
local job = Jobs.Define("questdata", "Quest data", D)
local NONE = {} -- the empty list every caller shares: never written to

local found -- the provider in use: one that was available stays so for the session
local function Provider()
    if not found then found = Jobs.Provider("questdata") end
    return found
end

-- Calls the provider. Its addon's internals may have changed: an error is an unknown answer.
local function Ask(method, ...)
    local provider = Provider()
    local fn = provider and provider[method]
    if not fn then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
    return nil
end

function D.Ready() return Provider() ~= nil end
function D.Name(id) return Ask("Name", id) end
function D.Level(id) return Ask("Level", id) end
function D.RequiredLevel(id) return Ask("RequiredLevel", id) end
function D.ForPlayer(id) return Ask("ForPlayer", id) ~= false end
function D.Before(id)
    local all, any = Ask("Before", id)
    return all or NONE, any or NONE
end
function D.ExclusiveTo(id) return Ask("ExclusiveTo", id) or NONE end
function D.Starts(id) return Ask("Starts", id) or {} end
function D.Ends(id) return Ask("Ends", id) or {} end
function D.StartItem(id) return Ask("StartItem", id) end
function D.Items(id) return Ask("Items", id) end
function D.IsDungeon(id) return Ask("IsDungeon", id) and true or false end
function D.XP(id) return Ask("XP", id) end
function D.BaseXP(id) return Ask("BaseXP", id) end
function D.Completed(id) return Ask("Completed", id) and true or false end
function D.All() return Ask("All") end

---------------------------------------------------------------------------------------------
-- Questie
---------------------------------------------------------------------------------------------

local questieDB -- Questie's QuestieDB module, once its queries are there
local zoneDB    -- ZoneDB (area ID -> map ID)
local questXP   -- QuestXP (quest XP at your level)
local allQuests

local function Import(name)
    if not QuestieLoader then return nil end
    local ok, module = pcall(QuestieLoader.ImportModule, QuestieLoader, name)
    return ok and type(module) == "table" and module or nil
end

local function DB()
    if not questieDB then
        local module = Import("QuestieDB")
        if module and type(module.QueryQuestSingle) == "function" then
            questieDB = module
            zoneDB, questXP = Import("ZoneDB"), Import("QuestXP")
        end
    end
    return questieDB
end

local function Quest(id, field)
    if type(id) ~= "number" then return nil end
    return questieDB.QueryQuestSingle(id, field)
end

-- Questie writes some quest IDs in these lists as negative numbers. Its own list is handed on
-- when it is clean, a cleaned copy otherwise.
local function Ids(list)
    if type(list) ~= "table" then return nil end
    for i = 1, #list do
        local id = list[i]
        if type(id) ~= "number" or id < 0 then
            local clean = {}
            for _, q in ipairs(list) do
                if type(q) == "number" then clean[#clean + 1] = math.abs(q) end
            end
            return clean
        end
    end
    return list
end

local function UiMap(area)
    if not (zoneDB and type(area) == "number") then return nil end
    local ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, area)
    if ok and map then return map end
    local ok2, parent = pcall(zoneDB.GetParentZoneId, zoneDB, area)
    if ok2 and parent then
        ok, map = pcall(zoneDB.GetUiMapIdByAreaId, zoneDB, parent)
        if ok and map then return map end
    end
end

-- Adds every spawn of an NPC or object as { map, x, y (0 to 1), npc, name }.
local function AddSpots(out, spawns, npc, name)
    if type(spawns) ~= "table" then return end
    for area, list in pairs(spawns) do
        local map = UiMap(area)
        if map and type(list) == "table" then
            for _, s in ipairs(list) do
                local x, y = s[1], s[2]
                if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
                    out[#out + 1] = { map = map, x = x / 100, y = y / 100, npc = npc, name = name }
                end
            end
        end
    end
end

-- Where to go for a "startedBy" or "finishedBy" field: { npcIds, objectIds, itemIds }.
local function Spots(by)
    local out = {}
    if type(by) ~= "table" then return out end
    local npcField, objectField = questieDB.QueryNPCSingle, questieDB.QueryObjectSingle
    local faction = UnitFactionGroup("player") == "Alliance" and "A" or "H"
    local hostile = {}
    for _, npc in ipairs(type(by[1]) == "table" and by[1] or {}) do
        local side = npcField(npc, "friendlyToFaction")
        if side == "AH" or side == faction then -- nil means hostile to both
            AddSpots(out, npcField(npc, "spawns"), npc, npcField(npc, "name"))
        else
            hostile[#hostile + 1] = npc
        end
    end
    if #out == 0 then -- only the other faction's NPC is known: better than nothing
        for _, npc in ipairs(hostile) do AddSpots(out, npcField(npc, "spawns"), npc, npcField(npc, "name")) end
    end
    for _, object in ipairs(type(by[2]) == "table" and by[2] or {}) do
        AddSpots(out, objectField(object, "spawns"), nil, objectField(object, "name"))
    end
    return out
end

local function Allowed(mask, index)
    return not (type(mask) == "number" and mask > 0 and index and bit.band(mask, bit.lshift(1, index - 1)) == 0)
end

Jobs.Provide("questdata", {
    title = "Questie",
    addon = "Questie",
    Available = function() return DB() ~= nil end,
    Name = function(id) return Quest(id, "name") end,
    Level = function(id) return Quest(id, "questLevel") end,
    RequiredLevel = function(id) return Quest(id, "requiredLevel") end,
    -- 0 or nil in a mask means everyone
    ForPlayer = function(id)
        return Allowed(Quest(id, "requiredRaces"), select(3, UnitRace("player")))
            and Allowed(Quest(id, "requiredClasses"), select(3, UnitClass("player")))
    end,
    Before = function(id) return Ids(Quest(id, "preQuestGroup")), Ids(Quest(id, "preQuestSingle")) end,
    ExclusiveTo = function(id) return Ids(Quest(id, "exclusiveTo")) end,
    Starts = function(id) return Spots(Quest(id, "startedBy")) end,
    Ends = function(id) return Spots(Quest(id, "finishedBy")) end,
    StartItem = function(id)
        local by = Quest(id, "startedBy")
        local item = type(by) == "table" and type(by[3]) == "table" and by[3][1]
        if not item then return nil end
        return questieDB.QueryItemSingle(item, "name") or (GetItemInfo and GetItemInfo(item)) or nil
    end,
    -- The item objectives (objectives[3]: { itemId, text }) and the items the quest uses.
    -- Nil when Questie doesn't know the quest: unknown, not "no items".
    Items = function(id)
        if not Quest(id, "name") then return nil end
        local objectives = Quest(id, "objectives")
        local used = Quest(id, "requiredSourceItems")
        local wanted = type(objectives) == "table" and objectives[3]
        local items = {}
        for _, o in ipairs(type(wanted) == "table" and wanted or NONE) do
            if type(o) == "table" and type(o[1]) == "number" then items[#items + 1] = o[1] end
        end
        for _, item in ipairs(type(used) == "table" and used or NONE) do
            if type(item) == "number" then items[#items + 1] = item end
        end
        return items
    end,
    -- Tagged Dungeon (Questie fixes the tags the Classic client lacks) or set in a dungeon zone.
    IsDungeon = function(id)
        if type(questieDB.IsDungeonQuest) == "function" and questieDB.IsDungeonQuest(id) then return true end
        local area = Quest(id, "zoneOrSort")
        if type(area) == "number" and area > 0 and zoneDB and type(zoneDB.IsDungeonZone) == "function" then
            return zoneDB.IsDungeonZone(area) and true or false
        end
        return false
    end,
    -- Questie's estimate, the one its tooltips show
    XP = function(id)
        if not (questXP and type(questXP.GetQuestLogRewardXP) == "function") then return nil end
        local xp = questXP:GetQuestLogRewardXP(id)
        return type(xp) == "number" and xp > 0 and xp or nil
    end,
    BaseXP = function(id)
        local row = questXP and type(questXP.db) == "table" and questXP.db[id]
        return type(row) == "table" and tonumber(row[2]) or nil
    end,
    Completed = function(id)
        local done = Questie and Questie.db and Questie.db.char and Questie.db.char.complete
        return done and done[id] and true or false
    end,
    -- Questie fills its quest list a while after login: nil until then.
    All = function()
        if allQuests then return allQuests end
        local pointers = questieDB.QuestPointers
        if type(pointers) ~= "table" then return nil end
        local ids = {}
        for id in pairs(pointers) do
            if type(id) == "number" then ids[#ids + 1] = id end
        end
        if #ids == 0 then return nil end
        allQuests = ids
        return ids
    end,
})
