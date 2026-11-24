-- The modules, in tab order. One module = one tab.
--
--   key           short id: saved settings, /ae <key>, AE:ModulePart(key, ...)
--   tab           the tab's label
--   addon         folder name of the addon the module extends (nil: none, as for Quality of Life)
--   addonTitle    that addon's name as people know it
--   icon         tab icon when the addon's own icon cannot be read from its TOC
--   addonIcon    a texture inside the addon, for an addon whose TOC has no IconTexture.
--                Used only while the addon is installed; icon stands in otherwise.
--   desc, adds    what the tab says about the module: one or two sentences, then one line per feature
--   uses          other addons some features need: { addon, title, note }
--   commands      its commands as the tab lists them: { command, what it does }. The module's
--                 code adds the commands themselves (mod:AddCommand).
--   conflicts     standalone addons that do the same job; the module stays off while one is loaded
--   defaults      account-wide settings a new install starts with (charDefaults: per character)

local _, AE = ...

AE:RegisterModule({
    key = "rxp",
    tab = "RestedXP",
    addon = "RXPGuides",
    addonTitle = "RestedXP Guides",
    icon = "Interface\\Icons\\INV_Scroll_03",
    addonIcon = "Interface\\AddOns\\RXPGuides\\Textures\\rxp_logo-64", -- RXP's TOC has no IconTexture
    desc = "Keeps your quest tracker in step with the guide and shows which quests it needs.",
    adds = {
        "Tracker that follows the guide",
        "Missing quests and Quests not needed",
        "Marks on quests needed later",
        "Filter for lower-level quest icons",
    },
    uses = {
        { addon = "Questie", title = "Questie", note = "Provides quest chain data and the quest icons AllExtensions marks or filters." },
        { addon = "ShortestPathForever", title = "Shortest Path Forever", note = "Starts the route when you click a missing quest row with a known location. If Shortest Path Forever is missing or can't start the route, AllExtensions tries TomTom, then the game's map pin." },
        { addon = "Almanac", title = "Almanac", note = "Middle-click a quest row in a RestedXP panel or a Questie quest icon to open its chain in Almanac." },
    },
    commands = {
        { "/ae rxp focus", "Switch between step and all quests" },
    },
    conflicts = { "RXPQuestFocus" },
})

AE:RegisterModule({
    key = "almanac",
    tab = "Almanac",
    addon = "Almanac",
    addonTitle = "Almanac",
    icon = "Interface\\Icons\\Achievement_Quests_Completed_08",
    desc = "Route to quests in Almanac's list.",
    adds = {
        "Alt-click a quest to route to it",
        "Route destination in the tooltip",
    },
    uses = {
        { addon = "ShortestPathForever", title = "Shortest Path Forever", note = "Routing needs Shortest Path Forever." },
    },
    conflicts = { "AlmanacRoute" },
    defaults = { modifier = "ALT" },
})

AE:RegisterModule({
    key = "qol",
    tab = "Quality of Life",
    icon = "Interface\\Icons\\INV_Misc_Gear_01",
    desc = "Small helpers for the game's own interface. Turn on what you like.",
    adds = {
        "Loot competition in the Group Finder",
        "Gamepad input off at startup",
    },
    conflicts = { "GroupFinderLoot", "NoGamePad" },
    defaults = { groupLoot = true, groupLootRows = true, groupLootTooltip = true, noGamePad = false },
})
