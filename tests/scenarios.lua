-- What the offline tests do. Each function runs in a fresh Lua with tests\wowstub.lua loaded
-- and every addon folder of this repository known to it (see run_tests.py).

local S = WowStub
Results = { passed = 0, failed = {} }
Scenarios = {}

local function check(cond, what)
    if cond then
        Results.passed = Results.passed + 1
    else
        Results.failed[#Results.failed + 1] = what
    end
end

local function eq(got, wanted, what)
    check(got == wanted, ("%s: got %s, wanted %s"):format(what, tostring(got), tostring(wanted)))
end

local function has(text, part, what)
    check(type(text) == "string" and text:find(part, 1, true) ~= nil,
        ("%s: %q not in %q"):format(what, part, tostring(text)))
end

-- The core's private table (the global AllExtensions is only its public side).
local function core() return S.private.AllExtensions end

-- Logs in. addons: other addons that are installed, name -> version. The game loads them
-- during the login, after AllExtensions (it comes first in the alphabet).
local function start(addons)
    for name, version in pairs(addons or {}) do
        S.installed[name] = true
        S.meta[name] = { Version = version }
    end
    S.Login()
    return core()
end

local function noErrors(what)
    eq(#S.errors, 0, what .. ": errors sent to the error handler" .. (S.errors[1] and (" (" .. S.errors[1] .. ")") or ""))
    eq(#AllExtensions.errors, 0, what .. ": errors noted" .. (AllExtensions.errors[1] and (" (" .. AllExtensions.errors[1] .. ")") or ""))
end

local function window() return core().UI.Peek() end

local function openTab(key)
    window().tabs[key]:Click()
    local w = window()
    eq(w.active, key, "tab " .. key .. " is the open one")
    return w.pages[key]
end

local function rowByLabel(page, label)
    for _, row in ipairs(page.rows) do
        if row.spec.label == label then return row end
    end
    error("no row labeled " .. label, 2)
end

local function hasRow(page, label)
    for _, row in ipairs(page.rows) do
        if row.spec.label == label then return true end
    end
    return false
end

-- Every option row: draw it, hover it, and use its control (switches twice, back to where
-- they were).
local function exercise(page, what)
    for _, row in ipairs(page.rows) do
        row:Refresh()
        if row.GetScript and row:GetScript("OnEnter") then
            row:GetScript("OnEnter")(row)
            row:GetScript("OnLeave")(row)
        end
        if row.switch and row.switch:IsEnabled() then
            local before = row.spec.get() and true or false
            row.switch:Click()
            eq(row.spec.get() and true or false, not before, what .. ": switch \"" .. row.spec.label .. "\" flips")
            row.switch:Click()
            eq(row.spec.get() and true or false, before, what .. ": switch \"" .. row.spec.label .. "\" flips back")
        end
    end
end

---------------------------------------------------------------------------------------------
-- The core and the window
---------------------------------------------------------------------------------------------

-- Nothing else installed: the addon-specific modules wait, the rest runs, the window works.
function Scenarios.fresh_install()
    local AE = start()
    eq(AE.modules.rxp.state, "missing", "RestedXP module without RestedXP")
    eq(AE.modules.almanac.state, "missing", "Almanac module without Almanac")
    eq(AE.modules.qol.state, "active", "Quality of Life module")
    eq(AE.modules.itemtree.state, "missing", "ItemTree module without ItemTree")
    eq(#AE.order, 4, "four modules, no leftovers")
    eq(AE.order[1].id .. " " .. AE.order[2].id .. " " .. AE.order[3].id .. " " .. AE.order[4].id,
        "rxp almanac qol itemtree", "tabs in the order players know, then the others by name")
    eq(#AE.modules.rxp.features, 0, "a waiting module ran none of its code")
    check(not S.loaded.AllExtensions_RestedXP, "its folder is not even loaded")
    check(S.loaded.AllExtensions_QoL, "Quality of Life was loaded on demand")
    check(type(AllExtensions.Module) == "function" and AllExtensions.modules == nil,
        "the global is the public side, not the core's own table")
    eq(AllExtensions.api, 1, "it names its API version")
    eq(AllExtensionsDB.modules.qol.source, "AllExtensions_QoL", "the folder a module runs from is remembered")
    check(AllExtensionsMinimapButton ~= nil and AllExtensionsMinimapButton:IsShown(), "minimap button is there")
    check(LibStub("LibDataBroker-1.1"):GetDataObjectByName("AllExtensions") ~= nil, "broker launcher is registered")

    SlashCmdList.ALLEXTENSIONS("")
    local w = window()
    check(w.frame and w.frame:IsShown(), "/ae opens the window")
    eq(w.active, "qol", "first open: the first running tab")
    eq(UISpecialFrames[1], "AllExtensionsFrame", "Escape closes the window")
    for _, key in ipairs({ "rxp", "almanac", "qol", "settings" }) do
        local page = openTab(key)
        check(page and page:IsShown(), "page " .. key .. " is shown")
        exercise(page, key)
    end
    eq(#openTab("rxp").rows, 0, "RestedXP tab shows a notice instead of options")

    -- settings
    local page = openTab("settings")
    local size = rowByLabel(page, "Size")
    size.drop:Click()
    size.spec.set(110)
    AE:RefreshUI()
    eq(w.frame:GetScale(), 1.1, "size 110 % scales the window")
    eq(AllExtensionsDB.window.scale, 1.1, "size is saved")
    rowByLabel(page, "Reset the window").button:Click()
    eq(w.frame:GetScale(), 1, "reset: normal size")
    eq(AllExtensionsDB.window.scale, nil, "reset: nothing saved")
    rowByLabel(page, "Show minimap button").switch:Click()
    check(not AllExtensionsMinimapButton:IsShown(), "minimap button hidden by its switch")
    eq(AllExtensionsDB.minimap.hide, true, "hidden state is saved")
    SlashCmdList.ALLEXTENSIONS("minimap")
    check(AllExtensionsMinimapButton:IsShown(), "/ae minimap shows it again")
    eq(rowByLabel(page, "Show minimap button").switch:GetChecked(), true, "and the open window's switch follows")
    SlashCmdList.ALLEXTENSIONS("minimap off")
    check(not AllExtensionsMinimapButton:IsShown(), "/ae minimap off hides it")
    SlashCmdList.ALLEXTENSIONS("minimap off")
    check(not AllExtensionsMinimapButton:IsShown(), "/ae minimap off twice: still hidden")
    SlashCmdList.ALLEXTENSIONS("Minimap Button ON")
    check(AllExtensionsMinimapButton:IsShown(), "/ae Minimap Button ON shows it")
    eq(AE:Command("minimap sideways"), false, "/ae minimap with a word that says neither on nor off")
    check(AllExtensionsMinimapButton:IsShown(), "and leaves the button alone")
    size.spec.set(120)
    SlashCmdList.ALLEXTENSIONS("reset")
    eq(AllExtensionsDB.window.scale, nil, "/ae reset puts the window back")
    rowByLabel(page, "Hide modules for unloaded addons").switch:Click()
    check(not w.tabs.rxp:IsShown() and not w.tabs.almanac:IsShown(), "tabs of missing addons hidden")
    check(w.tabs.qol:IsShown() and w.tabs.settings:IsShown(), "the other tabs stay")
    rowByLabel(page, "Hide modules for unloaded addons").switch:Click()
    check(w.tabs.rxp:IsShown(), "and back")

    -- a module's switch works at once, in both directions
    page = openTab("qol")
    check(#page.rows > 0, "a running module shows its options")
    page.enable:Click()
    eq(AE.modules.qol.state, "off", "module turned off")
    eq(AllExtensionsDB.modules.qol.enabled, false, "and that is saved")
    check(not window().reloadBar:IsShown(), "no reload asked for")
    eq(#window().pages.qol.rows, 0, "off: a notice instead of options")
    window().pages.qol.enable:Click()
    eq(AE.modules.qol.state, "active", "turned on again: it runs")
    check(#window().pages.qol.rows > 0, "and its options are back")

    -- minimap button
    local b = AllExtensionsMinimapButton
    b:GetScript("OnEnter")(b)
    has(GameTooltip:Lines(), "RestedXP | Not installed", "minimap tooltip lists the tabs")
    has(GameTooltip:Lines(), "Quality of Life | Running", "minimap tooltip, running tab")
    b:GetScript("OnLeave")(b)
    b:Click("LeftButton")
    check(not w.frame:IsShown(), "minimap button closes the open window")
    b:Click("RightButton")
    check(w.frame:IsShown(), "right-click without a quick action opens it too")
    SlashCmdList.ALLEXTENSIONS("almanac")
    eq(window().active, "almanac", "/ae almanac opens that tab")
    SlashCmdList.ALLEXTENSIONS("quality of life")
    eq(window().active, "qol", "/ae <tab name> works too")
    SlashCmdList.ALLEXTENSIONS("Options")
    eq(window().active, "settings", "/ae options opens the settings tab")
    SlashCmdList.ALLEXTENSIONS("QualityOfLife")
    eq(window().active, "qol", "/ae <tab name> as one word, in any case")
    SlashCmdList.ALLEXTENSIONS("titan")
    eq(window().active, "qol", "/ae with a name that is no tab changes nothing")
    check(w.frame:IsShown(), "and leaves the window open")
    eq(AE:Command("rxp focus"), false, "/ae rxp focus without RestedXP is no command")
    eq(window().active, "rxp", "and opens the tab, which says why")
    SlashCmdList.ALLEXTENSIONS("qol")
    SlashCmdList.ALLEXTENSIONS("")
    check(not w.frame:IsShown(), "/ae closes the open window")
    AllExtensions_OnCompartmentClick()
    check(w.frame:IsShown(), "addon list entry opens it")
    AllExtensions_Toggle()
    check(not w.frame:IsShown(), "the key binding closes it")
    noErrors("fresh install")
end

-- Saved settings from an earlier session are used; a module that is off is not loaded.
function Scenarios.saved_settings()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = {
        version = 2,
        window = { scale = 1.2, left = 300, top = 700 },
        ui = { lastTab = "qol" },
        modules = { qol = { enabled = false, features = { ["no-gamepad"] = true } } },
    }
    local AE = start()
    eq(AE.modules.qol.state, "off", "module saved as off")
    check(not S.loaded.AllExtensions_QoL, "an off module is not loaded at all")
    eq(S.cvars.GamePadEnable, "1", "so the gamepad setting is untouched")
    AE:Open()
    local w = window()
    eq(w.frame:GetScale(), 1.2, "saved size")
    eq(w.active, "qol", "opens on the tab used last")
    eq(#w.pages.qol.rows, 0, "off: notice instead of options")
    w.pages.qol.enable:Click()
    eq(AE.modules.qol.state, "active", "turning it on loads and starts it, without a reload")
    check(not window().reloadBar:IsShown(), "no reload asked for")
    eq(S.cvars.GamePadEnable, "0", "and the feature that was saved as on does its job")
    noErrors("saved settings")
end

-- 1.0.0 kept one flat table per module. Each module's table becomes its "data", and the
-- module turns what it knows in there into features the first time it loads.
function Scenarios.upgrade_from_1_0_0()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = {
        window = { scale = 1.2 }, minimap = { hide = true }, ui = { lastTab = "qol" },
        modules = {
            qol = { groupLoot = true, groupLootRows = false, groupLootTooltip = true, noGamePad = true },
            almanac = { enabled = false, modifier = "CTRL" },
            rxp = {},
        },
    }
    AllExtensionsCharDB = { modules = { rxp = { focused = true, panels = false, keep = { [5] = true } } } }
    local AE = start()
    eq(AllExtensionsDB.version, 2, "the saved settings are marked as upgraded")
    eq(AllExtensionsCharDB.version, 2, "the character's too")
    local qol = AllExtensionsDB.modules.qol
    eq(qol.features["no-gamepad"], true, "gamepad switch kept")
    eq(qol.features["group-loot"], true, "loot competition kept")
    eq(qol.features["group-loot-icon"], false, "its icon stays off")
    eq(qol.features["group-loot-tooltip"], true, "its tooltip stays on")
    eq(next(qol.data), nil, "what the module took is gone from its old place")
    eq(S.cvars.GamePadEnable, "0", "and the feature runs")
    eq(AllExtensionsDB.window.scale, 1.2, "window size kept")
    eq(AllExtensionsDB.minimap.hide, true, "minimap choice kept")
    eq(AllExtensionsDB.modules.almanac.enabled, false, "a module that was off stays off")
    eq(AllExtensionsDB.modules.almanac.data.modifier, "CTRL", "its settings wait until it loads")
    eq(AllExtensionsCharDB.modules.rxp.data.focused, true, "a character's settings wait the same way")
    eq(AE.modules.almanac.state, "off", "and it was not loaded")
    noErrors("upgrade from 1.0.0")
end

---------------------------------------------------------------------------------------------
-- Quality of Life
---------------------------------------------------------------------------------------------

function Scenarios.no_gamepad()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = { version = 2, modules = { qol = { features = { ["no-gamepad"] = true } } } }
    S.LoadAddons()
    eq(S.cvars.GamePadEnable, "0", "switched off when the settings load, before PLAYER_LOGIN")
    S.cvars.GamePadEnable = "1" -- the client sets it again
    S.Fire("PLAYER_LOGIN")
    eq(S.cvars.GamePadEnable, "0", "and again at login")
    S.cvars.GamePadEnable = "1"
    S.Fire("PLAYER_ENTERING_WORLD", true, false)
    eq(S.cvars.GamePadEnable, "0", "and when entering the world")
    core():Open("qol")
    local row = rowByLabel(window().pages.qol, "Keep gamepad input off")
    row.switch:Click()
    S.cvars.GamePadEnable = "1"
    S.Fire("PLAYER_ENTERING_WORLD", false, false)
    eq(S.cvars.GamePadEnable, "1", "feature off: left alone")
    row.switch:Click()
    eq(S.cvars.GamePadEnable, "0", "feature on again: off at once")
    noErrors("no gamepad")
end

function Scenarios.no_gamepad_default_off()
    S.cvars.GamePadEnable = "1"
    start()
    eq(S.cvars.GamePadEnable, "1", "a new install does not touch the gamepad setting")
    eq(AllExtensionsDB.modules.qol.features["no-gamepad"], false, "the feature starts off")
    eq(AllExtensionsDB.modules.qol.features["group-loot"], true, "the other one starts on")
end

-- A standalone addon that does one feature's job blocks that feature, not the module.
function Scenarios.qol_feature_conflict()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = { version = 2, modules = { qol = { features = { ["no-gamepad"] = true } } } }
    -- NoGamePad comes after AllExtensions in the alphabet: it loads later in the login
    local AE = start({ NoGamePad = "1.0" })
    eq(S.cvars.GamePadEnable, "1", "the feature never ran, although the old addon loaded after the module")
    eq(AE.modules.qol.state, "active", "the module runs")
    eq(AE.modules.qol.featureById["no-gamepad"].running, false, "the feature the old addon does stays off")
    eq(AE.modules.qol.featureById["group-loot"].running, true, "the other features run")
    AE:Open("qol")
    local row = rowByLabel(window().pages.qol, "Keep gamepad input off")
    row:Refresh()
    check(not row.switch:IsEnabled(), "its switch is greyed out")
    row:GetScript("OnEnter")(row)
    has(GameTooltip:Lines(), "Blocked by NoGamePad.", "and says why")
    noErrors("feature conflict")
end

function Scenarios.group_finder_loot()
    S.class, S.level = "MAGE", 30
    local AE = start()
    local G = S.private.AllExtensions_QoL.GroupLoot
    local me = G.Me()
    eq(me.class, "MAGE", "you")
    local function verdict(class, level, role)
        local a = G.Competes(me, { class = class, level = level, role = role })
        local s = G.StatCompetes(me, { class = class, level = level, role = role })
        return tostring(a) .. "/" .. tostring(s)
    end
    eq(verdict("MAGE", 30), "sure/sure", "same class")
    eq(verdict("PRIEST", 30, "HEALER"), "sure/sure", "cloth and Intellect")
    eq(verdict("WARRIOR", 30, "TANK"), "nil/nil", "mail and Strength")
    eq(verdict("SHAMAN", 30, "DAMAGER"), "nil/maybe", "leather, maybe Intellect")
    eq(verdict("PALADIN", 30, "HEALER"), "nil/sure", "mail, Intellect")
    eq(G.ArmorOf({ class = "HUNTER", level = 39 }), "LEATHER", "hunters wear leather below 40")
    eq(G.ArmorOf({ class = "HUNTER", level = 40 }), "MAIL", "and mail from 40")

    S.listings[1] = { members = {
        { classFilename = "PRIEST", level = 30, name = "Holy", assignedRole = "HEALER" },
        { classFilename = "WARLOCK", level = 31, name = "Dotty", assignedRole = "DAMAGER" },
        { classFilename = "WARRIOR", level = 30, name = "Tanky", assignedRole = "TANK" },
        { classFilename = "PALADIN", level = 32, name = "Lighty", assignedRole = "HEALER" },
    } }
    local rating = G.Evaluate(1, me)
    local text = G.RowText(rating)
    has(text, "Cloth 2/4", "row text: armor count")
    has(text, "Intellect 3/4", "row text: stat count")
    local tip = G.Tooltip(rating)
    eq(#tip.rivals, 3, "tooltip names the three rivals")
    eq(tip.rivals[1].name, "Holy", "first rival")
    eq(G.Level(rating), "high", "two sure armor rivals: high")
    has(tip.heading, "Loot competition: ", "tooltip heading")
    has(tip.heading, "high", "names the level")
    has(tip.counts, "Cloth 2/4", "tooltip keeps the counts")
    S.listings[2] = { members = { { classFilename = "WARRIOR", level = 30, name = "Solo", lfgRoles = { tank = true } } } }
    eq(G.RowText(G.Evaluate(2, me)), nil, "a solo player who needs nothing of yours: no text")
    eq(G.Level(G.Evaluate(2, me)), "low", "and low")
    S.listings[3] = { members = { { classFilename = "PALADIN", level = 30, name = "Hally", lfgRoles = { healer = true } } } }
    eq(G.Level(G.Evaluate(3, me)), "medium", "one sure stat rival: medium")
    S.listings[4] = { members = { { classFilename = "SHAMAN", level = 30, name = "Shammy", lfgRoles = { dps = true } } } }
    eq(G.Level(G.Evaluate(4, me)), "low", "one maybe stat rival: low")
    has(G.Tooltip(G.Evaluate(4, me)).heading, "low", "and the heading says low")
    has(G.Tooltip(G.Evaluate(2, me)).heading, "none", "solo, nobody needs your loot: none")
    S.listings[5] = { members = {
        { classFilename = "WARRIOR", level = 30, name = "Axe", assignedRole = "TANK" },
        { classFilename = "ROGUE", level = 30, name = "Stab", assignedRole = "DAMAGER" },
    } }
    has(G.Tooltip(G.Evaluate(5, me)).heading, "none", "group, nobody needs your loot: none too")
    S.listings[5] = nil

    -- the game's Group Finder with two listings on screen, its rows built like
    -- LFGBrowseSearchEntryTemplate: Name, then for a solo player Level and ClassIcon,
    -- then the new-player icon
    LFGBrowseFrame = CreateFrame("Frame", "LFGBrowseFrame", UIParent)
    local rows = {}
    -- what the game's LFGBrowseSearchEntry_Update shows on the leader's line
    local function layout(row, id, leader, newPlayers)
        local solo = #S.listings[id].members == 1
        row.resultID = id
        row.Name:SetText(leader)
        row.Level:SetShown(solo)
        row.ClassIcon:SetShown(solo)
        row.NewPlayerFriendlyIcon:SetShown(newPlayers or false)
        row.NewPlayerFriendlyIcon:ClearAllPoints()
        row.NewPlayerFriendlyIcon:SetPoint("LEFT", solo and row.ClassIcon or row.Name, "RIGHT", 2, 0)
    end
    for id = 1, 2 do
        local row = CreateFrame("Button", nil, LFGBrowseFrame)
        row.Name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        row.Name:SetPoint("TOPLEFT", row, "TOPLEFT", 26, -6)
        row.Level = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        row.Level:SetPoint("BOTTOMLEFT", row.Name, "BOTTOMRIGHT", 4, -1)
        row.Level:SetText("Lvl 30")
        row.ClassIcon = row:CreateTexture(nil, "ARTWORK")
        row.ClassIcon:SetSize(18, 18)
        row.ClassIcon:SetPoint("BOTTOMLEFT", row.Level, "BOTTOMRIGHT", 3, -1)
        row.NewPlayerFriendlyIcon = row:CreateTexture(nil, "ARTWORK")
        row.ActivityName = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        layout(row, id, "Leader")
        rows[id] = row
    end
    LFGBrowseFrame.ScrollBox = { ForEachFrame = function(_, fn) for _, row in ipairs(rows) do fn(row) end end }
    local rowFilled = {} -- the list's "row filled" callbacks
    ScrollUtil = { AddInitializedFrameCallback = function(box, fn, owner)
        check(box == LFGBrowseFrame.ScrollBox, "listens to the Group Finder's own list")
        rowFilled[#rowFilled + 1] = fn
    end }
    local function fill(row, id, leader, newPlayers) -- the game reusing a row while scrolling
        layout(row, id, leader, newPlayers)
        for _, fn in ipairs(rowFilled) do fn(row, { resultID = id }) end
    end
    LFGBrowseSearchEntryTooltip = CreateFrame("Frame", "LFGBrowseSearchEntryTooltip", UIParent)
    LFGBrowseSearchEntryTooltip:SetSize(200, 100)
    LFGBrowseSearchEntryTooltip:Hide()
    S.Fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
    S.Update(0.3)
    local badge = G.Badge
    check(badge(rows[1]) ~= nil and badge(rows[1]):IsShown(), "listing 1 gets its icon")
    eq(badge(rows[1]).level, "high", "icon shows the level")
    local r, g = badge(rows[1]).ring:GetVertexColor()
    check(r == 1 and g < 0.5, "high: red ring")
    local ir, ig, ib = badge(rows[1]).icon:GetVertexColor()
    check(ir == 1 and ig == 1 and ib == 1 and not badge(rows[1]).icon:IsDesaturated(), "armor icon in its own colors")
    eq(badge(rows[1]):GetWidth(), 18, "as big as the game's class badge")
    check(badge(rows[1]).mask ~= nil, "icon cut round")
    local function after(row) local p, rel, relP = badge(row):GetPoint() return p == "LEFT" and relP == "RIGHT" and rel end
    eq(after(rows[1]), rows[1].Name, "group: right after the leader's name")
    check(badge(rows[2]) ~= nil and badge(rows[2]):IsShown(), "listing 2 gets an icon too")
    eq(badge(rows[2]).level, "low", "green: needs nothing of yours")
    eq(after(rows[2]), rows[2].ClassIcon, "solo: after the level and the class badge")

    local lootBox = function() return AllExtensionsGroupLootBox end
    badge(rows[1]):GetScript("OnEnter")(badge(rows[1]))
    check(lootBox() ~= nil and lootBox():IsShown(), "hovering the icon shows our box")
    local bp, brel, brelP, bx, by = lootBox():GetPoint()
    check(bp == "TOPLEFT" and brel == rows[1] and brelP == "TOPRIGHT" and bx == 8 and by == 38,
        "alone: where the game puts its listing tooltip")
    check(lootBox():GetWidth() >= 200, "alone: at least as wide as the game's tooltip")
    has(G.BoxText(), "Loot competition: ", "with the heading")
    has(G.BoxText(), "high", "and the level")
    has(G.BoxText(), "Holy", "and the rivals")
    has(G.BoxText(), "cloth", "and what they compete for")
    check(not G.BoxText():find("Priest", 1, true), "no class word: the name is in its class color")
    LFGBrowseSearchEntryTooltip:Show() -- the game's tooltip closing as the mouse moves onto the icon
    LFGBrowseSearchEntryTooltip:Hide()
    check(lootBox():IsShown(), "the game's tooltip closing keeps the icon's box")
    S.Update(0.3)
    check(lootBox():IsShown(), "and the timer keeps it while hovered")
    badge(rows[1]):GetScript("OnLeave")(badge(rows[1]))
    check(not lootBox():IsShown(), "and it goes when the mouse leaves")

    eq(#rowFilled, 1, "one row-filled callback")
    fill(rows[1], 3, "Averyverylongleadername") -- no timer tick in between
    eq(badge(rows[1]).level, "medium", "scrolled: the new listing's level at once")
    eq(after(rows[1]), rows[1].ClassIcon, "scrolled to a solo player: after the class badge at once")
    fill(rows[1], 3, "Hally", true)
    eq(after(rows[1]), rows[1].NewPlayerFriendlyIcon, "after the new-player icon when shown")
    fill(rows[1], 1, "Leader")
    eq(badge(rows[1]).level, "high", "scrolled back")
    eq(after(rows[1]), rows[1].Name, "and back after the name")

    S.listings[1].isDelisted = true -- the group stopped listing: you can't ask to join
    S.Fire("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
    S.Update(0.3)
    check(badge(rows[1]).icon:IsDesaturated(), "delisted: icon black and white, like the class badge")
    local dr, dg, db = badge(rows[1]).ring:GetVertexColor()
    check(dr == dg and dg == db, "delisted: ring grey")
    S.listings[1].isDelisted = nil
    S.Fire("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
    S.Update(0.3)
    check(not badge(rows[1]).icon:IsDesaturated(), "listed again: colors back")
    local lr, lg = badge(rows[1]).ring:GetVertexColor()
    check(lr == 1 and lg < 0.5, "listed again: red ring back")

    rows[1]._mouseOver = true
    LFGBrowseSearchEntryTooltip:Show()
    S.Update(0.3)
    check(AllExtensionsGroupLootBox ~= nil and AllExtensionsGroupLootBox:IsShown(), "box under the listing tooltip")
    eq(AllExtensionsGroupLootBox:GetWidth(), 200, "under: exactly as wide as the game's tooltip")
    LFGBrowseSearchEntryTooltip:SetWidth(264) -- the game sizes its tooltip per listing
    S.Update(0.1)
    eq(AllExtensionsGroupLootBox:GetWidth(), 264, "under: follows the game's tooltip width")
    local lb = AllExtensionsGroupLootBox
    check(lb.oneLine, "wide enough: one line per rival")
    local oneLineHeight = lb:GetHeight()

    -- a long name in the game's narrowest tooltip (the screenshot case): two lines, nothing cut
    S.listings[1].members[1].name = "Orrin Ashmantle"
    G.Invalidate()
    LFGBrowseSearchEntryTooltip:SetWidth(200)
    S.Update(0.1)
    eq(lb:GetWidth(), 200, "narrow: still the game's width")
    check(not lb.oneLine, "narrow: each rival on two lines")
    check(lb:GetHeight() > oneLineHeight, "narrow: the box grows down instead")
    for i, name in ipairs(lb.names) do
        if name:IsShown() then
            check(name:GetUnboundedStringWidth() <= name:GetWidth(), "name " .. i .. " not cut")
            local d = lb.details[i]
            check(d:GetUnboundedStringWidth() <= d:GetWidth(), "what " .. i .. " not cut")
            local _, rel, _, dx = d:GetPoint()
            check(rel == name and dx == 10, "what " .. i .. " under its name, indented")
        end
    end
    local _, rel2, _, x2 = lb.names[2]:GetPoint()
    check(rel2 == lb.details[1] and x2 == -10, "the next name back at the left edge, under the first rival")
    S.listings[1].members[1].name = "Holy"
    G.Invalidate()
    LFGBrowseSearchEntryTooltip:Hide()
    check(not AllExtensionsGroupLootBox:IsShown(), "box goes with the tooltip")

    -- the three features: the two displays stand under the one they need
    AE:Open("qol")
    local page = window().pages.qol
    eq(rowByLabel(page, "Armor icon next to the leader").spec.indent, 1, "the icon's switch is indented under its parent")
    rowByLabel(page, "Armor icon next to the leader").switch:Click()
    check(not badge(rows[1]):IsShown(), "icons off: hidden at once")
    rowByLabel(page, "Armor icon next to the leader").switch:Click()
    S.Update(0.3)
    check(badge(rows[1]):IsShown(), "icons on again")
    rowByLabel(page, "Loot competition in the Group Finder").switch:Click()
    check(not badge(rows[1]):IsShown(), "everything off: hidden at once")
    check(not rowByLabel(page, "Armor icon next to the leader").switch:IsEnabled(), "what is indented under it is greyed out")
    eq(rowByLabel(page, "Armor icon next to the leader").switch:GetChecked(), true, "and keeps its own state")
    LFGBrowseSearchEntryTooltip:Show()
    S.Update(0.3)
    check(not AllExtensionsGroupLootBox:IsShown(), "everything off: no box")
    S.Fire("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
    S.Update(0.3)
    check(not badge(rows[1]):IsShown(), "off: events and the timer no longer reach it")
    rowByLabel(page, "Loot competition in the Group Finder").switch:Click()
    S.Update(0.3)
    check(badge(rows[1]):IsShown(), "on again: the icons are back")
    check(AllExtensionsGroupLootBox:IsShown(), "and so is the box")
    noErrors("group finder loot")
end

---------------------------------------------------------------------------------------------
-- The contract for modules. tests\addons holds module folders whose content a scenario
-- decides: each calls a global function (TestKit, TestKitOther, ...) with the object it got
-- from AllExtensions:Module or AllExtensions:Integration.
---------------------------------------------------------------------------------------------

local function count(list, what)
    local n = 0
    for _, entry in ipairs(list) do
        if entry == what then n = n + 1 end
    end
    return n
end

-- A feature's code is reached only while the feature is on: the core cuts its hooks, events
-- and timers, and no "am I enabled" check is needed.
function Scenarios.feature_lifecycle()
    S.Install("AllExtensions_TestKit")
    local log = {}
    local function note(what) log[#log + 1] = what end
    local function said() return table.concat(log, ", ") end
    local target = { Ping = function() return "pong" end, Value = function(x) return x * 2 end }
    TestGlobal = function() end
    local button = CreateFrame("Button", nil, UIParent)
    button:SetScript("OnClick", function() note("own click") end)
    local guarded, handle
    TestKit = function(M)
        M:Feature({
            id = "probe", label = "Probe", desc = "For the tests.",
            start = function(f)
                handle = f
                note("start")
                f:Hook(target, "Ping", function() note("hook") end)
                f:Hook("TestGlobal", function(x) note("global hook " .. tostring(x)) end)
                f:Wrap(target, "Value", function(original, x) return original(x) + 1 end)
                f:HookScript(button, "OnEnter", function() note("enter") end)
                f:WrapScript(button, "OnClick", function(original, self, ...)
                    note("wrapped click")
                    return original(self, ...)
                end)
                f:Event("PLAYER_LEVEL_UP", function(event, level) note(event .. " " .. level) end)
                f:OnUpdate(function() note("update") end)
                f:Ticker(1, function() note("tick") end)
                f:OnLogin(function() note("login") end)
                guarded = f:Guard(function(x) note("guarded " .. x) end)
            end,
            on = function(f)
                note("on")
                f:After(2, function() note("after") end)
            end,
            off = function() note("off") end,
        })
    end
    S.LoadAddons()
    eq(said(), "start, on", "a feature starts when its folder loads, before login")
    log = {}
    S.Fire("PLAYER_LOGIN")
    eq(said(), "login", "f:OnLogin runs at login")

    local function poke()
        log = {}
        target.Ping()
        TestGlobal(7)
        button:GetScript("OnEnter")(button)
        button:Click()
        S.Fire("PLAYER_LEVEL_UP", 31)
        S.Update(0.1)
        guarded("x")
        S.Advance(2.5)
    end
    poke()
    eq(target.Value(5), 11, "on: the wrapped function answers through the feature")
    for _, what in ipairs({ "hook", "global hook 7", "enter", "wrapped click", "own click", "PLAYER_LEVEL_UP 31", "update", "guarded x", "after" }) do
        eq(count(log, what), 1, "on: " .. what)
    end
    eq(count(log, "tick"), 2, "on: the ticker ticks")

    local AE = core()
    local feat = AE.modules.kit.featureById.probe
    log = {}
    AE.Units.SetFeature(feat, false)
    eq(said(), "off", "turned off: off runs")
    eq(AllExtensionsDB.modules.kit.features.probe, false, "the core saves the state")
    poke()
    eq(said(), "own click", "off: nothing reaches the feature, and what it wrapped works as before")
    eq(target.Value(5), 10, "off: the wrapped function answers as it did")
    eq(target.Ping(), "pong", "off: the hooked function still works")

    log = {}
    AE.Units.SetFeature(feat, true)
    eq(said(), "on", "turned on again: on runs, start does not run twice")
    poke()
    eq(count(log, "hook") + count(log, "enter") + count(log, "update") + count(log, "PLAYER_LEVEL_UP 31"), 4, "on again: everything is connected again")
    eq(target.Value(5), 11, "and the wrap answers again")

    -- the handle is strict
    local ok, err = pcall(function() return handle.Frobnicate end)
    check(not ok and tostring(err):find("no 'Frobnicate'", 1, true), "a method the handle does not have is an error")
    check(not pcall(function() handle.state = 1 end), "and it holds no state of the feature")
    check(not pcall(function() return handle.settings.nothing end), "a setting that was not declared cannot be read")
    noErrors("feature lifecycle")
end

-- Declarations are checked when they are made: a switch dressed up as a setting, an unknown
-- field, a name used twice are errors in the author's file, not surprises for the player.
function Scenarios.declarations_are_checked()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestSecond")
    local problems, M = {}, nil
    local function bad(what, fn)
        local ok, err = pcall(fn)
        problems[what] = ok and "accepted" or tostring(err)
    end
    local function setting(extra)
        local spec = { id = "x", label = "X" }
        for key, value in pairs(extra) do spec[key] = value end
        return function() M:Setting(spec) end
    end
    TestKit = function(m)
        M = m
        m:Feature({ id = "base", base = true })
        m:Feature({ id = "one", label = "One" })
        bad("a toggle", setting({ kind = "toggle", default = true }))
        bad("a boolean default", setting({ kind = "choice", options = { "a", "b" }, default = true }))
        bad("an on/off choice", setting({ kind = "choice", options = { "On", "Off" }, default = "On" }))
        bad("a shown/hidden choice", setting({ kind = "choice", default = "s",
            options = { { key = "s", label = "Shown" }, { key = "h", label = "Hidden" } } }))
        bad("one option", setting({ kind = "choice", options = { "a" }, default = "a" }))
        bad("a default that is no option", setting({ kind = "choice", options = { "a", "b" }, default = "c" }))
        bad("a number without a range", setting({ kind = "number", default = 1 }))
        bad("a kind that does not exist", setting({ kind = "text", default = "" }))
        bad("an unknown field", function() m:Feature({ id = "two", label = "Two", enabled = true }) end)
        bad("an id used twice", function() m:Feature({ id = "one", label = "Again" }) end)
        bad("needing what comes later", function() m:Feature({ id = "three", label = "Three", needs = "later" }) end)
        bad("a bad id", function() m:Feature({ id = "Bad Id", label = "X" }) end)
        bad("no label", function() m:Feature({ id = "four" }) end)
        bad("a base feature that starts off", function() m:Feature({ id = "five", base = true, default = false }) end)
        bad("a job that does not exist", function() m:Job("nonsense") end)
        bad("a command of two kinds", function() m:Command({ name = "x", run = function() end, feature = "one" }) end)
        bad("a command for a feature without a switch", function() m:Command({ name = "x", feature = "base" }) end)
        bad("a method that does not exist", function() return m.Frobnicate end)
        bad("a field set on the object", function() m.foo = 1 end)
        m:Setting({ id = "size", kind = "choice", label = "Size", options = { "Small", "Large" }, default = "Small" })
        m:Setting({ id = "count", kind = "number", label = "Count", min = 1, max = 5, default = 3 })
    end
    TestSecond = function(m)
        bad("a job the TOC does not name", function() m:Job("route") end)
        bad("an integration's call in a module", function() AllExtensions:Integration("AllExtensions_TestSecond") end)
        bad("another addon's name", function() AllExtensions:Module("AllExtensions_TestKit") end)
    end
    local AE = start()
    local n = 0
    for what, problem in pairs(problems) do
        n = n + 1
        check(problem ~= "accepted", what .. " is refused")
    end
    eq(n, 22, "every bad declaration was tried")
    has(problems["a toggle"], "never on or off", "a switch as a setting: the error says what to do")
    has(problems["an on/off choice"], "declare a feature", "the same for a choice of On and Off")
    has(problems["a shown/hidden choice"], "declare a feature", "and of Shown and Hidden")
    has(problems["an unknown field"], "unknown field 'enabled'", "an unknown field is named")
    has(problems["a job the TOC does not name"], "X-AllExtensions-Uses", "a job must be in the TOC")
    eq(#AE.modules.kit.features, 2, "only what was declared rightly exists")

    -- settings are strict
    eq(M.settings.size, "Small", "a setting starts at its default")
    eq(AllExtensionsDB.modules.kit.settings.size, "Small", "which is saved at once")
    check(not pcall(function() return M.settings.sise end), "a setting that was not declared cannot be read")
    check(not pcall(function() M.settings.size = "Huge" end), "a value the setting does not allow cannot be written")
    M.settings.size = "Large"
    eq(M.settings.size, "Large", "a value it allows can")
    check(not pcall(function() M.settings.count = 9 end), "a number outside its range cannot be written")
    check(not pcall(function() M:Feature({ id = "late", label = "Late" }) end), "nothing is declared after the folder has loaded")
    noErrors("declarations")
end

-- The window draws what was declared: no page is built by a module.
function Scenarios.rows_from_declarations()
    S.Install("AllExtensions_TestKit")
    local changed, pressed = {}, 0
    TestKit = function(M)
        M:Setting({
            id = "mode", kind = "choice", label = "Mode", desc = "How it works.", default = "a",
            options = { { key = "a", label = "First" }, { key = "b", label = "Second" } },
            changed = function(value) changed[#changed + 1] = "mode " .. value end,
        })
        M:Action({ label = "Press me", button = "Go", run = function() pressed = pressed + 1 end })
        M:Note("A paragraph without a control.")
        M:Feature({
            id = "parent", label = "Parent", desc = "Has things under it.",
            settings = {
                { id = "amount", kind = "number", label = "Amount", min = 0, max = 1, step = 0.25, default = 0.5,
                    changed = function(value) changed[#changed + 1] = "amount " .. value end },
            },
            actions = { { label = "Parent action", run = function() pressed = pressed + 10 end } },
            notes = { "About the parent." },
        })
        M:Feature({ id = "child", label = "Child", needs = "parent" })
        M:Feature({ id = "grandchild", label = "Grandchild", needs = "child", default = false })
        M:Feature({ id = "hidden", base = true, settings = {
            { id = "key", kind = "choice", label = "Key to hold", options = { "Alt", "Ctrl" }, default = "Alt" },
        } })
    end
    local AE = start()
    AE:Open("kit")
    local page = window().pages.kit
    local drawn = {}
    for _, row in ipairs(page.rows) do
        drawn[#drawn + 1] = (row.spec.label or "(note)") .. " " .. (row.spec.indent or 0)
    end
    eq(table.concat(drawn, " | "),
        "Mode 0 | Press me 0 | (note) 0 | Parent 0 | Amount 1 | Parent action 1 | (note) 1 | Child 1 | Grandchild 2 | Key to hold 0",
        "rows in the order declared, each under the switch it goes off with")
    exercise(page, "kit")

    local mode = rowByLabel(page, "Mode")
    mode.drop:Click()
    mode.spec.set("b")
    eq(changed[#changed], "mode b", "a choice tells its owner")
    eq(AllExtensionsDB.modules.kit.settings.mode, "b", "and is saved by the core")
    local amount = rowByLabel(page, "Amount")
    amount.stepper.plus:Click()
    eq(AllExtensionsDB.modules.kit.settings["parent.amount"], 0.75, "a number steps up")
    eq(changed[#changed], "amount 0.75", "and tells its owner")
    amount.stepper.plus:Click()
    amount.stepper.plus:Click()
    eq(AllExtensionsDB.modules.kit.settings["parent.amount"], 1, "and stops at its maximum")
    amount.stepper.minus:Click()
    eq(AllExtensionsDB.modules.kit.settings["parent.amount"], 0.75, "and steps down")
    rowByLabel(page, "Press me").button:Click()
    eq(pressed, 1, "an action runs its function")

    -- what is indented under a switch goes off with it: greyed out, not hidden
    rowByLabel(page, "Parent").switch:Click()
    eq(#page.rows, 10, "every row is still there")
    check(not amount.stepper.plus:IsEnabled() and not amount.stepper.minus:IsEnabled(), "the setting under it is greyed out")
    check(not rowByLabel(page, "Parent action").button:IsEnabled(), "and its action")
    check(not rowByLabel(page, "Child").switch:IsEnabled(), "and the feature that needs it")
    check(rowByLabel(page, "Mode").drop:IsEnabled(), "the module's own setting is not")
    local told = #changed
    amount.spec.set(0.25)
    eq(#changed, told, "a setting changed while its feature is off: the feature is not told")
    eq(AllExtensionsDB.modules.kit.settings["parent.amount"], 0.25, "but the value is kept")
    eq(AE.modules.kit.featureById.child.running, false, "the feature that needs it stopped")
    eq(AllExtensionsDB.modules.kit.features.child, true, "and keeps its own state")
    rowByLabel(page, "Parent").switch:Click()
    eq(AE.modules.kit.featureById.child.running, true, "so it runs again with its parent")
    noErrors("rows from declarations")
end

-- The command format. A module declares commands; a feature's switch can be one.
function Scenarios.commands()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestSecond")
    local ran, light = {}, false
    local function note(what) return function() ran[#ran + 1] = what end end
    TestKit = function(M)
        M:Feature({ id = "lamp", label = "Lamp", default = false })
        M:Command({ name = "ping", alias = { "say hello" }, summary = "Say hello", run = note("ping") })
        M:Command({
            name = "light", on = { "bright" }, off = { "dark" },
            get = function() return light end, set = function(on) light = on end,
        })
        M:Command({ name = "lamp", feature = "lamp", on = { "lit" }, off = { "out" } })
        M:Command({ name = "glow", needs = "lamp", run = note("glow") })
        M:Command({ name = "both", run = note("kit both") })
        M:Command({ name = "reset", run = note("kit reset") })
        M:Command({ name = "boom", run = function() error("boom") end })
    end
    TestSecond = function(M)
        M:Command({ name = "both", run = note("second both") })
    end
    local AE = start()
    eq(AE.modules.kit.state, "active", "module runs with its commands")
    eq(AE.modules.kit.commandList[1][1], "/ae kit ping", "a command with a summary is listed on the card")

    -- one command, typed many ways
    local ways = {
        "kit ping", "kitping", "  KIT   Ping  ", "kit-ping", "test kit ping", "TestKit: ping",
        "testkitping", "ping", "kit say hello", "kit sayhello", "kit say_hello", "sayhello",
    }
    for _, typed in ipairs(ways) do
        eq(AE:Command(typed), true, "/ae " .. typed .. " is understood")
    end
    eq(#ran, #ways, "and each of them ran the command once")
    check(not AE.UI.IsShown(), "a command does not open the window")
    eq(AE:Command("kit ping twice"), false, "a word after a command that takes none")
    eq(#ran, #ways, "runs nothing")
    eq(window().active, "kit", "and opens the tab named")

    -- a switch
    eq(AE:Command("kit light"), true, "a switch alone")
    eq(light, true, "flips")
    AE:Command("kit light toggle")
    eq(light, false, "toggle flips it back")
    for typed, wanted in pairs({
        ["kit light on"] = true, ["light off"] = false, ["kit light bright"] = true, ["kitlightdark"] = false,
        ["KIT Light SHOW"] = true, ["kit light hide"] = false, ["kit light enable"] = true, ["light disable"] = false,
    }) do
        light = not wanted
        AE:Command(typed)
        eq(light, wanted, "/ae " .. typed)
        AE:Command(typed)
        eq(light, wanted, "/ae " .. typed .. " again changes nothing")
    end
    light = false
    eq(AE:Command("kit light dim"), false, "a switch with a word it does not know")
    eq(light, false, "stays as it was")

    -- a feature's switch as a command
    local lamp = AE.modules.kit.featureById.lamp
    eq(AE:Command("kit glow"), false, "a command that needs a feature is none while the feature is off")
    eq(AE:Command("kit lamp"), true, "a feature's command")
    eq(lamp.running, true, "turns the feature on")
    eq(rowByLabel(window().pages.kit, "Lamp").switch:GetChecked(), true, "and the open window's switch follows")
    eq(AE:Command("kit glow"), true, "now the command that needs it runs")
    AE:Command("kit lamp out")
    eq(lamp.running, false, "its own word for off")
    AE:Command("lamp lit")
    eq(lamp.running, true, "its own word for on, without the tab")

    -- the same name in two tabs, and in a tab and the window
    ran = {}
    eq(AE:Command("both"), false, "a command two tabs have needs its tab")
    eq(#ran, 0, "and runs neither without")
    AE:Command("kit both")
    AE:Command("second both")
    eq(table.concat(ran, ", "), "kit both, second both", "with the tab, each runs its own")
    ran = {}
    AllExtensionsDB.window.scale = 1.2
    AE:Command("reset")
    eq(AllExtensionsDB.window.scale, nil, "/ae reset is the window's command")
    eq(#ran, 0, "not the tab's")
    AE:Command("kit reset")
    eq(ran[1], "kit reset", "/ae kit reset is the tab's")

    -- tabs, and what is not understood
    AE:Command("second")
    eq(window().active, "second", "/ae second opens the tab")
    eq(AE:Command("kit settings"), true, "/ae kit settings")
    eq(window().active, "kit", "opens the tab")
    eq(AE:Command("second nonsense"), false, "a tab with a word that is no command of it")
    eq(window().active, "second", "opens the tab")
    eq(AE:Command("nonsense"), false, "a word that is nothing")
    eq(window().active, "second", "leaves the window as it is")
    eq(AE:Command(""), true, "/ae alone")
    check(not AE.UI.IsShown(), "closes the open window")
    eq(AE:Command(nil), true, "/ae with no text at all")
    check(AE.UI.IsShown(), "opens it")

    -- a module that is off has no commands
    ran = {}
    AE.Units.SetEnabled(AE.modules.kit, false)
    eq(AE:Command("kit ping"), false, "a module that is off has no commands")
    eq(#ran, 0, "nothing ran")
    AE.Units.SetEnabled(AE.modules.kit, true)
    eq(AE:Command("kit ping"), true, "on again: its commands are back")

    -- a command that fails
    eq(#S.errors, 0, "no errors so far" .. (S.errors[1] and (" (" .. S.errors[1] .. ")") or ""))
    eq(AE:Command("kit boom"), true, "a failing command was still the one meant")
    eq(#S.errors, 1, "its error goes to the error handler")
    has(S.errors[1], "/ae boom", "named after the command")
end

-- A feature that fails while starting is marked; the others, and the other modules, carry on.
function Scenarios.feature_error()
    S.Install("AllExtensions_TestKit")
    local good = 0
    TestKit = function(M)
        M:Feature({ id = "bad", label = "Bad", start = function() error("boom") end })
        M:Feature({ id = "depends", label = "Depends on it", needs = "bad", on = function() good = good + 100 end })
        M:Feature({ id = "good", label = "Good", on = function() good = good + 1 end })
        M:Feature({ id = "noisy", label = "Noisy", start = function(f)
            f:Event("PLAYER_LEVEL_UP", function() error("in a callback") end)
        end })
    end
    local AE = start()
    local kit = AE.modules.kit
    eq(kit.state, "active", "the module runs")
    has(kit.featureById.bad.error, "boom", "the failed feature keeps its error")
    eq(kit.featureById.bad.running, false, "and does not run")
    eq(good, 1, "the next feature runs; the one that needs the failed one does not")
    eq(AE.modules.qol.state, "active", "the other modules run")
    eq(#S.errors, 1, "the error went to the error handler once")
    has(S.errors[1], "kit/bad", "named after the feature")
    AE:Open("kit")
    local row = rowByLabel(window().pages.kit, "Bad")
    row:Refresh()
    check(not row.switch:IsEnabled(), "its switch is greyed out")
    -- an error in a hook or an event is kept quietly: these run often
    S.Fire("PLAYER_LEVEL_UP", 2)
    S.Fire("PLAYER_LEVEL_UP", 3)
    eq(#S.errors, 1, "an error in a callback opens no error window")
    eq(#AllExtensions.errors, 2, "it is kept once in AllExtensions.errors")
    has(AllExtensions.errors[2], "kit/noisy PLAYER_LEVEL_UP", "named after the feature and the event")
end

---------------------------------------------------------------------------------------------
-- Forks: several folders with the same module
---------------------------------------------------------------------------------------------

local function forkKit(loaded)
    local size = { id = "size", kind = "choice", label = "Size", options = { "Small", "Large" }, default = "Small" }
    TestKit = function(M, addon)
        loaded[#loaded + 1] = addon
        M:Setting(size)
        M:Feature({ id = "one", label = "One" })
    end
    TestKitFork = function(M, addon)
        loaded[#loaded + 1] = addon
        M:Setting(size)
        M:Feature({ id = "one", label = "One, improved" })
        M:Feature({ id = "extra", label = "Extra" })
        loaded.path = M:Path("Textures\\mark")
    end
end

-- A fork that turns up next to the module in use does not take over. The player switches to
-- it in the window; code is swapped at the next load.
function Scenarios.fork_appears()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Fork")
    AllExtensionsDB = { version = 2, modules = { kit = {
        source = "AllExtensions_TestKit", features = { one = false }, settings = { size = "Large" },
    } } }
    local loaded = {}
    forkKit(loaded)
    local AE = start()
    local kit = AE.modules.kit
    eq(#kit.sources, 2, "both folders offer the module")
    eq(table.concat(loaded, ", "), "AllExtensions_TestKit", "the one in use runs, and only that one")
    check(not S.loaded.AllExtensions_TestKit_Fork, "the fork is not loaded")
    eq(#AE.order, 5, "one tab for the module, not two")

    AE:Open("kit")
    local page = window().pages.kit
    check(page.source ~= nil, "with several folders the card offers the choice")
    check(not window().reloadBar:IsShown(), "no reload asked for yet")
    page.source:Click()
    AE.Units.SetSource(kit, "AllExtensions_TestKit_Fork")
    eq(AllExtensionsDB.modules.kit.source, "AllExtensions_TestKit_Fork", "the choice is saved")
    check(window().reloadBar:IsShown(), "the other folder runs after a reload: the window says so")
    eq(kit.loadedSource.addon, "AllExtensions_TestKit", "until then the loaded one keeps running")
    for _, child in ipairs({ window().reloadBar:GetChildren() }) do child:Click() end
    eq(S.reloads, 1, "the reload button reloads")
    AE.Units.SetSource(kit, "AllExtensions_TestKit")
    check(not window().reloadBar:IsShown(), "choosing the loaded one again: no reload needed")
    noErrors("fork appears")
end

-- The fork was chosen: it runs, with the features and settings the player had.
function Scenarios.fork_chosen()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Fork")
    AllExtensionsDB = { version = 2, modules = { kit = {
        source = "AllExtensions_TestKit_Fork", features = { one = false }, settings = { size = "Large" },
    } } }
    local loaded = {}
    forkKit(loaded)
    local AE = start()
    local kit = AE.modules.kit
    eq(table.concat(loaded, ", "), "AllExtensions_TestKit_Fork", "the chosen folder runs")
    check(not S.loaded.AllExtensions_TestKit, "the original is not loaded")
    eq(kit.label, "Kit fork", "the window names it as the fork's TOC does")
    eq(kit.featureById.one.running, false, "a feature the player had turned off stays off")
    eq(S.private.AllExtensions_TestKit_Fork.unit.settings.size, "Large", "settings carry over")
    eq(kit.featureById.extra.running, true, "what the fork adds starts on")
    eq(loaded.path, "Interface\\AddOns\\AllExtensions_TestKit_Fork\\Textures\\mark", "a file path follows the folder that runs")
    noErrors("fork chosen")
end

-- The first time, and when the saved folder is gone: the shortest folder name.
function Scenarios.fork_fallbacks()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Fork")
    S.Install("AllExtensions_TestSecond")
    AllExtensionsDB = { version = 2, modules = { second = { source = "AllExtensions_Gone" } } }
    local loaded = {}
    forkKit(loaded)
    local AE = start()
    eq(AllExtensionsDB.modules.kit.source, "AllExtensions_TestKit", "nothing saved: the shortest folder name")
    eq(AllExtensionsDB.modules.second.source, "AllExtensions_TestSecond", "saved folder gone: the one that is there")
    eq(AE.modules.second.state, "active", "and the module runs")
    noErrors("fork fallbacks")
end

-- A folder turned off in the game's AddOns list is not a choice.
function Scenarios.fork_disabled()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Fork")
    S.Install("AllExtensions_TestSecond")
    S.disabled.AllExtensions_TestKit = true
    S.disabled.AllExtensions_TestSecond = true
    local loaded = {}
    forkKit(loaded)
    local AE = start()
    eq(#AE.modules.kit.sources, 1, "only the enabled folder is offered")
    eq(table.concat(loaded, ", "), "AllExtensions_TestKit_Fork", "and runs")
    eq(AE.modules.second, nil, "a module whose only folder is turned off is not listed")
    noErrors("fork disabled")
end

-- Folders that cannot run say why, and their code is not run.
function Scenarios.modules_that_cannot_run()
    S.Install("AllExtensions_TestNewer")
    S.Install("AllExtensions_TestEager")
    local called = {}
    TestNewer = function() called.newer = true end
    TestEager = function() called.eager = true end
    local AE = start()
    eq(AE.modules.newer.state, "outdated", "a module for a newer API waits for an update")
    check(not S.loaded.AllExtensions_TestNewer and not called.newer, "and is not loaded")
    eq(AE.modules.eager.state, "error", "a module that is not load on demand is refused")
    has(AE.modules.eager.error, "LoadOnDemand", "with the reason")
    check(not called.eager, "the game loaded its file, but it got no module to declare into")
    eq(#S.errors, 1, "its author sees one error")
    has(S.errors[1], "LoadOnDemand: 1", "which says what the TOC needs")
    AE:Open("newer")
    eq(#window().pages.newer.rows, 0, "a notice instead of options")
    AE:Open("eager")
    eq(#window().pages.eager.rows, 0, "here too")
end

---------------------------------------------------------------------------------------------
-- Integrations
---------------------------------------------------------------------------------------------

local function kitWithOther(log)
    local kit = {}
    TestKit = function(M)
        kit.M = M
        M.shared.Answer = function() return 42 end
        M:Feature({ id = "panel", label = "Panel" })
    end
    TestKitOther = function(I)
        kit.I = I
        I:Setting({ id = "size", kind = "choice", label = "Mark size", options = { "Small", "Large" }, default = "Small" })
        I:Feature({
            id = "marks", label = "Marks", perCharacter = true,
            start = function(f)
                f:Listen("changed", function(what) log[#log + 1] = "heard " .. what end)
            end,
            on = function() log[#log + 1] = "marks on, the module says " .. I.module.Answer() end,
            off = function() log[#log + 1] = "marks off" end,
        })
        I:Feature({ id = "extra", label = "Extra on the panel", needs = "panel" })
    end
    return kit
end

function Scenarios.integrations()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    local log = {}
    local kit = kitWithOther(log)
    local AE = start({ Other = "2.0" })
    local module = AE.modules.kit
    local other = module.integrationById.other
    eq(other.state, "active", "the integration runs once its addon has loaded")
    eq(other.label, "Other Addon · Ann", "named after its addon and its author, from its TOC")
    eq(table.concat(log, ", "), "marks on, the module says 42", "it reaches the module through what the module shares")
    kit.M:Fire("changed", "the step")
    eq(log[#log], "heard the step", "and hears the module's signals")
    eq(AllExtensionsCharDB.modules.kit.integrations.other.features.marks, true, "its state is saved under the module, here for the character")
    eq(AllExtensionsDB.modules.kit.integrations.other.settings.size, "Small", "and its settings")
    check(not pcall(function() return kit.I.shared end), "an integration has no shared table of its own")
    check(not pcall(function() kit.I:Command({ name = "x", run = function() end }) end), "and no commands")

    -- one section per integration, after the module's own
    AE:Open("kit")
    local page = window().pages.kit
    local drawn = {}
    for _, row in ipairs(page.rows) do drawn[#drawn + 1] = row.spec.label end
    eq(table.concat(drawn, " | "), "Panel | Mark size | Marks | Extra on the panel", "the module's rows, then the integration's")
    check(page.sections.other ~= nil, "the integration's heading has its own switch")
    exercise(page, "kit with an integration")

    -- a feature of the integration that needs one of the module
    local extra = other.featureById.extra
    eq(extra.running, true, "runs while the module's feature runs")
    rowByLabel(page, "Panel").switch:Click()
    eq(extra.running, false, "and stops with it")
    local row = rowByLabel(page, "Extra on the panel")
    check(not row.switch:IsEnabled(), "its switch is greyed out")
    row:GetScript("OnEnter")(row)
    rowByLabel(page, "Panel").switch:Click()
    eq(extra.running, true, "and runs again with it")

    -- the integration's switch
    wipe(log)
    page.sections.other:Click()
    eq(other.state, "off", "turned off with the switch on its heading")
    eq(table.concat(log, ", "), "marks off", "its features go off")
    eq(AllExtensionsDB.modules.kit.integrations.other.enabled, false, "and that is saved")
    eq(module.state, "active", "the module itself keeps running")
    window().pages.kit.sections.other:Click()
    eq(other.state, "active", "and on again")

    -- the module's switch covers its integrations
    wipe(log)
    AE.Units.SetEnabled(module, false)
    eq(other.state, "idle", "the module is off: its integration waits")
    eq(table.concat(log, ", "), "marks off", "and its features are off")
    kit.M:Fire("changed", "nothing")
    eq(#log, 1, "nobody listens while they are off")
    AE.Units.SetEnabled(module, true)
    eq(other.state, "active", "on again together")
    noErrors("integrations")
end

-- An integration whose addon is not there waits, and starts when the addon loads.
function Scenarios.integration_waits()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    local log = {}
    kitWithOther(log)
    local AE = start()
    local other = AE.modules.kit.integrationById.other
    eq(other.state, "missing", "without its addon the integration waits")
    check(not S.loaded.AllExtensions_TestKit_Other, "and is not loaded")
    AE:Open("kit")
    local page = window().pages.kit
    check(page.sections.other ~= nil, "its section is there")
    has(page.rows[#page.rows].spec.text, "Other Addon is not installed.", "and says what is missing")
    -- the addon is load on demand itself and arrives in the middle of the session
    S.installed.Other, S.loaded.Other = true, true
    S.Fire("ADDON_LOADED", "Other")
    eq(other.state, "active", "its addon loaded: the integration starts")
    eq(#log, 1, "and its feature is on")
    check(hasRow(window().pages.kit, "Marks"), "the open window shows its rows")
    noErrors("integration waits")
end

-- A fork of an integration: the same rule as for a module. The one in use keeps running, and
-- its section offers the choice.
function Scenarios.integration_fork()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    S.Install("AllExtensions_TestKit_Other_Fork")
    AllExtensionsDB = { version = 2, modules = { kit = { integrations = { other = {
        source = "AllExtensions_TestKit_Other", features = { marks = false },
    } } } } }
    local loaded = {}
    TestKit = function(M) M:Feature({ id = "panel", label = "Panel" }) end
    TestKitOther = function(I, addon)
        loaded[#loaded + 1] = addon
        I:Feature({ id = "marks", label = "Marks" })
    end
    TestKitOtherFork = function(I, addon)
        loaded[#loaded + 1] = addon
        I:Feature({ id = "marks", label = "Marks, improved" })
    end
    local AE = start({ Other = "2.0" })
    local other = AE.modules.kit.integrationById.other
    eq(#other.sources, 2, "both folders offer the integration")
    eq(#AE.modules.kit.integrations, 1, "which is still one integration")
    eq(table.concat(loaded, ", "), "AllExtensions_TestKit_Other", "the one in use runs, and only that one")
    eq(other.featureById.marks.running, false, "with the state the player had")

    AE:Open("kit")
    local page = window().pages.kit
    local row = rowByLabel(page, "Source")
    row.drop:Click()
    row.spec.set("AllExtensions_TestKit_Other_Fork")
    eq(AllExtensionsDB.modules.kit.integrations.other.source, "AllExtensions_TestKit_Other_Fork", "the choice is saved")
    check(window().reloadBar:IsShown(), "the other folder runs after a reload")
    eq(other.loadedSource.addon, "AllExtensions_TestKit_Other", "until then the loaded one keeps running")
    rowByLabel(window().pages.kit, "Source").spec.set("AllExtensions_TestKit_Other")
    check(not window().reloadBar:IsShown(), "choosing the loaded one again: no reload needed")
    noErrors("integration fork")
end

---------------------------------------------------------------------------------------------
-- Shared jobs
---------------------------------------------------------------------------------------------

-- The game's own map pin, as far as the route job uses it.
local function fakeMapPin()
    local pin = {}
    C_Map.SetUserWaypoint = function(point) pin.at = point end
    C_Map.HasUserWaypoint = function() return pin.at ~= nil end
    C_Map.ClearUserWaypoint = function() pin.at = nil end
    UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { map = map, x = x, y = y } end }
    return pin
end

-- Routes: Shortest Path Forever first, then TomTom, then the game's map pin. One route at a time.
function Scenarios.route_job()
    S.Install("AllExtensions_TestKit")
    local route
    TestKit = function(M) route = M:Job("route") end
    start()
    local spot = { map = 1436, x = 0.5, y = 0.25, title = "There" }
    eq(route.Provider(spot), nil, "nobody to route with")
    eq(route.Start(spot), nil, "so no route starts")
    check(not pcall(function() route.Start = nil end), "a module cannot change the job")
    check(not pcall(function() return route.Frobnicate end), "or call what it does not have")

    -- the game's map pin
    local pin = fakeMapPin()
    local ended = {}
    local function onEnd(reason) ended[#ended + 1] = reason end
    eq(route.Start(spot, onEnd), "Map pin", "the map pin takes it")
    eq(pin.at.map, 1436, "the pin is set")
    check(route.Active(), "the route runs")
    eq(route.Title(), "There", "under its title")
    eq(route.Provider({ zone = "Westfall", x = 0.5, y = 0.5 }), nil, "a place known only by its zone's name: the pin cannot take it")
    pin.at = nil -- you arrived, or removed the pin on the map
    S.Advance(1.5)
    eq(table.concat(ended, ", "), "ended", "the caller hears that the route is over")
    check(not route.Active(), "and it is")

    -- TomTom comes before the pin
    local added, removed
    TomTom = {
        AddWaypoint = function(_, map, x, y, options)
            added = { map, x, y, options.title }
            return "uid 1"
        end,
        RemoveWaypoint = function(_, uid) removed = uid end,
    }
    eq(route.Start(spot, onEnd), "TomTom", "TomTom takes it before the map pin")
    eq(added[4], "There", "with the title")
    eq(pin.at, nil, "and no pin is set")
    route.Stop()
    eq(removed, "uid 1", "stopping removes the waypoint")
    eq(ended[2], "stopped", "and the caller hears it")

    -- Shortest Path Forever comes first
    local owners, started, why = {}, {}, nil
    ShortestPathForever = { API = {
        NavigateRoute = function(owner, stops)
            started[#started + 1] = owner .. " " .. tostring(stops[1].title)
            owners[owner] = true
            return true
        end,
        CurrentStop = function(owner) return owners[owner] end,
        Cancel = function(owner) owners[owner] = nil end,
        Ended = function() return why end,
    } }
    eq(route.Start(spot, onEnd), "Shortest Path Forever", "Shortest Path Forever takes it first")
    eq(started[1], "AllExtensions There", "as a route of ours")
    check(not route.HandsBack(), "nothing to hand back")
    local second = {}
    eq(route.Start({ map = 1436, x = 0.1, y = 0.1, title = "Elsewhere" }, function(reason) second[#second + 1] = reason end),
        "Shortest Path Forever", "a second route")
    eq(ended[3], "replaced", "replaces the first, whose caller hears it")
    eq(route.Title(), "Elsewhere", "one route at a time")
    owners.AllExtensions = nil -- arrived
    S.Advance(1.5)
    eq(second[1], "ended", "arriving ends it")

    -- Shortest Path was following the guide: the guide gets its route back
    RXP = { arrowFrame = { element = { zone = 1433, x = 30, y = 40, title = "RXP_WARN_Next step", step = { active = true } } } }
    owners.RestedXP = true
    route.Start(spot, onEnd)
    check(route.HandsBack(), "a route that took over from the guide says so")
    owners.RestedXP = nil -- our route replaced the guide's
    route.Stop()
    eq(started[#started], "RestedXP Next step", "stopping ours starts the guide's route again")
    owners.RestedXP = true
    route.Start(spot, onEnd)
    owners.RestedXP, why = nil, "replaced"
    local before = #started
    route.Stop()
    eq(#started, before, "but not when another route replaced ours")
    noErrors("route job")
end

-- Quest data: Questie answers; without it every question has an empty answer.
local function fakeQuestie(quests, npcs)
    local modules = {
        QuestieDB = {
            QueryQuestSingle = function(id, field) return quests[id] and quests[id][field] end,
            QueryNPCSingle = function(id, field) return npcs and npcs[id] and npcs[id][field] end,
            QueryObjectSingle = function() end,
            QueryItemSingle = function(id, field) return field == "name" and id == 77 and "Odd Letter" or nil end,
            QuestPointers = quests,
        },
        ZoneDB = {
            GetUiMapIdByAreaId = function(_, area) return area == 40 and 1436 or nil end,
            GetParentZoneId = function() end,
            IsDungeonZone = function(area) return area == 209 end,
        },
        QuestXP = { GetQuestLogRewardXP = function(_, id) return quests[id] and quests[id].xp end, db = {} },
    }
    QuestieLoader = { ImportModule = function(_, name) return modules[name] end }
    return modules
end

function Scenarios.questdata_job()
    S.Install("AllExtensions_TestKit")
    local quests
    TestKit = function(M) quests = M:Job("questdata") end
    local AE = start()
    check(not quests.Ready(), "no provider yet")
    eq(quests.Name(5), nil, "no name")
    eq(quests.ForPlayer(5), true, "nothing says you cannot take it")
    eq(#quests.Starts(5), 0, "no places")
    local all, any = quests.Before(5)
    eq(#all + #any, 0, "no quests before it")
    eq(quests.IsDungeon(5), false, "not known as a dungeon quest")
    local who, state = AE.Jobs.Status("questdata")
    eq(who .. " " .. state, "Questie missing", "the window says who is missing")

    fakeQuestie({
        [5] = { name = "The People's Militia", questLevel = 12, requiredLevel = 9, preQuestGroup = { 3, -4 },
            preQuestSingle = { 1, 2 }, exclusiveTo = { 9 }, startedBy = { { 234 }, nil, { 77 } }, xp = 850 },
        [6] = { name = "Deep in the Deadmines", zoneOrSort = 209, requiredRaces = 1 },
    }, {
        [234] = { name = "Gryan Stoutmantle", friendlyToFaction = "AH", spawns = { [40] = { { 56.3, 47.5 } } } },
    })
    check(quests.Ready(), "Questie loaded: the job has a provider")
    eq(quests.Name(5), "The People's Militia", "name")
    eq(quests.Level(5) .. "/" .. quests.RequiredLevel(5), "12/9", "levels")
    all, any = quests.Before(5)
    eq(table.concat(all, ",") .. " | " .. table.concat(any, ","), "3,4 | 1,2", "quests before it, without Questie's minus signs")
    eq(quests.ExclusiveTo(5)[1], 9, "exclusive quests")
    local spots = quests.Starts(5)
    eq(#spots, 1, "one place to pick it up")
    eq(spots[1].name .. " " .. spots[1].map .. " " .. spots[1].x, "Gryan Stoutmantle 1436 0.563", "who, on which map, where")
    eq(quests.StartItem(5), "Odd Letter", "the item that starts it")
    eq(quests.XP(5), 850, "XP")
    eq(quests.IsDungeon(6), true, "a quest set in a dungeon zone")
    eq(quests.ForPlayer(6), false, "a quest for another race") -- the stand-in's character is race 2
    eq(#quests.All(), 2, "every quest it knows")
    who, state = AE.Jobs.Status("questdata")
    eq(who .. " " .. state, "Questie loaded", "the window says who answers")
    noErrors("questdata job")
end

---------------------------------------------------------------------------------------------
-- Almanac
---------------------------------------------------------------------------------------------

-- An Almanac quest row and the tooltip Almanac shows for it.
local function almanacRow(id, lines)
    AlmanacFrame = AlmanacFrame or CreateFrame("Frame", "AlmanacFrame", UIParent)
    local row = CreateFrame("Button", nil, AlmanacFrame)
    row.questID = id
    row.clicks = 0
    row:SetScript("OnClick", function(self) self.clicks = self.clicks + 1 end)
    function row:Hover()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("The People's Militia")
        for _, line in ipairs(lines or {}) do GameTooltip:AddDoubleLine(line[1], line[2]) end
        GameTooltip:Show()
    end
    return row
end

local GRYAN = { { "Starts", "Gryan Stoutmantle, Westfall (56.3, 47.5)" }, { "Ends", "Gryan Stoutmantle, Westfall (56.3, 47.5)" } }

function Scenarios.almanac_route()
    local sent = {}
    SlashCmdList.SHORTESTPATHFOREVER = function(msg) sent[#sent + 1] = msg end
    local AE = start({ Almanac = "1.0.1", ShortestPathForever = "1.43.14" })
    eq(AE.modules.almanac.state, "active", "module runs with Almanac")
    check(S.loaded.AllExtensions_Almanac, "its folder was loaded when Almanac had loaded")

    local row = almanacRow(123, GRYAN)
    row:Hover()
    has(GameTooltip:Lines(), "Alt-click: route to Gryan Stoutmantle (Westfall)", "tooltip says where the click goes")
    local lines = GameTooltip:NumLines()
    GameTooltip:Show()
    eq(GameTooltip:NumLines(), lines, "the line is added once")

    row:Click()
    eq(row.clicks, 1, "a plain click stays Almanac's")
    eq(#sent, 0, "and routes nowhere")
    S.keys.ALT = true
    row:Click()
    eq(row.clicks, 1, "Alt-click is not passed on")
    eq(sent[1], "way Westfall 56.30 47.50 Gryan Stoutmantle", "Alt-click sends the /path way line")

    -- a quest in the log, not finished: its objective from the game's map data
    S.quests = { { questID = 123, title = "The People's Militia" } }
    S.questsOnMap = { [1436] = { { questID = 123, x = 0.412, y = 0.665 } } }
    row:Hover()
    has(GameTooltip:Lines(), "Alt-click: route to the quest objective", "in the log: objective")
    row:Click()
    eq(sent[2], "way #1436 41.20 66.50 The People's Militia", "objective by map id")
    S.quests[1].isComplete = true
    row:Hover()
    has(GameTooltip:Lines(), "for turn-in", "finished: hand it in")
    S.keys.ALT = false

    -- the key is a setting, not a switch
    AE:Open("almanac")
    local page = window().pages.almanac
    exercise(page, "almanac")
    rowByLabel(page, "Key to hold").drop:Click()
    rowByLabel(page, "Key to hold").spec.set("CTRL")
    eq(AllExtensionsDB.modules.almanac.settings.modifier, "CTRL", "the key is saved by the core")
    S.quests = {}
    row:Hover()
    has(GameTooltip:Lines(), "Ctrl-click: route to", "the other key is named in the tooltip")
    S.keys.ALT = true
    row:Click()
    eq(row.clicks, 2, "Alt-click is a plain click now")
    S.keys.ALT, S.keys.CTRL = false, true
    row:Click()
    eq(#sent, 3, "Ctrl-click routes")
    for _, option in ipairs(page.rows) do
        check(option.spec.kind ~= "toggle", "no switch beside Enable module: " .. tostring(option.spec.label))
    end

    -- the module's switch works at once
    page.enable:Click()
    row:Hover()
    check(not GameTooltip:Lines():find("click:", 1, true), "module off: no line in Almanac's tooltip")
    row:Click()
    eq(row.clicks, 3, "module off: the click is Almanac's own again")
    eq(#sent, 3, "and routes nowhere")
    window().pages.almanac.enable:Click()
    row:Click()
    eq(#sent, 4, "module on again: the click routes")
    S.keys.CTRL = false
    noErrors("almanac route")
end

-- Without a route addon: a place on a known map goes to the game's map pin; a place known
-- only by its zone's name needs Shortest Path Forever.
function Scenarios.almanac_without_shortest_path()
    local pin = fakeMapPin()
    start({ Almanac = "1.0.1" })
    local unknown = almanacRow(5)
    unknown:Hover()
    has(GameTooltip:Lines(), "Alt-click: quest location unknown", "no place known: says so")
    local row = almanacRow(123, GRYAN)
    row:Hover()
    has(GameTooltip:Lines(), "Alt-click: needs Shortest Path Forever", "a zone's name only: says what is missing")
    S.keys.ALT = true
    row:Click()
    eq(pin.at, nil, "and the click routes nowhere")
    S.quests = { { questID = 123, title = "The People's Militia" } }
    S.questsOnMap = { [1436] = { { questID = 123, x = 0.412, y = 0.665 } } }
    row:Hover()
    has(GameTooltip:Lines(), "Alt-click: route to the quest objective", "a place on a known map can be routed to")
    row:Click()
    eq(pin.at and pin.at.map, 1436, "with the game's map pin")
    noErrors("almanac without shortest path")
end

-- The old standalone addon is still enabled: the module stays off and says why.
function Scenarios.almanac_conflict()
    local AE = start({ Almanac = "1.0.1", AlmanacRoute = "1.2" })
    eq(AE.modules.almanac.state, "conflict", "module waits")
    check(not S.loaded.AllExtensions_Almanac, "and its folder is not loaded")
    AE:Open("almanac")
    eq(#window().pages.almanac.rows, 0, "notice instead of options")
    noErrors("almanac conflict")
end

-- 1.0.0's saved key becomes the setting's value.
function Scenarios.almanac_upgrade()
    AllExtensionsDB = { modules = { almanac = { modifier = "CTRL" } } }
    start({ Almanac = "1.0.1" })
    eq(AllExtensionsDB.modules.almanac.settings.modifier, "CTRL", "the key chosen in 1.0.0 is kept")
    eq(AllExtensionsDB.modules.almanac.data.modifier, nil, "and gone from its old place")
    local row = almanacRow(5)
    row:Hover()
    has(GameTooltip:Lines(), "Ctrl-click:", "and used")
    noErrors("almanac upgrade")
end

---------------------------------------------------------------------------------------------
-- ItemTree: a small fake of the Professions tab's recipe card and of ItemTree's prices
---------------------------------------------------------------------------------------------

local function fakeItemTree(prices)
    local used = {}
    ItemTree = {
        Theme = { Colorise = function(_, text) return text end },
        Prices = {
            Lowest = function(id) return prices.lowest[id] end,
            Vendor = function(id) return prices.vendor[id] end,
        },
        Professions = { pane = {
            nodePool = { used = used },
            names = { [2] = "Raw Fish" },
            CoinText = function(copper) return copper .. "c" end,
            SectionIndent = function() return "  " end,
            ItemName = function(names, id) return names[id] end,
        } },
    }
    -- A card whose hover shows "To reach 100 (on its own):", 20 crafts at 20c of materials each.
    local card = CreateFrame("Button", nil, UIParent)
    card.alone = { { text = "To reach 100 (on its own):", right = "20 crafts" } }
    card.rect = { node = { out = 1, cost = {
        crafts = 20, toRank = 100, copper = 400, priced = true,
        parts = { { item = 2, count = 20, copper = 400 } },
    } } }
    used[1] = card
    function card:Hover()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Brilliant Smallfish")
        GameTooltip:AddDoubleLine(self.alone[1].text, self.alone[1].right)
        GameTooltip:Show()
    end
    return card
end

function Scenarios.itemtree_profit()
    -- sells for 1s on the auction house (95c after the 5% cut) and 6c at a vendor
    local prices = { lowest = { [1] = 100 }, vendor = { [1] = 6 } }
    local card = fakeItemTree(prices)
    local AE = start({ ItemTree = "v1.3.0" })
    eq(AE.modules.itemtree.state, "active", "module runs with ItemTree")
    check(S.loaded.AllExtensions_ItemTree, "its folder was loaded when ItemTree had loaded")

    card:Hover()
    local lines = GameTooltip:Lines()
    has(lines, "Sells for:", "the sale head")
    has(lines, "  Auction house | 95c", "one item on the auction house, after the 5% cut")
    has(lines, "  Vendor | 6c", "one item at a vendor")
    check(lines:find("Sells for:", 1, true) < lines:find("Profit per craft:", 1, true), "the sale comes before the profit")
    has(lines, "Profit per craft:", "the per craft head")
    has(lines, "  Auction house | +75c", "95c a sale less 20c of materials")
    has(lines, "  Vendor | -14c", "6c a sale less 20c: a loss")
    has(lines, "Profit to reach 100:", "the head names the level ItemTree's section reaches")
    has(lines, "  Auction house | +1500c", "20 sales of 95c less 400c")
    has(lines, "  Vendor | -280c", "20 sales of 6c less 400c")
    local count = GameTooltip:NumLines()
    GameTooltip:Show()
    eq(GameTooltip:NumLines(), count, "the lines are added once")

    -- the pattern or the trainer fee counts in the climb, not per craft
    card.rect.node.cost.copper, card.rect.node.cost.fee = 500, 100
    card:Hover()
    has(GameTooltip:Lines(), "  Auction house | +75c", "per craft: materials only")
    has(GameTooltip:Lines(), "  Auction house | +1400c", "the climb: with the fee")

    -- two made per craft
    card.rect.node.n = 2
    card:Hover()
    has(GameTooltip:Lines(), "  Vendor | -8c", "two sales of 6c less 20c")
    has(GameTooltip:Lines(), "Sells for (each):", "the sale is for one of the two")
    has(GameTooltip:Lines(), "  Vendor | 6c", "one item, not the craft's two")
    card.rect.node.n, card.rect.node.cost.copper, card.rect.node.cost.fee = nil, 400, nil

    -- the cut is a setting
    AE:Open("itemtree")
    local page = window().pages.itemtree
    exercise(page, "itemtree")
    rowByLabel(page, "Auction house cut").spec.set(15)
    eq(AllExtensionsDB.modules.itemtree.settings.cut, 15, "the cut is saved by the core")
    card:Hover()
    has(GameTooltip:Lines(), "  Auction house | +65c", "85c a sale less 20c")
    rowByLabel(page, "Auction house cut").spec.set(5)

    -- no auction price: the vendor alone
    prices.lowest[1] = nil
    card:Hover()
    has(GameTooltip:Lines(), "  Auction house | No price", "no auction price: the sale says so")
    check(not GameTooltip:Lines():find("Auction house | +", 1, true) and not GameTooltip:Lines():find("Auction house | -", 1, true),
        "no auction price: no auction profit row")
    has(GameTooltip:Lines(), "  Vendor | -14c", "the vendor row stays")

    -- no price at all: the sale says so, the profit is unknown
    prices.vendor[1] = nil
    card:Hover()
    has(GameTooltip:Lines(), "  Vendor | No price", "no vendor price")
    has(GameTooltip:Lines(), "Profit unknown: no price for", "no price either way: no profit")
    prices.vendor[1] = 6

    -- a material without a price
    prices.lowest[1] = 100
    card.rect.node.cost.priced = false
    card.rect.node.cost.parts[1].copper = nil
    card:Hover()
    has(GameTooltip:Lines(), "Profit unknown: no price for Raw Fish", "says which material has no price")
    check(not GameTooltip:Lines():find("Profit per craft", 1, true), "and no profit")
    has(GameTooltip:Lines(), "  Auction house | 95c", "the sale stays")
    card.rect.node.cost.priced = true
    card.rect.node.cost.parts[1].copper = 400

    -- a card ItemTree has no crafts for: the sale alone
    local cost = card.rect.node.cost
    card.rect.node.cost = nil
    card:Hover()
    has(GameTooltip:Lines(), "  Vendor | 6c", "no cost: the sale is still shown")
    check(not GameTooltip:Lines():find("Profit", 1, true), "no cost: no profit lines")
    card.rect.node.cost = cost

    -- a frame that is not a card on the canvas, and a card without the section
    local other = CreateFrame("Button", nil, UIParent)
    other.alone, other.rect = card.alone, card.rect
    GameTooltip:SetOwner(other, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Brilliant Smallfish")
    GameTooltip:Show()
    eq(GameTooltip:NumLines(), 1, "a frame outside the canvas gets nothing")
    card.alone = nil
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Brilliant Smallfish")
    GameTooltip:Show()
    eq(GameTooltip:NumLines(), 1, "a card without the section gets nothing")
    card.alone = { { text = "To reach 100 (on its own):", right = "20 crafts" } }

    -- the module's switch works at once
    page.enable:Click()
    card:Hover()
    check(not GameTooltip:Lines():find("Profit", 1, true), "module off: no profit lines")
    check(not GameTooltip:Lines():find("Sells for", 1, true), "module off: no sale lines")
    page.enable:Click()
    card:Hover()
    has(GameTooltip:Lines(), "Profit per craft:", "module on again: the lines are back")
    ItemTree = nil
    noErrors("itemtree profit")
end

---------------------------------------------------------------------------------------------
-- RestedXP: a small fake of the parts of RXPGuides the module touches
---------------------------------------------------------------------------------------------

local function fakeRXP()
    local frame = CreateFrame("Frame", "RXPFrame", UIParent, "BackdropTemplate")
    frame:SetSize(250, 300)
    frame.activeSteps = {}
    RXP = {
        RXPFrame = frame,
        settings = { profile = { guideFontSize = 9 } },
        currentGuide = { name = "20-22 Test Zone", group = "RestedXP Test (A)", steps = {}, key = "k" },
        guideTextColors = {},
        SetStep = function() end,
        UpdateStepCompletion = function() end,
        GetNpcName = function(id) return "from RXP " .. id end,
    }
end

-- The features of the module as the character has them saved.
local function rxpFeatures() return AllExtensionsCharDB.modules.rxp.features end

function Scenarios.rxp_module()
    fakeRXP()
    local AE = start({ RXPGuides = "v4.11.38" })
    local mod = AE.modules.rxp
    eq(mod.state, "active", "module runs with RestedXP" .. (mod.error and (": " .. mod.error) or ""))
    check(S.loaded.AllExtensions_RestedXP, "its folder was loaded when RestedXP Guides had loaded")
    check(type(SlashCmdList.ALLEXTENSIONS_RXPFOCUS) == "function", "/rxpfocus is registered")
    eq(RXP.GetNpcName(42), "from RXP 42", "RestedXP's own functions are left as they are")
    eq(mod.commandList[1][1], "/ae rxp focus", "its main command is on the card")

    S.Advance(30) -- the checks scheduled at login
    AE:Open("rxp")
    local page = window().pages.rxp
    local drawn = {}
    for _, row in ipairs(page.rows) do
        if row.spec.label then drawn[#drawn + 1] = row.spec.label .. " " .. (row.spec.indent or 0) end
    end
    eq(table.concat(drawn, " | "), "Track only step quests 0 | Reset quest choices 0 | Show guide panels 0 | Missing quests 1 | "
        .. "Unavailable quests 1 | Quests not needed 1 | Mark quests needed later 0", "the module's own section")
    check(page.sections.questie ~= nil and page.sections.almanac ~= nil, "its integrations have their sections")
    eq(mod.integrationById.questie.state, "missing", "the one for Questie waits for Questie")
    eq(mod.integrationById.almanac.label, "Almanac · Oldkisik", "each named after its addon and author")
    exercise(page, "rxp")

    -- the tracker follows the guide's steps
    S.quests = { { questID = 1, title = "Step quest" }, { questID = 2, title = "Other quest" } }
    RXP.RXPFrame.activeSteps = { { elements = { { tag = "turnin", questId = 1 } } } }
    local focus = rowByLabel(page, "Track only step quests")
    eq(rxpFeatures()["step-quests"], false, "all quests mode to begin with")
    focus.switch:Click()
    check(S.watched[1] and not S.watched[2], "step quests mode: only the step's quest is tracked")
    focus.switch:Click()
    check(S.watched[1] and S.watched[2], "all quests mode: everything is tracked again")
    C_QuestLog.RemoveQuestWatch(2) -- untracked by hand
    focus.switch:Click()
    focus.switch:Click()
    check(S.watched[1] and not S.watched[2], "a quest you untracked in all quests mode stays untracked")
    rowByLabel(page, "Reset quest choices").button:Click()
    check(S.watched[2], "Reset quest choices forgets that")

    -- commands
    local feat = mod.featureById["step-quests"]
    SlashCmdList.ALLEXTENSIONS("rxp focus")
    eq(rxpFeatures()["step-quests"], true, "/ae rxp focus switches to step quests")
    eq(focus.switch:GetChecked(), true, "and the tab's switch follows")
    SlashCmdList.ALLEXTENSIONS("rxpfocus")
    eq(rxpFeatures()["step-quests"], false, "/ae rxpfocus switches it back")
    for typed, wanted in pairs({
        ["rxp focus all"] = false, ["rxp focus only"] = true, ["RXP-Focus off"] = false, ["rxp focus on"] = true,
        ["focus all"] = false, ["focus steps"] = true, ["restedxp tracker all"] = false, ["rested xp track only"] = true,
    }) do
        AE.Units.SetFeature(feat, not wanted)
        SlashCmdList.ALLEXTENSIONS(typed)
        eq(rxpFeatures()["step-quests"], wanted, "/ae " .. typed)
    end
    AE.Units.SetFeature(feat, true)
    eq(AE:Command("rxp focus sometimes"), false, "/ae rxp focus with a word it does not know")
    eq(rxpFeatures()["step-quests"], true, "changes nothing")

    -- the standalone addon's command
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("")
    eq(rxpFeatures()["step-quests"], false, "/rxpfocus switches the mode")
    eq(focus.switch:GetChecked(), false, "and the tab's switch follows")
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("only")
    eq(rxpFeatures()["step-quests"], true, "/rxpfocus only")
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("all")
    eq(rxpFeatures()["step-quests"], false, "/rxpfocus all")

    local data = AllExtensionsCharDB.modules.rxp.data
    data.keep[5] = true
    SlashCmdList.ALLEXTENSIONS("rxp reset")
    eq(data.keep[5], nil, "/ae rxp reset forgets your own choices")
    data.keep[5] = true
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("reset")
    eq(data.keep[5], nil, "/rxpfocus reset too")
    data.keep[5] = true
    SlashCmdList.ALLEXTENSIONS("reset")
    eq(data.keep[5], true, "/ae reset is the window's and leaves them")
    data.keep[5] = nil

    -- Skip ahead (Resync.lua) is in `git stash` ("RestedXP skip ahead"), with its checks.
    check(S.private.AllExtensions_RestedXP.Resync == nil, "skip ahead is not loaded")
    eq(AE:Command("rxp resync"), false, "/ae rxp resync is no command now")

    SlashCmdList.ALLEXTENSIONS("settings")
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("settings")
    eq(window().active, "rxp", "/rxpfocus settings opens the tab")
    SlashCmdList.ALLEXTENSIONS("settings")
    SlashCmdList.ALLEXTENSIONS("rxp options")
    eq(window().active, "rxp", "/ae rxp options too")

    -- the module's switch works at once
    AE.Units.SetFeature(feat, true)
    check(not S.watched[2], "step quests mode before the module goes off")
    AE.Units.SetEnabled(mod, false)
    check(S.watched[2], "module off: the tracker has all your quests again")
    eq(AE:Command("rxp focus"), false, "and the module's commands are gone")
    AE.Units.SetEnabled(mod, true)
    check(not S.watched[2], "module on: step quests mode again")
    S.Advance(10)
    noErrors("rxp module")
end

-- The old standalone addon is still enabled: the module stays off and says why.
function Scenarios.rxp_conflict()
    fakeRXP()
    local AE = start({ RXPGuides = "v4.11.38", RXPQuestFocus = "1.9" })
    eq(AE.modules.rxp.state, "conflict", "module waits")
    check(not S.loaded.AllExtensions_RestedXP, "and its folder is not loaded")
    AE:Open("rxp")
    eq(#window().pages.rxp.rows, 0, "notice instead of options")
    noErrors("conflict")
end

-- Missing quests: a chain quest the current steps pick up and turn in is not "behind".
-- 35-37 Northern Stranglethorn, step 17: accept and turn in Welcome to the Jungle (583), then
-- accept Raptor Mastery (194) and Tiger Mastery (185), which need 583 first.
function Scenarios.rxp_missing_same_step()
    fakeRXP()
    fakeQuestie({ [194] = { preQuestSingle = { 583 } }, [185] = { preQuestSingle = { 583 } } })
    local step = { elements = {
        { tag = "accept", questId = 583 },
        { tag = "turnin", questId = 583 },
        { tag = "turnin", questId = 5762 },
        { tag = "accept", questId = 194 },
        { tag = "accept", questId = 185 },
    } }
    RXP.RXPFrame.activeSteps = { step }
    S.quests = { { questID = 5762, title = "Hemet Nesingwary" } }
    start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPMissing
    check(not (panel and panel:IsShown()), "no missing quests when the step picks up and turns in 583"
        .. (panel and panel:IsShown() and (" (" .. tostring(panel.tab.text:GetText()) .. ")") or ""))

    -- Control: a step that only turns in 583, without picking it up, still lists both.
    table.remove(step.elements, 1)
    S.Fire("QUEST_REMOVED", 1)
    S.Advance(5)
    panel = _G.AllExtensionsRXPMissing
    check(panel and panel:IsShown(), "missing quests shown when 583 is neither in the log nor picked up here")
    eq(panel and panel.tab.text:GetText(), "Missing quests (3)", "583 itself and both follow-ups")
    noErrors("missing quests, same step")
end

-- Unavailable quests: a quest the current steps pick up but your level doesn't allow yet.
-- 35-37 guide at level 36: Nothing But the Truth needs level 37. The quest ID is made up.
function Scenarios.rxp_unavailable_level()
    fakeRXP()
    fakeQuestie({ [9100] = { requiredLevel = 37, name = "Nothing But the Truth" } })
    RXP.RXPFrame.activeSteps = { { elements = { { tag = "accept", questId = 9100 } } } }
    RXP.currentGuide.steps = RXP.RXPFrame.activeSteps
    S.level = 36
    local AE = start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local missing, panel = _G.AllExtensionsRXPMissing, _G.AllExtensionsRXPUnavailable
    check(not (missing and missing:IsShown()), "not in Missing quests")
    check(panel and panel:IsShown(), "Unavailable quests shown for a quest your level doesn't allow")
    eq(panel and panel.tab.text:GetText(), "Unavailable quest", "one row")
    local text = panel and panel.rows[1].text:GetText() or ""
    has(text, "Nothing But the Truth", "the row names the quest")
    has(text, "needs level 37", "and the level it needs")

    --@do-not-package@
    -- The demo shows the same row (the guide has no 3-quest chain for its other row).
    SlashCmdList.ALLEXTENSIONS("rxp demo on")
    eq(panel.tab.text:GetText(), "Unavailable quest - demo", "/ae rxp demo shows the level row")
    has(panel.rows[1].text:GetText() or "", "needs level 37", "with the level it needs")
    check(not missing:IsShown(), "and nothing in Missing quests")
    SlashCmdList.ALLEXTENSIONS("rxp demo off")
    eq(panel.tab.text:GetText(), "Unavailable quest", "demo off: the real row again")
    --@end-do-not-package@

    -- Its own switch: off hides the panel and doesn't move the row to Missing quests.
    AE:Open("rxp")
    local page = window().pages.rxp
    local row = rowByLabel(page, "Unavailable quests")
    row.switch:Click()
    check(not panel:IsShown(), "switch off: panel hidden")
    check(not missing:IsShown(), "and the quest is not in Missing quests")
    row.switch:Click()
    check(panel:IsShown(), "switch on: panel back")

    -- The switch above it covers all three panels.
    rowByLabel(page, "Show guide panels").switch:Click()
    check(not panel:IsShown(), "guide panels off: panel hidden")
    check(not row.switch:IsEnabled(), "and the switch under it is greyed out")
    --@do-not-package@
    eq(AE:Command("rxp demo on"), false, "the demo is no command while the panels are off")
    --@end-do-not-package@
    S.Fire("PLAYER_LEVEL_UP", 36)
    S.Advance(5)
    check(not panel:IsShown(), "and nothing brings it back")
    rowByLabel(page, "Show guide panels").switch:Click()
    check(panel:IsShown(), "guide panels on: the panel is back at once")

    S.level = 37
    S.Fire("PLAYER_LEVEL_UP", 37)
    S.Advance(5)
    check(not panel:IsShown(), "the row goes away once you reach the level")
    noErrors("unavailable quests, level")
end

--@do-not-package@
-- The demo's level row in a guide at your level: it comes from the next guide (RXP's #next).
function Scenarios.rxp_demo_level_next_guide()
    fakeRXP()
    fakeQuestie({ [9100] = { requiredLevel = 30 }, [9200] = { requiredLevel = 38, name = "Quest of the Next Guide" } })
    RXP.RXPFrame.activeSteps = { { elements = { { tag = "accept", questId = 9100 } } } }
    RXP.currentGuide.steps = RXP.RXPFrame.activeSteps
    RXP.currentGuide.next = "22-24 Next Zone"
    RXP.FetchGuide = function(_, _, name)
        if name == "22-24 Next Zone" then
            return { name = name, steps = { { elements = { { tag = "accept", questId = 9200 } } } } }
        end
    end
    S.level = 36
    start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPUnavailable
    check(not (panel and panel:IsShown()), "nothing unavailable: the step's quest needs level 30")

    SlashCmdList.ALLEXTENSIONS("rxp demo on")
    eq(panel and panel.tab.text:GetText(), "Unavailable quest - demo", "the demo shows a level row")
    local text = panel and panel.rows[1].text:GetText() or ""
    has(text, "Quest of the Next Guide", "from the next guide")
    has(text, "needs level 38", "with the level it needs")
    SlashCmdList.ALLEXTENSIONS("rxp demo off")
    noErrors("demo level row from the next guide")
end
--@end-do-not-package@

-- Missing quests: an auction house step (#ah) buys an item for a quest you pick up later.
-- 37-38 Swamp of Sorrows: buy a Moonsteel Broadsword (3853) for Jarl Needs a Blade (1203),
-- which the next guide picks up and turns in.
function Scenarios.rxp_missing_auction_house()
    fakeRXP()
    local step = { ah = "", elements = {
        { tag = "collect", id = 3853, questId = 1203, objFlags = 1 },
    } }
    RXP.RXPFrame.activeSteps = { step }
    start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPMissing
    check(not (panel and panel:IsShown()), "no missing quest for an item bought at the auction house"
        .. (panel and panel:IsShown() and (" (" .. tostring(panel.tab.text:GetText()) .. ")") or ""))

    -- Control: the same collect in a step without #ah still lists the quest.
    step.ah = nil
    S.Fire("QUEST_REMOVED", 1)
    S.Advance(5)
    panel = _G.AllExtensionsRXPMissing
    check(panel and panel:IsShown(), "missing quest shown for the same collect outside an auction house step")
    noErrors("missing quests, auction house")
end

-- Missing quests: a vendor step collects an item the quest doesn't ask for. 38-39 Alterac:
-- buy a Great Axe (2531) from Geoffrey, ".collect 2531,1,503,1": Gol'dir (503) only ends the
-- step once it is turned in, and the guide picks it up much later.
function Scenarios.rxp_missing_vendor_collect()
    fakeRXP()
    fakeQuestie({
        [503] = { name = "Gol'dir" },
        [1203] = { name = "Jarl Needs a Blade", objectives = { nil, nil, { { 3853 } } } },
    })
    local step = { elements = { { tag = "collect", id = 2531, questId = 503, objFlags = 1 } } }
    RXP.RXPFrame.activeSteps = { step }
    start({ RXPGuides = "v4.11.40", Questie = "12.12.0" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPMissing
    check(not (panel and panel:IsShown()), "no missing quest for an item the quest doesn't ask for"
        .. (panel and panel:IsShown() and (" (" .. tostring(panel.tab.text:GetText()) .. ")") or ""))

    -- Control: an item the quest asks for still needs the quest.
    step.elements[1] = { tag = "collect", id = 3853, questId = 1203, objFlags = 1 }
    S.Fire("QUEST_REMOVED", 1)
    S.Advance(5)
    panel = _G.AllExtensionsRXPMissing
    check(panel and panel:IsShown(), "missing quest shown for a collect of the quest's own item")

    -- Control: a quest Questie doesn't know still counts.
    step.elements[1] = { tag = "collect", id = 2531, questId = 9999, objFlags = 1 }
    S.Fire("QUEST_REMOVED", 1)
    S.Advance(5)
    panel = _G.AllExtensionsRXPMissing
    check(panel and panel:IsShown(), "missing quest shown when the quest's items are unknown")
    noErrors("missing quests, vendor collect")
end

-- A missing quest row routes through the shared job, and the panel offers to stop the route.
function Scenarios.rxp_route_from_panel()
    fakeRXP()
    fakeQuestie({
        [700] = { name = "Far Away", startedBy = { { 234 } } },
    }, { [234] = { name = "Gryan Stoutmantle", friendlyToFaction = "AH", spawns = { [40] = { { 56.3, 47.5 } } } } })
    local pin = fakeMapPin()
    RXP.RXPFrame.activeSteps = { { elements = { { tag = "turnin", questId = 700 } } } }
    start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPMissing
    check(panel and panel:IsShown(), "the quest the step turns in is missing")
    has(panel.rows[1].text:GetText() or "", "Gryan Stoutmantle", "the row says where to pick it up")
    panel.rows[1]:Click("LeftButton")
    eq(pin.at and pin.at.map, 1436, "a click routes there, here with the game's map pin")
    check(panel.action:IsShown(), "and the panel offers to stop the route")
    panel.action:Click()
    eq(pin.at, nil, "which removes the pin")
    check(not panel.action:IsShown(), "and its own tab")
    noErrors("route from a panel")
end

-- What 1.0.0 saved for the character becomes features, here and in the integrations.
function Scenarios.rxp_upgrade()
    fakeRXP()
    fakeQuestie({})
    AllExtensionsCharDB = { modules = { rxp = {
        hideLowMap = false, focused = true, showUnneeded = false, markAhead = true, aheadMinimapBadge = false,
        minimapAngle = 120, minimapHidden = true, settingsPoint = { "CENTER", "CENTER", 0, 0 },
        hidden = {}, pinned = {}, focusHidden = {}, keep = { [7] = true },
    } } }
    local AE = start({ RXPGuides = "v4.11.38", Questie = "12.12.0", Almanac = "1.0.1" })
    local char = AllExtensionsCharDB.modules.rxp
    eq(AE.modules.rxp.state, "active", "module runs")
    eq(char.features["step-quests"], true, "step quests mode kept")
    eq(char.features.panels, true, "the panels stay on")
    eq(char.features.unneeded, false, "a panel that was off stays off")
    eq(char.features.missing, true, "one that was never touched is on")
    eq(char.features.marks, true, "marks kept")
    eq(char.data.keep[7], true, "your own choices stay where they were")
    eq(char.data.minimapAngle, nil, "old button position dropped")
    eq(char.data.settingsPoint, nil, "old window position dropped")
    eq(char.data.focused, nil, "what became a feature is gone from the old place")
    local questie = char.integrations.questie.features
    eq(questie.filter, false, "the map filter choice went to the integration for Questie")
    eq(questie["minimap-marks"], false, "and the minimap marks")
    eq(questie["map-marks"], true, "the map marks stay on")
    eq(questie.tooltips, true, "the tooltip lines too")
    eq(char.integrations.almanac.features.marks, true, "and the marks in Almanac")
    eq(char.data.legacy, nil, "nothing is left waiting")
    AE:Open("rxp")
    local page = window().pages.rxp
    eq(rowByLabel(page, "Hide lower-level quest icons").spec.get(), false, "shown as off")
    eq(rowByLabel(page, "Track only step quests").spec.get(), true, "shown as on")
    S.Advance(30)
    noErrors("rxp upgrade")
end

-- The integration for Questie: icons, marks, the filter, Questie's tracker.
function Scenarios.rxp_questie()
    fakeRXP()
    RXP.currentGuide.steps = { { elements = {} }, { elements = { { tag = "accept", questId = 60 } } } }
    RXP.guides, RXP.FetchGuide, RXP.IsGuideActive = {}, function() end, function() return true end
    local tracked = { [1] = true }
    local modules = fakeQuestie({ [50] = { name = "Low quest", questLevel = 5 }, [60] = { name = "Needed quest", questLevel = 5 } })
    modules.QuestieTracker = { IsTrackedByQuestie = function(id) return tracked[id] or false end, UntrackQuestId = function() end }
    modules.QuestieFramePool = { GetFrame = function() end }
    modules.HBDPins = { AddWorldMapIconMap = function() end, AddMinimapIconMap = function() end, activeMinimapPins = {} }
    modules.MapIconTooltip = { ShowOnTooltip = function() end }
    Questie = {}
    S.level = 30
    local AE = start({ RXPGuides = "v4.11.40", Questie = "12.12.0" })
    local integration = AE.modules.rxp.integrationById.questie
    eq(integration.state, "active", "the integration runs with Questie")
    S.Advance(60) -- the guides ahead are read
    local shared = AE.modules.rxp.shared
    check(shared.Ahead.Ready(), "the module has read the guides ahead")
    eq(shared.Tracker.IsTracked(1), true, "the module's tracker asks Questie's")

    local function icon(n, id, minimap)
        local f = CreateFrame("Button", "QuestieFrame" .. n, UIParent)
        f.data = { Type = "available", Id = id }
        f.texture = f:CreateTexture(nil, "ARTWORK")
        f.miniMapIcon, f.hidden = minimap, false
        function f:ShouldBeHidden() return false end
        function f:FakeHide() self.hidden = true end
        function f:FakeShow() self.hidden = false end
        return f
    end
    local low, needed, onMinimap = icon(1, 50), icon(2, 60), icon(3, 60, true)
    modules.QuestieFramePool.GetFrame() -- Questie hands out an icon: ours are found
    check(low:ShouldBeHidden(), "a lower-level quest the guide does not need: its icon is hidden")
    check(not needed:ShouldBeHidden(), "one the guide needs later stays")
    modules.HBDPins.AddWorldMapIconMap(modules.HBDPins, Questie, needed)
    modules.HBDPins.AddWorldMapIconMap(modules.HBDPins, Questie, low)
    modules.HBDPins.AddMinimapIconMap(modules.HBDPins, Questie, onMinimap)
    check(needed.rxpAheadBadge and needed.rxpAheadBadge:IsShown(), "the needed quest's map icon gets the mark")
    check(low.rxpAheadBadge == nil, "the other one does not")
    check(onMinimap.rxpAheadBadge and onMinimap.rxpAheadBadge:IsShown(), "the minimap icon gets it too")

    -- each of these is a feature of its own, in the integration's section
    AE:Open("rxp")
    local page = window().pages.rxp
    rowByLabel(page, "Marks on minimap icons").switch:Click()
    check(not onMinimap.rxpAheadBadge:IsShown(), "minimap marks off: that mark goes")
    check(needed.rxpAheadBadge:IsShown(), "the map's stays")
    rowByLabel(page, "Hide lower-level quest icons").switch:Click()
    check(not low:ShouldBeHidden(), "filter off: Questie's own answer counts again")
    rowByLabel(page, "Hide lower-level quest icons").switch:Click()
    check(low:ShouldBeHidden(), "filter on: hidden again")
    check(low.hidden, "and Questie was told to hide it")

    -- the whole integration off
    page.sections.questie:Click()
    eq(integration.state, "off", "the integration's own switch")
    check(not needed.rxpAheadBadge:IsShown(), "its marks are gone")
    check(not low:ShouldBeHidden() and not low.hidden, "and its filter: the icon is back")
    eq(shared.Tracker.IsTracked, nil, "the module's tracker no longer asks Questie's")
    eq(AE.modules.rxp.state, "active", "the module runs on")
    S.Advance(10)
    noErrors("rxp for Questie")
end

-- The integration for Almanac: chains from the module's panels, marks in Almanac.
function Scenarios.rxp_almanac()
    fakeRXP()
    RXP.currentGuide.steps = { { elements = {} }, { elements = { { tag = "accept", questId = 60 } } } }
    RXP.guides, RXP.FetchGuide, RXP.IsGuideActive = {}, function() end, function() return true end
    local AE = start({ RXPGuides = "v4.11.40", Almanac = "1.0.1" })
    local integration = AE.modules.rxp.integrationById.almanac
    eq(integration.state, "active", "the integration runs with Almanac")
    S.Advance(60)
    local shared = AE.modules.rxp.shared
    check(shared.Chain ~= nil, "it offers the module a way to open chains")
    has(shared.Chain.hint, "Almanac", "and names itself in the hint")

    local asked, clicked = {}, nil
    SlashCmdList.ALMANAC = function(text) asked[#asked + 1] = text end
    AlmanacFrame = CreateFrame("Frame", "AlmanacFrame", UIParent)
    AlmanacFrame.mode = "quests"
    AlmanacFrame.quests = { kind = "zone", QuestClicked = function(self, id)
        clicked = id
        self.kind = "chain"
    end }
    shared.Chain.Open(60)
    eq(clicked, 60, "opening a chain asks Almanac's quest page")

    -- marks in Almanac's tooltips
    local row = CreateFrame("Button", nil, AlmanacFrame)
    row.questID = 60
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Needed quest")
    GameTooltip:Show()
    has(GameTooltip:Lines(), "20-22 Test Zone, step 2", "a quest the guide needs later says where")
    S.Advance(1)
    check(row.rxpAheadBadge and row.rxpAheadBadge:IsShown(), "and its row gets the mark")

    AE:Open("rxp")
    local page = window().pages.rxp
    rowByLabel(page, "Marks in Almanac").switch:Click()
    check(not row.rxpAheadBadge:IsShown(), "marks off: the mark goes")
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Needed quest")
    GameTooltip:Show()
    check(not GameTooltip:Lines():find("step 2", 1, true), "and the tooltip line")
    rowByLabel(page, "Quest chains in Almanac").switch:Click()
    eq(shared.Chain, nil, "chains off: the module has nobody to open them")
    noErrors("rxp for Almanac")
end

---------------------------------------------------------------------------------------------
-- The examples for authors (examples\): what the contract document points at has to work
---------------------------------------------------------------------------------------------

function Scenarios.example_module()
    S.Install("AllExtensions_Example")
    S.Install("AllExtensions_Example_RestedXP")
    fakeRXP()
    S.level = 31
    local AE = start({ RXPGuides = "v4.11.40" })
    local example = AE.modules.example
    eq(example.state, "active", "the example module runs")
    eq(example.integrationById.rxp.state, "active", "and its integration, with RestedXP Guides loaded")
    local messages = UIErrorsFrame.messages
    S.Fire("PLAYER_LEVEL_UP", 31)
    eq(messages[#messages], "Level 31. 29 to go. Guide: 20-22 Test Zone", "the note, with the integration's line")

    AE:Open("example")
    local page = window().pages.example
    exercise(page, "example")
    rowByLabel(page, "Wording").spec.set("short")
    rowByLabel(page, "Show the note now").button:Click()
    eq(messages[#messages], "Level 31. Guide: 20-22 Test Zone", "a setting changes the wording; the action shows it")
    rowByLabel(page, "Guide name in the level note").switch:Click()
    eq(AE:Command("example note"), true, "the module's command")
    eq(messages[#messages], "Level 31", "the integration's feature off: its line is gone")
    rowByLabel(page, "Note when you gain a level").switch:Click()
    local count = #messages
    S.Fire("PLAYER_LEVEL_UP", 32)
    eq(#messages, count, "the feature off: no note")
    eq(AE:Command("example note"), false, "and no command")
    noErrors("example module")
end

---------------------------------------------------------------------------------------------
-- Quality of Life for Shortest Path Forever: the turn-in route
---------------------------------------------------------------------------------------------

-- Questie as the questdata job reads it, and Shortest Path Forever as the turn-in route reads
-- it. npcs[id] = { name, spawns = { [areaID] = { { x, y } } } } (area ID = map ID here);
-- finishers[questID] = the NPC IDs that take it back. Travel time: 100 s per map width, 1000 s
-- more to change maps.
local function fakeTurnInAddons(npcs, finishers)
    local modules = {
        QuestieDB = {
            QueryQuestSingle = function(id, field)
                if field == "finishedBy" and finishers[id] then return { finishers[id] } end
            end,
            QueryNPCSingle = function(id, field)
                local npc = npcs[id]
                if not npc then return nil end
                if field == "friendlyToFaction" then return npc.side or "AH" end
                return npc[field]
            end,
            QueryObjectSingle = function() return nil end,
        },
        ZoneDB = {
            GetUiMapIdByAreaId = function(_, area) return area end,
            GetParentZoneId = function() return nil end,
        },
    }
    QuestieLoader = { ImportModule = function(_, name) return modules[name] end }
    local spf = { routes = {}, estimates = 0, loading = 0 }
    spf.API = {
        Estimate = function(fm, fx, fy, tm, tx, ty)
            if spf.loading > 0 then
                spf.loading = spf.loading - 1
                return nil, "loading"
            end
            spf.estimates = spf.estimates + 1
            if tm == 9999 or fm == 9999 then return nil, "unreachable" end -- an island no route reaches
            local d = math.sqrt((fx - tx) ^ 2 + (fy - ty) ^ 2) * 100
            return d + (fm ~= tm and 1000 or 0)
        end,
        NavigateRoute = function(owner, stops)
            spf.routes[#spf.routes + 1] = { owner = owner, stops = stops }
            return true
        end,
    }
    ShortestPathForever = { API = spf.API }
    return spf
end

local function frames(n)
    for _ = 1, n or 5 do S.Update(0.016) end
end

local function lastMessage() return UIErrorsFrame.messages[#UIErrorsFrame.messages] end

function Scenarios.turn_in_route()
    local spf = fakeTurnInAddons({
        [1] = { name = "Gryan Stoutmantle", spawns = { [1436] = { { 10, 10 } } } },
        [2] = { name = "Far Away", spawns = { [1436] = { { 90, 90 } } } },
        [3] = { name = "Halfway", spawns = { [1436] = { { 50, 50 } } } },
        -- two spawns: the near one is the stop
        [4] = { name = "Wanderer", spawns = { [1436] = { { 95, 5 } }, [1437] = { { 20, 20 } } } },
        [5] = { name = "Castaway", spawns = { [9999] = { { 50, 50 } } } },
    }, { [101] = { 1 }, [102] = { 2 }, [103] = { 1, 3 }, [104] = { 3 }, [105] = { 2 }, [107] = { 4 }, [108] = { 3 }, [109] = { 5 } })
    S.pos = { 0.01, 0.01 }
    S.quests = {
        { questID = 101, title = "Quest A", isComplete = true },
        { questID = 102, title = "Quest B", isComplete = true },
        { questID = 103, title = "Quest C", isComplete = true }, -- NPC 1 or 3: 3 takes more of them
        { questID = 104, title = "Quest D", isComplete = true },
        { questID = 105, title = "Quest E" },                    -- not finished
        { questID = 106, title = "Quest F", isComplete = true }, -- no known turn-in
        { questID = 107, title = "Quest G", isComplete = true },
        { questID = 108, title = "Quest H", isComplete = true },
        { questID = 109, title = "Quest I", isComplete = true }, -- no way to its NPC
    }
    local AE = start({ Questie = "10.0", ShortestPathForever = "1.43.14" })
    eq(AE.modules.qol.state, "active", "Quality of Life runs")
    local integration = AE.modules.qol.integrationById["shortest-path"]
    eq(integration and integration.state, "active", "the integration runs with Shortest Path Forever")

    AE:Open("qol")
    local page = window().pages.qol
    check(page.sections["shortest-path"] ~= nil, "it has its own section")
    rowByLabel(page, "Quests ready to turn in").button:Click()
    eq(#spf.routes, 0, "no route before the estimates are in")
    frames()
    eq(#spf.routes, 1, "one route handed to Shortest Path")
    local route = spf.routes[1]
    eq(route.owner, "AllExtensions turn-ins", "under its own owner")
    eq(#route.stops, 4, "four stops: NPC 1, 3, the wanderer and 2")
    local names = {}
    for i, stop in ipairs(route.stops) do names[i] = stop.title end
    -- Far Away before the Wanderer: 212 s against 219 s the other way round
    eq(table.concat(names, ", "), "Gryan Stoutmantle, Halfway, Far Away, Wanderer", "the quickest order")
    eq(table.concat(route.stops[2].handins, ","), "103,104,108", "Quest C goes to the NPC that takes the most")
    eq(route.stops[2].tooltip, "Quest C\nQuest D\nQuest H", "the stop's tooltip lists its quests")
    eq(route.stops[4].map, 1436, "the wanderer's spawn on your map, not the far one")
    eq(route.stops[1].kind, "turnin", "turn-in stops")
    eq(route.stops[1].npc, 1, "the NPC is named")
    local messages = UIErrorsFrame.messages
    has(messages[#messages - 1], "Turn-in route: 4 stops, ", "the route's size and time")
    eq(lastMessage(), "The route leaves out 2 quests.", "the quests with no known turn-in or no way there are reported")

    -- Shortest Path still loading: the planning waits and carries on
    spf.loading = 2
    eq(AE:Command("qol turnins"), true, "the module's command")
    frames()
    eq(lastMessage(), "Waiting for Shortest Path Forever's route data", "says what it waits for")
    local count = #messages
    S.Advance(1) frames()
    eq(#spf.routes, 1, "still waiting")
    S.Advance(1) frames()
    eq(#spf.routes, 2, "planned once Shortest Path answers")
    eq(messages[count + 1] and messages[count + 1]:sub(1, 13), "Turn-in route", "the wait is said only once")

    -- nothing finished
    S.quests = { { questID = 105, title = "Quest E" } }
    AE:Command("qol turnins")
    eq(lastMessage(), "No quests ready to turn in.", "says there is nothing to turn in")
    exercise(page, "qol")

    -- the integration off: the command says so, a planning under way stops
    S.quests = { { questID = 101, title = "Quest A", isComplete = true } }
    AE:Command("qol turnins")
    page.sections["shortest-path"]:Click()
    eq(integration.state, "off", "turned off with the switch on its heading")
    frames()
    eq(#spf.routes, 2, "the planning stopped with it")
    AE:Command("qol turnins")
    eq(lastMessage(), "Needs the Shortest Path Forever integration.", "the command says what is missing")
    noErrors("turn-in route")
end

-- Two stops you can reach, but not from each other: the route ends before the leg with no
-- way, and the quest after it is left out.
function Scenarios.turn_in_route_cut()
    local spf = fakeTurnInAddons({
        [1] = { name = "Near", spawns = { [8001] = { { 10, 10 } } } },
        [2] = { name = "Far", spawns = { [8002] = { { 10, 10 } } } },
    }, { [101] = { 1 }, [102] = { 2 } })
    local estimate = spf.API.Estimate
    spf.API.Estimate = function(fm, fx, fy, tm, tx, ty)
        if fm ~= 1436 and tm ~= 1436 and fm ~= tm then return nil, "unreachable" end
        return estimate(fm, fx, fy, tm, tx, ty)
    end
    S.pos = { 0.5, 0.5 }
    S.quests = {
        { questID = 101, title = "Quest A", isComplete = true },
        { questID = 102, title = "Quest B", isComplete = true },
    }
    start({ Questie = "10.0", ShortestPathForever = "1.43.14" })
    core():Command("qol turnins")
    frames()
    local route = spf.routes[1]
    eq(route and #route.stops, 1, "only the first stop is routed")
    eq(lastMessage(), "The route leaves out 1 quest.", "the other is reported")
    has(UIErrorsFrame.messages[#UIErrorsFrame.messages - 1], "Turn-in route: 1 stop, ", "the summary has a time")
    noErrors("turn-in route cut")
end

-- Without Shortest Path Forever there is no integration, and the command says what is missing.
function Scenarios.turn_in_route_needs_shortest_path()
    S.quests = { { questID = 101, title = "Quest A", isComplete = true } }
    S.pos = { 0.5, 0.5 }
    local AE = start({ Questie = "10.0" })
    local integration = AE.modules.qol.integrationById["shortest-path"]
    check(integration and integration.state ~= "active", "the integration waits")
    AE:Open("qol")
    check(not hasRow(window().pages.qol, "Quests ready to turn in"), "no button without it")
    AE:Command("qol turnins")
    eq(lastMessage(), "Needs Shortest Path Forever.", "the command says what is missing")
    noErrors("turn-in route without Shortest Path")
end

function Scenarios.turn_in_route_needs_questie()
    S.quests = { { questID = 101, title = "Quest A", isComplete = true } }
    S.pos = { 0.5, 0.5 }
    ShortestPathForever = { API = { Estimate = function() return 1 end, NavigateRoute = function() return true end } }
    local AE = start({ ShortestPathForever = "1.43.14" })
    AE:Open("qol")
    rowByLabel(window().pages.qol, "Quests ready to turn in").button:Click()
    eq(lastMessage(), "Needs Questie.", "without quest data it says what is missing")
    noErrors("turn-in route without Questie")
end

-- The ordering on its own: the exact search finds the true best order, the one for long
-- routes returns every stop once and beats nearest-stop-first or ties it.
function Scenarios.turn_in_order()
    ShortestPathForever = { API = { Estimate = function() return 1 end, NavigateRoute = function() return true end } }
    start({ ShortestPathForever = "1.43.14" })
    local Order = S.private.AllExtensions_QoL_ShortestPath.TurnInOrder
    local seed = 7
    local function rand() seed = (seed * 1103515245 + 12345) % 2147483648 return seed % 1000 end
    local function matrix(n)
        local c = {}
        for i = 0, n do
            c[i] = {}
            for j = 1, n do c[i][j] = i == j and 0 or rand() end
        end
        return c
    end
    local function cost(c, order)
        local t, at = 0, 0
        for _, k in ipairs(order) do t, at = t + c[at][k], k end
        return t
    end
    local function brute(c, n)
        local best, used = math.huge, {}
        local function go(depth, at, sum)
            if sum >= best then return end
            if depth > n then best = sum return end
            for k = 1, n do
                if not used[k] then
                    used[k] = true
                    go(depth + 1, k, sum + c[at][k])
                    used[k] = false
                end
            end
        end
        go(1, 0, 0)
        return best
    end
    for n = 2, 7 do
        local c = matrix(n)
        eq(cost(c, Order(c, n)), brute(c, n), n .. " stops: the best order")
    end
    for _, n in ipairs({ 14, 20 }) do
        local c = matrix(n)
        local order, seen = Order(c, n), {}
        for _, k in ipairs(order) do seen[k] = (seen[k] or 0) + 1 end
        local each = #order == n
        for k = 1, n do each = each and seen[k] == 1 end
        check(each, n .. " stops: every stop once")
        local near, used, at = {}, {}, 0
        for _ = 1, n do
            local pick
            for k = 1, n do if not used[k] and (not pick or c[at][k] < c[at][pick]) then pick = k end end
            used[pick], near[#near + 1], at = true, pick, pick
        end
        check(cost(c, order) <= cost(c, near), n .. " stops: no worse than nearest stop first")
    end
    noErrors("turn-in order")
end
