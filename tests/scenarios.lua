-- What the offline tests do. Each function runs in a fresh Lua with tests\wowstub.lua loaded;
-- LoadAddon() loads the addon's files in TOC order (see run_tests.py).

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

-- Loads the addon and logs in. addons: other addons that are loaded, name -> version.
local function start(addons)
    for name, version in pairs(addons or {}) do
        S.loaded[name] = true
        S.meta[name] = { Version = version }
    end
    S.meta.AllExtensions = { Version = "1.0.0", Author = "Oldkisik" }
    LoadAddon()
    S.Fire("ADDON_LOADED", "AllExtensions")
    S.Fire("VARIABLES_LOADED")
    S.Fire("PLAYER_LOGIN")
    S.Fire("PLAYER_ENTERING_WORLD", true, false)
    return AllExtensions
end

local function noErrors(what)
    eq(#S.errors, 0, what .. ": errors sent to the error handler" .. (S.errors[1] and (" (" .. S.errors[1] .. ")") or ""))
    eq(#AllExtensions.errors, 0, what .. ": errors noted" .. (AllExtensions.errors[1] and (" (" .. AllExtensions.errors[1] .. ")") or ""))
end

local function window() return AllExtensions.UI.Peek() end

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
    error("no row labeled " .. label)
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

-- Nothing else installed: the addon-specific tabs wait, the rest runs, the window works.
function Scenarios.fresh_install()
    local AE = start()
    eq(AE.modules.rxp.state, "missing", "RestedXP module without RestedXP")
    eq(AE.modules.almanac.state, "missing", "Almanac module without Almanac")
    eq(AE.modules.qol.state, "active", "Quality of Life module")
    eq(#AE.order, 3, "three modules, no leftovers")
    eq(#AE.modules.rxp.groups, 0, "a waiting module ran none of its code")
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

    -- switching a module off asks for a reload
    page = openTab("qol")
    check(not window().reloadBar:IsShown(), "no reload bar before a change")
    page.enable:Click()
    eq(AE.modules.qol:IsEnabled(), false, "module switched off")
    check(window().reloadBar:IsShown(), "reload bar appears")
    for _, child in ipairs({ window().reloadBar:GetChildren() }) do child:Click() end
    eq(S.reloads, 1, "the reload button reloads")
    page.enable:Click()
    check(not window().reloadBar:IsShown(), "switched back on: no reload needed")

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

-- Saved settings from an earlier session are used; a module that is off runs nothing.
function Scenarios.saved_settings()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = {
        window = { scale = 1.2, left = 300, top = 700 },
        ui = { lastTab = "qol" },
        modules = { qol = { enabled = false, noGamePad = true } },
    }
    local AE = start()
    eq(AE.modules.qol.state, "off", "module saved as off")
    eq(#AE.modules.qol.groups, 0, "an off module ran none of its code")
    eq(S.cvars.GamePadEnable, "1", "so the gamepad setting is untouched")
    AE:Open()
    local w = window()
    eq(w.frame:GetScale(), 1.2, "saved size")
    eq(w.active, "qol", "opens on the tab used last")
    eq(#w.pages.qol.rows, 0, "off: notice instead of options")
    w.pages.qol.enable:Click()
    check(w.reloadBar:IsShown(), "switching it on asks for a reload")
    noErrors("saved settings")
end

function Scenarios.no_gamepad()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = { modules = { qol = { noGamePad = true } } }
    S.loaded.AllExtensions = true
    LoadAddon()
    S.Fire("ADDON_LOADED", "AllExtensions")
    eq(S.cvars.GamePadEnable, "0", "switched off when the settings load, before PLAYER_LOGIN")
    S.cvars.GamePadEnable = "1" -- the client sets it again
    S.Fire("PLAYER_LOGIN")
    eq(S.cvars.GamePadEnable, "0", "and again at login")
    S.cvars.GamePadEnable = "1"
    S.Fire("PLAYER_ENTERING_WORLD", true, false)
    eq(S.cvars.GamePadEnable, "0", "and when entering the world")
    AllExtensions:Open("qol")
    local row = rowByLabel(window().pages.qol, "Keep gamepad input off")
    row.switch:Click()
    S.cvars.GamePadEnable = "1"
    S.Fire("PLAYER_ENTERING_WORLD", false, false)
    eq(S.cvars.GamePadEnable, "1", "option off: left alone")
    noErrors("no gamepad")
end

function Scenarios.no_gamepad_default_off()
    S.cvars.GamePadEnable = "1"
    start()
    eq(S.cvars.GamePadEnable, "1", "a new install does not touch the gamepad setting")
    eq(AllExtensionsDB.modules.qol.noGamePad, false, "default is off")
end

-- The row kinds no module uses right now still have to work: a value that is redrawn while
-- the tab is open, a choice and a button. A part added here stands in for a module file.
function Scenarios.row_kinds()
    S.meta.AllExtensions = { Version = "1.0.0" }
    LoadAddon()
    local ticks, picked, pressed = 0, "a", 0
    AllExtensions:ModulePart("qol", function(_, mod)
        mod:AddGroup("Test rows", {
            { kind = "info", label = "Counter", desc = "Counts redraws.", value = function()
                ticks = ticks + 1
                return tostring(ticks)
            end },
            { kind = "choice", label = "Pick one", options = { { key = "a", label = "First" }, { key = "b", label = "Second" } },
                get = function() return picked end, set = function(key) picked = key end },
            { kind = "action", label = "Press me", button = "Go", run = function() pressed = pressed + 1 end },
            { kind = "note", text = "A paragraph without a control." },
        })
    end)
    S.Fire("ADDON_LOADED", "AllExtensions")
    S.Fire("PLAYER_LOGIN")
    local AE = AllExtensions
    eq(AE.modules.qol.state, "active", "module runs with the extra part" .. (AE.modules.qol.error and (": " .. AE.modules.qol.error) or ""))
    AE:Open("qol")
    local page = window().pages.qol
    exercise(page, "row kinds")
    local before = ticks
    S.Update(1.1) -- the page's once-a-second redraw of running values
    check(ticks > before, "an info row is redrawn while its tab is open")
    local choice = rowByLabel(page, "Pick one")
    choice.drop:Click()
    choice.spec.set("b")
    AE:RefreshUI()
    eq(picked, "b", "a choice row sets its value")
    rowByLabel(page, "Press me").button:Click()
    eq(pressed, 1, "an action row runs its function")
    noErrors("row kinds")
end

function Scenarios.group_finder_loot()
    S.class, S.level = "MAGE", 30
    local AE = start()
    local G = AE.modules.qol.ns.GroupLoot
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

    AE:Open("qol")
    local page = window().pages.qol
    rowByLabel(page, "Armor icon next to the leader").switch:Click()
    S.Update(0.3)
    check(not badge(rows[1]):IsShown(), "icons off: hidden")
    rowByLabel(page, "Armor icon next to the leader").switch:Click()
    S.Update(0.3)
    check(badge(rows[1]):IsShown(), "icons on again")
    rowByLabel(page, "Loot competition in the Group Finder").switch:Click()
    S.Update(0.3)
    check(not badge(rows[1]):IsShown(), "everything off: hidden")
    check(not rowByLabel(page, "Armor icon next to the leader").switch:IsEnabled(), "sub-options greyed out")
    LFGBrowseSearchEntryTooltip:Show()
    S.Update(0.3)
    check(not AllExtensionsGroupLootBox:IsShown(), "everything off: no box")
    noErrors("group finder loot")
end

function Scenarios.almanac_route()
    local sent = {}
    SlashCmdList.SHORTESTPATHFOREVER = function(msg) sent[#sent + 1] = msg end
    local AE = start({ Almanac = "1.0.1", ShortestPathForever = "1.43.14" })
    eq(AE.modules.almanac.state, "active", "module runs with Almanac")

    AlmanacFrame = CreateFrame("Frame", "AlmanacFrame", UIParent)
    local row = CreateFrame("Button", nil, AlmanacFrame)
    row.questID = 123
    local plain = 0
    row:SetScript("OnClick", function() plain = plain + 1 end)
    local function hover()
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine("The People's Militia")
        GameTooltip:AddDoubleLine("Starts", "Gryan Stoutmantle, Westfall (56.3, 47.5)")
        GameTooltip:AddDoubleLine("Ends", "Gryan Stoutmantle, Westfall (56.3, 47.5)")
        GameTooltip:Show()
    end
    hover()
    has(GameTooltip:Lines(), "Alt-click: route to Gryan Stoutmantle (Westfall)", "tooltip says where the click goes")
    local lines = GameTooltip:NumLines()
    GameTooltip:Show()
    eq(GameTooltip:NumLines(), lines, "the line is added once")

    row:Click()
    eq(plain, 1, "a plain click stays Almanac's")
    eq(#sent, 0, "and routes nowhere")
    S.keys.ALT = true
    row:Click()
    eq(plain, 1, "Alt-click is not passed on")
    eq(sent[1], "way Westfall 56.30 47.50 Gryan Stoutmantle", "Alt-click sends the /path way line")

    -- a quest in the log, not finished: its objective from the game's map data
    S.quests = { { questID = 123, title = "The People's Militia" } }
    S.questsOnMap = { [1436] = { { questID = 123, x = 0.412, y = 0.665 } } }
    hover()
    has(GameTooltip:Lines(), "Alt-click: route to the quest objective", "in the log: objective")
    row:Click()
    eq(sent[2], "way #1436 41.20 66.50 The People's Militia", "objective by map id")
    S.quests[1].isComplete = true
    hover()
    has(GameTooltip:Lines(), "for turn-in", "finished: hand it in")
    S.keys.ALT = false

    -- options
    AE:Open("almanac")
    local page = window().pages.almanac
    exercise(page, "almanac")
    rowByLabel(page, "Key to hold").spec.set("CTRL")
    S.quests = {}
    hover()
    has(GameTooltip:Lines(), "Ctrl-click: route to", "the other key is named in the tooltip")
    S.keys.ALT = true
    row:Click()
    eq(plain, 2, "Alt-click is a plain click now")
    S.keys.ALT, S.keys.CTRL = false, true
    row:Click()
    eq(#sent, 3, "Ctrl-click routes")
    for _, option in ipairs(page.rows) do
        check(option.spec.kind ~= "toggle", "no switch beside Enable module: " .. tostring(option.spec.label))
    end
    S.keys.CTRL = false
    noErrors("almanac route")
end

function Scenarios.almanac_without_shortest_path()
    start({ Almanac = "1.0.1" })
    AlmanacFrame = CreateFrame("Frame", "AlmanacFrame", UIParent)
    local row = CreateFrame("Button", nil, AlmanacFrame)
    row.questID = 5
    row:SetScript("OnClick", function() end)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Quest")
    GameTooltip:Show()
    has(GameTooltip:Lines(), "Alt-click: needs Shortest Path Forever", "says what is missing")
    S.keys.ALT = true
    row:Click()
    noErrors("almanac without shortest path")
end

-- The command format. Commands added here stand in for a module's own.
function Scenarios.commands()
    S.meta.AllExtensions = { Version = "1.0.0" }
    S.loaded.Almanac = true
    S.meta.Almanac = { Version = "1.0.1" }
    LoadAddon()
    local ran, light = {}, false
    local function note(what) return function() ran[#ran + 1] = what end end
    AllExtensions:ModulePart("qol", function(_, mod)
        mod:AddCommand({ name = "ping", alias = { "say hello" }, run = note("ping") })
        mod:AddCommand({
            name = "light", on = { "bright" }, off = { "dark" },
            get = function() return light end, set = function(on) light = on end,
        })
        mod:AddCommand({ name = "both", run = note("qol both") })
        mod:AddCommand({ name = "reset", run = note("qol reset") })
        mod:AddCommand({ name = "boom", run = function() error("boom") end })
    end)
    AllExtensions:ModulePart("almanac", function(_, mod)
        mod:AddCommand({ name = "both", run = note("almanac both") })
    end)
    S.Fire("ADDON_LOADED", "AllExtensions")
    S.Fire("PLAYER_LOGIN")
    local AE = AllExtensions
    eq(AE.modules.qol.state, "active", "module runs with the extra commands" .. (AE.modules.qol.error and (": " .. AE.modules.qol.error) or ""))

    -- one command, typed many ways
    local ways = {
        "qol ping", "qolping", "  QoL   Ping  ", "qol-ping", "quality of life ping", "QualityOfLife: ping",
        "qualityoflifeping", "ping", "qol say hello", "qol sayhello", "qol say_hello", "sayhello",
    }
    for _, typed in ipairs(ways) do
        eq(AE:Command(typed), true, "/ae " .. typed .. " is understood")
    end
    eq(#ran, #ways, "and each of them ran the command once")
    check(not AE.UI.IsShown(), "a command does not open the window")
    eq(AE:Command("qol ping twice"), false, "a word after a command that takes none")
    eq(#ran, #ways, "runs nothing")
    eq(window().active, "qol", "and opens the tab named")

    -- a switch
    eq(AE:Command("qol light"), true, "a switch alone")
    eq(light, true, "flips")
    AE:Command("qol light toggle")
    eq(light, false, "toggle flips it back")
    for typed, wanted in pairs({
        ["qol light on"] = true, ["light off"] = false, ["qol light bright"] = true, ["qollightdark"] = false,
        ["QOL Light SHOW"] = true, ["qol light hide"] = false, ["qol light enable"] = true, ["light disable"] = false,
    }) do
        light = not wanted
        AE:Command(typed)
        eq(light, wanted, "/ae " .. typed)
        AE:Command(typed)
        eq(light, wanted, "/ae " .. typed .. " again changes nothing")
    end
    light = false
    eq(AE:Command("qol light dim"), false, "a switch with a word it does not know")
    eq(light, false, "stays as it was")

    -- the same name in two tabs, and in a tab and the window
    ran = {}
    eq(AE:Command("both"), false, "a command two tabs have needs its tab")
    eq(#ran, 0, "and runs neither without")
    AE:Command("qol both")
    AE:Command("almanac both")
    eq(table.concat(ran, ", "), "qol both, almanac both", "with the tab, each runs its own")
    ran = {}
    AllExtensionsDB.window.scale = 1.2
    AE:Command("reset")
    eq(AllExtensionsDB.window.scale, nil, "/ae reset is the window's command")
    eq(#ran, 0, "not the tab's")
    AE:Command("qol reset")
    eq(ran[1], "qol reset", "/ae qol reset is the tab's")

    -- tabs, and what is not understood
    AE:Command("almanac")
    eq(window().active, "almanac", "/ae almanac opens the tab")
    eq(AE:Command("qol settings"), true, "/ae qol settings")
    eq(window().active, "qol", "opens the tab")
    eq(AE:Command("almanac nonsense"), false, "a tab with a word that is no command of it")
    eq(window().active, "almanac", "opens the tab")
    eq(AE:Command("nonsense"), false, "a word that is nothing")
    eq(window().active, "almanac", "leaves the window as it is")
    eq(AE:Command(""), true, "/ae alone")
    check(not AE.UI.IsShown(), "closes the open window")
    eq(AE:Command(nil), true, "/ae with no text at all")
    check(AE.UI.IsShown(), "opens it")

    -- a command that fails
    eq(#S.errors, 0, "no errors so far" .. (S.errors[1] and (" (" .. S.errors[1] .. ")") or ""))
    eq(AE:Command("qol boom"), true, "a failing command was still the one meant")
    eq(#S.errors, 1, "its error goes to the error handler")
    has(S.errors[1], "/ae boom", "named after the command")
end

-- The old standalone addon is still enabled: the module stays off and says why.
function Scenarios.conflict()
    local AE = start({ RXPGuides = "v4.11.38", RXPQuestFocus = "1.9" })
    eq(AE.modules.rxp.state, "conflict", "module waits")
    eq(#AE.modules.rxp.groups, 0, "and ran none of its code")
    AE:Open("rxp")
    eq(#window().pages.rxp.rows, 0, "notice instead of options")
    noErrors("conflict")
end

-- A module that fails while starting is marked; the others carry on.
function Scenarios.module_error()
    S.meta.AllExtensions = { Version = "1.0.0" }
    S.loaded.Almanac = true
    S.meta.Almanac = { Version = "1.0.1" }
    LoadAddon()
    AllExtensions:ModulePart("almanac", function() error("boom") end)
    S.Fire("ADDON_LOADED", "AllExtensions")
    S.Fire("PLAYER_LOGIN")
    local AE = AllExtensions
    eq(AE.modules.almanac.state, "error", "failed module is marked")
    has(AE.modules.almanac.error, "boom", "with the error")
    eq(AE.modules.qol.state, "active", "the next module still runs")
    eq(#S.errors, 1, "the error went to the error handler once")
    AE:Open("almanac")
    check(window().pages.almanac:IsShown(), "its tab still opens")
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

function Scenarios.rxp_module()
    fakeRXP()
    local AE = start({ RXPGuides = "v4.11.38" })
    local mod = AE.modules.rxp
    eq(mod.state, "active", "module runs with RestedXP" .. (mod.error and (": " .. mod.error) or ""))
    eq(#mod.groups, 4, "its option groups are there")
    check(type(SlashCmdList.ALLEXTENSIONS_RXPFOCUS) == "function", "/rxpfocus is registered")

    eq(RXP.GetNpcName(42), "from RXP 42", "RestedXP's own functions are left as they are")

    S.Advance(30) -- the checks scheduled at login
    AE:Open("rxp")
    local page = window().pages.rxp
    exercise(page, "rxp")

    local focus = rowByLabel(page, "Track only step quests")
    local cdb = AllExtensionsCharDB.modules.rxp
    local before = cdb.focused and true or false
    SlashCmdList.ALLEXTENSIONS("rxp focus")
    eq(cdb.focused, not before, "/ae rxp focus switches focus mode")
    eq(focus.switch:GetChecked(), not before, "and the tab's switch follows")
    SlashCmdList.ALLEXTENSIONS("rxpfocus")
    eq(cdb.focused, before, "/ae rxpfocus switches it back")
    for typed, wanted in pairs({
        ["rxp focus all"] = false, ["rxp focus only"] = true, ["RXP-Focus off"] = false, ["rxp focus on"] = true,
        ["focus all"] = false, ["focus steps"] = true, ["restedxp tracker all"] = false, ["rested xp track only"] = true,
    }) do
        cdb.focused = not wanted
        SlashCmdList.ALLEXTENSIONS(typed)
        eq(cdb.focused, wanted, "/ae " .. typed)
    end
    cdb.focused = true
    eq(AE:Command("rxp focus sometimes"), false, "/ae rxp focus with a word it does not know")
    eq(cdb.focused, true, "changes nothing")

    -- the standalone addon's command
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("")
    eq(cdb.focused, false, "/rxpfocus switches focus mode")
    eq(focus.switch:GetChecked(), false, "and the tab's switch follows")
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("only")
    eq(cdb.focused, true, "/rxpfocus only")
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("all")
    eq(cdb.focused, false, "/rxpfocus all")

    rowByLabel(page, "Reset quest choices").button:Click()
    cdb.keep[5] = true
    SlashCmdList.ALLEXTENSIONS("rxp reset")
    eq(cdb.keep[5], nil, "/ae rxp reset forgets your own choices")
    cdb.keep[5] = true
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("reset")
    eq(cdb.keep[5], nil, "/rxpfocus reset too")
    cdb.keep[5] = true
    SlashCmdList.ALLEXTENSIONS("reset")
    eq(cdb.keep[5], true, "/ae reset is the window's and leaves them")
    cdb.keep[5] = nil

    -- Skip ahead (Resync.lua) is in `git stash` ("RestedXP skip ahead"), with its checks.
    check(mod.ns.Resync == nil, "skip ahead is not loaded")
    eq(AE:Command("rxp resync"), false, "/ae rxp resync is no command now")

    SlashCmdList.ALLEXTENSIONS("settings")
    SlashCmdList.ALLEXTENSIONS_RXPFOCUS("settings")
    eq(window().active, "rxp", "/rxpfocus settings opens the tab")
    SlashCmdList.ALLEXTENSIONS("settings")
    SlashCmdList.ALLEXTENSIONS("rxp options")
    eq(window().active, "rxp", "/ae rxp options too")
    S.Advance(10)
    noErrors("rxp module")
end

-- Missing quests: a chain quest the current steps pick up and turn in is not "behind".
-- 35-37 Northern Stranglethorn, step 17: accept and turn in Welcome to the Jungle (583), then
-- accept Raptor Mastery (194) and Tiger Mastery (185), which need 583 first.
function Scenarios.rxp_missing_same_step()
    fakeRXP()
    RXP.questieDB = {
        QueryQuestSingle = function(id, field)
            if field == "preQuestSingle" and (id == 194 or id == 185) then return { 583 } end
        end,
    }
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
    RXP.questieDB = {
        QueryQuestSingle = function(id, field)
            if id ~= 9100 then return nil end
            if field == "requiredLevel" then return 37 end
            if field == "name" then return "Nothing But the Truth" end
        end,
    }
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

    -- The demo shows the same row (the guide has no 3-quest chain for its other row).
    SlashCmdList.ALLEXTENSIONS("rxp demo on")
    eq(panel.tab.text:GetText(), "Unavailable quest - demo", "/ae rxp demo shows the level row")
    has(panel.rows[1].text:GetText() or "", "needs level 37", "with the level it needs")
    check(not missing:IsShown(), "and nothing in Missing quests")
    SlashCmdList.ALLEXTENSIONS("rxp demo off")
    eq(panel.tab.text:GetText(), "Unavailable quest", "demo off: the real row again")

    -- Its own switch: off hides the panel and doesn't move the row to Missing quests.
    AE:Open("rxp")
    local row = rowByLabel(window().pages.rxp, "Unavailable quests")
    check(row ~= nil, "the option row is there")
    if row then
        row.spec.set(false)
        check(not panel:IsShown(), "switch off: panel hidden")
        check(not missing:IsShown(), "and the quest is not in Missing quests")
        row.spec.set(true)
        check(panel:IsShown(), "switch on: panel back")
    end

    S.level = 37
    S.Fire("PLAYER_LEVEL_UP", 37)
    S.Advance(5)
    check(not panel:IsShown(), "the row goes away once you reach the level")
    noErrors("unavailable quests, level")
end

-- The demo's level row in a guide at your level: it comes from the next guide (RXP's #next).
function Scenarios.rxp_demo_level_next_guide()
    fakeRXP()
    local need = { [9100] = 30, [9200] = 38 }
    RXP.questieDB = {
        QueryQuestSingle = function(id, field)
            if field == "requiredLevel" then return need[id] end
            if field == "name" and id == 9200 then return "Quest of the Next Guide" end
        end,
    }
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

-- Settings carried over from the standalone addon keep working; its leftovers are dropped.
function Scenarios.rxp_migrated_settings()
    fakeRXP()
    AllExtensionsCharDB = { modules = { rxp = {
        hideLowMap = false, focused = true, showUnneeded = true, minimapAngle = 120, minimapHidden = true,
        settingsPoint = { "CENTER", "CENTER", 0, 0 }, hidden = {}, pinned = {}, focusHidden = {}, keep = {},
    } } }
    local AE = start({ RXPGuides = "v4.11.38" })
    local db = AllExtensionsCharDB.modules.rxp
    eq(AE.modules.rxp.state, "active", "module runs")
    eq(db.focused, true, "focus mode kept")
    eq(db.hideLowMap, false, "map filter choice kept")
    eq(db.minimapAngle, nil, "old button position dropped")
    eq(db.settingsPoint, nil, "old window position dropped")
    AE:Open("rxp")
    local page = window().pages.rxp
    eq(rowByLabel(page, "Hide lower-level quest icons").spec.get(), false, "shown as off")
    eq(rowByLabel(page, "Track only step quests").spec.get(), true, "shown as on")
    noErrors("rxp migrated settings")
end
