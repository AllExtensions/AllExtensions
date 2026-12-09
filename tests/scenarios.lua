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

-- The status of an installed module or integration whose addon is not installed.
local ADDON_MISSING = "Addon missing"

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

-- The tooltip's lines and whether the hover took the tooltip from its stand-in owner (a row's
-- switch anchors it at the row).
local function hover(widget)
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    widget:GetScript("OnEnter")(widget)
    local shown, text = GameTooltip:GetOwner() ~= UIParent, GameTooltip:Lines()
    widget:GetScript("OnLeave")(widget)
    return text, shown
end

local function openPage(key)
    window().entries[key]:Click()
    local w = window()
    eq(w.active, key, "page " .. key .. " is the open one")
    return w.pages[key]
end

-- unit: the id of the module or integration the row's feature belongs to, for a label that
-- stands in two sections of one page.
local function rowByLabel(page, label, unit)
    for _, row in ipairs(page.rows) do
        if row.spec.label == label and (not unit or (row.spec.feature and row.spec.feature.unit.id == unit)) then
            return row
        end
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
        "rxp almanac qol itemtree", "modules in the order players know, then the others by name")
    eq(#AE.modules.rxp.features, 0, "a waiting module ran none of its code")
    check(not S.loaded.AllExtensions_RestedXP, "its folder is not even loaded")
    check(S.loaded.AllExtensions_QoL, "Quality of Life was loaded on demand")
    check(type(AllExtensions.Module) == "function" and AllExtensions.modules == nil,
        "the global is the public side, not the core's own table")
    eq(AllExtensions.api, 3, "it names its API version")
    eq(AllExtensionsDB.modules.qol.source, "AllExtensions_QoL", "the folder a module runs from is remembered")
    check(AllExtensionsMinimapButton ~= nil and AllExtensionsMinimapButton:IsShown(), "minimap button is there")
    check(LibStub("LibDataBroker-1.1"):GetDataObjectByName("AllExtensions") ~= nil, "broker launcher is registered")

    SlashCmdList.ALLEXTENSIONS("")
    local w = window()
    check(w.frame and w.frame:IsShown(), "/ae opens the window")
    eq(w.active, "qol", "first open: the first running module")
    eq(UISpecialFrames[1], "AllExtensionsFrame", "Escape closes the window")
    for _, key in ipairs({ "rxp", "almanac", "qol", "settings" }) do
        local page = openPage(key)
        check(page and page:IsShown(), "page " .. key .. " is shown")
        exercise(page, key)
    end
    eq(#openPage("rxp").rows, 0, "RestedXP page shows a notice instead of options")

    -- settings
    local page = openPage("settings")
    has(hover(rowByLabel(page, "Show minimap button")), "\nCommand | /ae minimap", "the minimap row shows its command")
    local reset = rowByLabel(page, "Position and size")
    has(hover(reset), "Command | /ae reset", "the window row shows its command")
    has(hover(reset.button), "Command | /ae reset", "and so does its button")
    local size = rowByLabel(page, "Size")
    size.drop:Click()
    size.spec.set(110)
    AE:RefreshUI()
    eq(w.frame:GetScale(), 1.1, "size 110 % scales the window")
    eq(AllExtensionsDB.window.scale, 1.1, "size is saved")
    rowByLabel(page, "Position and size").button:Click()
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
    check(not w.entries.rxp:IsShown() and not w.entries.almanac:IsShown(), "sidebar entries of missing addons hidden")
    check(w.entries.qol:IsShown() and w.entries.settings:IsShown(), "the other entries stay")
    rowByLabel(page, "Hide modules for unloaded addons").switch:Click()
    check(w.entries.rxp:IsShown(), "and back")

    -- a module's switch works at once, in both directions
    page = openPage("qol")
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
    has(GameTooltip:Lines(), "RestedXP | " .. ADDON_MISSING, "minimap tooltip lists the modules")
    has(GameTooltip:Lines(), "Quality of Life | Running", "minimap tooltip, running module")
    b:GetScript("OnLeave")(b)
    b:Click("LeftButton")
    check(not w.frame:IsShown(), "minimap button closes the open window")
    b:Click("RightButton")
    check(w.frame:IsShown(), "right-click without a quick action opens it too")
    SlashCmdList.ALLEXTENSIONS("almanac")
    eq(window().active, "almanac", "/ae almanac opens that module")
    SlashCmdList.ALLEXTENSIONS("quality of life")
    eq(window().active, "qol", "/ae <module name> works too")
    SlashCmdList.ALLEXTENSIONS("Options")
    eq(window().active, "settings", "/ae options opens Settings")
    SlashCmdList.ALLEXTENSIONS("QualityOfLife")
    eq(window().active, "qol", "/ae <module name> as one word, in any case")
    SlashCmdList.ALLEXTENSIONS("titan")
    eq(window().active, "qol", "/ae with a name that is no module changes nothing")
    check(w.frame:IsShown(), "and leaves the window open")
    eq(AE:Command("rxp focus"), false, "/ae rxp focus without RestedXP is no command")
    eq(window().active, "rxp", "and opens the module's page, which says why")
    SlashCmdList.ALLEXTENSIONS("qol")
    SlashCmdList.ALLEXTENSIONS("")
    check(not w.frame:IsShown(), "/ae closes the open window")
    AllExtensions_OnCompartmentClick()
    check(w.frame:IsShown(), "addon list entry opens it")
    AllExtensions_Toggle()
    check(not w.frame:IsShown(), "the key binding closes it")
    noErrors("fresh install")
end

-- The sidebar: an entry for each module and one for Settings, at the left of the page.
function Scenarios.sidebar()
    local AE = start()
    SlashCmdList.ALLEXTENSIONS("")
    local w = window()
    local side = AE.UI.Sidebar.Peek()
    check(side.bar:IsShown(), "the window has the sidebar")
    for _, key in ipairs({ "rxp", "almanac", "qol", "itemtree", "settings" }) do
        check(w.entries[key] and w.entries[key]:IsShown(), "an entry for " .. key)
    end
    check(w.entries.rxp:GetTop() > w.entries.almanac:GetTop(), "the modules top down in their order")
    check(w.entries.settings:GetTop() < w.entries.itemtree:GetBottom(), "Settings below them")
    eq(side.scroll:GetVerticalScrollRange(), 0, "four modules fit without scrolling")
    local fixed, content = side.fixed, w.pages.qol:GetParent()
    check(fixed:IsShown() and side.browse:GetParent() == fixed and w.entries.settings:GetParent() == fixed,
        "Browse modules and Settings stand in a panel of their own")
    eq(side.bar:GetTop(), content:GetTop(), "the modules panel starts at the top of the page")
    eq(fixed:GetBottom(), content:GetBottom(), "the panel of the fixed entries ends at the bottom of the page")
    eq(side.bar:GetBottom() - fixed:GetTop(), AE.Theme.size.sidebarGap, "the gap between the panels is the gap to the page")
    eq(fixed:GetHeight(), side.browse:GetHeight() + w.entries.settings:GetHeight() + 2 + 12, "it takes the height of its two entries")
    check(side.browse:GetTop() < fixed:GetTop() and w.entries.settings:GetBottom() > fixed:GetBottom(), "both entries stand inside it")
    check(side.browse:GetBottom() >= w.entries.settings:GetTop(), "Browse modules above Settings")
    check(w.entries.itemtree:GetBottom() >= side.bar:GetBottom(), "the module entries stay in their own panel")
    local page = w.pages.qol
    check(page:GetLeft() > side.bar:GetRight() and page:GetRight() < w.frame:GetRight(),
        "the page stands between the sidebar and the window's right edge")
    eq(page:GetWidth(), page:GetParent().contentWidth, "the page is as wide as its rows expect")

    local function tip(key)
        local entry = w.entries[key]
        entry:GetScript("OnEnter")(entry)
        local text = GameTooltip:Lines()
        entry:GetScript("OnLeave")(entry)
        return text
    end
    has(tip("qol"), "Running", "a running module's entry says so")
    has(tip("rxp"), "RestedXP Guides is not installed.", "the entry of a module without its addon says why")

    openPage("rxp")
    AllExtensionsDB.ui.onlyUsable = true
    AE.UI.LayoutSidebar()
    check(not w.entries.rxp:IsShown(), "hiding the open module's entry")
    eq(window().active, "qol", "opens the first running module")
    AllExtensionsDB.ui.onlyUsable = nil
    AE.UI.LayoutSidebar()

    eq(AE:Command("sidebar"), false, "/ae sidebar is no command")
    noErrors("sidebar")
end

--@do-not-package@
-- /ae sidebar demo: more entries than fit, to test the scrolling.
function Scenarios.sidebar_demo()
    local AE = start()
    SlashCmdList.ALLEXTENSIONS("sidebar demo on")
    local w = window()
    check(w.frame and w.frame:IsShown(), "/ae sidebar demo on opens the closed window")
    local side = AE.UI.Sidebar.Peek()
    check(side.demo[1]:IsShown() and side.demo[#side.demo]:IsShown(), "with the demo entries")
    check(side.scroll:GetVerticalScrollRange() > 0, "more entries than fit: the list scrolls")
    local bottom, browseBottom = w.entries.settings:GetBottom(), side.browse:GetBottom()
    side.scroll:GetScript("OnMouseWheel")(side.scroll, -1)
    check(side.scroll:GetVerticalScroll() > 0, "the mouse wheel scrolls it")
    eq(w.entries.settings:GetBottom(), bottom, "Settings stays where it is")
    eq(side.browse:GetBottom(), browseBottom, "and so does Browse modules above it")
    check(side.browse:GetTop() <= side.scroll:GetBottom(), "below the list, not over it")
    side.browse:Click()
    check(AE.UI.Browse.IsShown(), "it still opens its window")
    AE.UI.Browse.Peek().frame:Hide()
    side.demo[2]:Click()
    check(side.overlay:IsShown(), "a demo entry shows a page of its own")
    w.entries.qol:Click()
    check(not side.overlay:IsShown(), "a module's entry closes it")
    eq(window().active, "qol", "and opens the module")
    side.demo[2]:Click()
    w.entries.settings:Click()
    check(not side.overlay:IsShown() and window().active == "settings", "so does Settings")
    SlashCmdList.ALLEXTENSIONS("sidebar demo off")
    check(not side.demo[1]:IsShown(), "/ae sidebar demo off takes them away")
    eq(side.scroll:GetVerticalScrollRange(), 0, "and the list fits again")
    noErrors("sidebar demo")
end
--@end-do-not-package@

---------------------------------------------------------------------------------------------
-- Browse modules
---------------------------------------------------------------------------------------------

local function browse() return core().UI.Browse.Peek() end
local function listed() return table.concat(browse().listed, " ") end

-- The player clicks into the search box and types: the box holds text.
local function search(text)
    local box = browse().search
    box:SetFocus()
    S.Type(box, text)
end

-- The word right of the light called name on a card, also in the frames inside it.
local function lightWord(card, name)
    for _, holder in ipairs({ card:GetChildren() }) do
        local texts = {}
        for _, region in ipairs({ holder:GetRegions() }) do
            if region:GetObjectType() == "FontString" then texts[#texts + 1] = region end
        end
        if #texts == 2 and holder:IsShown() then
            if texts[1]:GetText() == name then return texts[2]:GetText() end
            if texts[2]:GetText() == name then return texts[1]:GetText() end
        end
        local inside = holder:IsShown() and lightWord(holder, name)
        if inside then return inside end
    end
end

-- Every text shown on a frame and in it.
local function textsIn(frame, out)
    out = out or {}
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:GetObjectType() == "FontString" and region:IsShown() and region:GetText() then out[#out + 1] = region:GetText() end
    end
    for _, child in ipairs({ frame:GetChildren() }) do
        if child:IsShown() then textsIn(child, out) end
    end
    return table.concat(out, " | ")
end

local function tipOf(widget)
    widget:GetScript("OnEnter")(widget)
    local text = GameTooltip:Lines()
    widget:GetScript("OnLeave")(widget)
    return text
end

-- Kit with a fork, its integration with a fork, Second; Other is installed, Almanac installed
-- but turned off in the AddOns list, RestedXP Guides and ItemTree not installed.
local function browseLogin()
    for _, name in ipairs({ "AllExtensions_TestKit", "AllExtensions_TestKit_Fork", "AllExtensions_TestKit_Other",
        "AllExtensions_TestKit_Other_Fork", "AllExtensions_TestSecond" }) do
        S.Install(name)
    end
    S.installed.Almanac, S.disabled.Almanac = true, true
    return start({ Other = "2.0" })
end

-- The sidebar entry, the window, the list and the search.
function Scenarios.browse_window()
    local AE = browseLogin()
    SlashCmdList.ALLEXTENSIONS("")
    local w, side = window(), AE.UI.Sidebar.Peek()
    local entry = side.browse
    check(entry and entry:IsShown(), "the sidebar has a Browse modules entry")
    check(entry:GetParent() == side.fixed, "fixed: it is not in the scrolling list")
    check(entry:GetBottom() >= w.entries.settings:GetTop(), "it stands above Settings")
    check(entry:GetTop() <= side.scroll:GetBottom(), "and below the module list")
    eq(w.entries.browse, nil, "it is no page of the main window")
    has(tipOf(entry), "Open a separate window to search your installed modules and the catalog.", "its tooltip")

    local active = w.active
    entry:Click()
    local b = browse()
    check(b.frame and b.frame:IsShown(), "the entry opens the Browse modules window")
    eq(b.frame:GetParent(), UIParent, "a window of its own")
    check(w.frame:IsShown() and window().active == active, "the main window stays open on its page")
    eq(b.frame:GetFrameStrata(), "DIALOG", "it stands above the main window (" .. w.frame:GetFrameStrata() .. ")")
    check(not b.search:HasFocus() and not b.search:IsAutoFocus(), "the search box does not take the keyboard when it opens")
    eq(AE:Command("browse"), false, "no /ae command for it")

    local order = {}
    for _, mod in ipairs(AE.order) do order[#order + 1] = mod.id end
    eq(listed(), table.concat(order, " "), "one row per installed module, in the sidebar's order")
    eq(b.chosen, order[1], "the first row is chosen")
    check(b.cards[order[1]]:IsShown(), "and its card is shown")

    -- search
    local cases = {
        { "QUALITY", "qol", "by name, not case sensitive" },
        { "everyday", "qol", "by description" },
        { "tester", "second kit", "by author" },
        { "guides", "rxp", "by the name of the addon the module extends" },
        { "questie", "rxp", "by an integration" },
        { "bob", "kit", "by the author of an integration's second source" },
        { "forker", "kit", "by the author of the module's second source" },
        { "kit fork", "kit", "by the name of the second source" },
        { "test kit", "kit", "several words: each must be found" },
        { "  tester   second ", "second", "spaces around and between the words" },
    }
    for _, case in ipairs(cases) do
        search(case[1])
        eq(listed(), case[2], "search " .. case[3])
    end
    eq(browse().chosen, "second", "a chosen module that the search leaves out: the first one left is chosen")
    search("zzz")
    eq(listed(), "", "no match: no rows")
    check(browse().empty:IsShown(), "one line instead")
    eq(browse().empty:GetText(), "No matching modules", "which says so")
    check(browse().blank:IsShown() and not browse().cards.second:IsShown(), "and no card")
    S.Escape()
    check(not browse().search:HasFocus() and b.frame:IsShown(), "Escape leaves the search box, the window stays")
    b.search.clear:Click()
    eq(listed(), table.concat(order, " "), "the clear button empties it: all modules")
    eq(browse().chosen, "second", "the chosen one stays chosen")
    check(not browse().empty:IsShown(), "and the line is gone")
    search("forker")
    b.frame:Hide()
    check(not b.search:HasFocus(), "closing the window gives the keyboard back")
    entry:Click()
    eq(listed(), "kit", "the search stays for the session")
    local saved = false
    local function scan(t)
        for _, v in pairs(t) do
            if v == "forker" then saved = true elseif type(v) == "table" then scan(v) end
        end
    end
    scan(AllExtensionsDB)
    check(not saved, "but is not saved")

    -- in combat: the box is ours, not the game's
    S.combat = true
    search("almanac")
    eq(listed(), "rxp almanac", "typing works in combat")
    S.combat = false

    -- Escape: the box first, then the windows
    S.Escape()
    check(b.frame:IsShown(), "the first Escape only leaves the box")
    S.Escape()
    check(not b.frame:IsShown(), "the next one closes the window")
    eq(UISpecialFrames[#UISpecialFrames], "AllExtensionsBrowseFrame", "as one of the game's special windows")
    noErrors("browse window")
end

-- "Only for your addons", and that it is saved.
function Scenarios.browse_only_my_addons()
    local AE = browseLogin()
    AE.UI.Browse.Open()
    local only = browse().only
    eq(only.spec.label, "Only for your addons", "the switch")
    only:Refresh()
    eq(only.switch:GetChecked(), false, "starts off")
    only.switch:Click()
    eq(listed(), "almanac qol second kit", "on: no RestedXP and ItemTree, whose addons are not installed")
    eq(AE.modules.almanac.state, "inactive", "Almanac is listed: it is installed, though not loaded")
    eq(AllExtensionsDB.ui.onlyMyAddons, true, "the choice is saved")
    search("guides")
    eq(listed(), "", "the search looks only in what the switch leaves")
    check(browse().empty:IsShown(), "and says so")
    only.switch:Click()
    eq(listed(), "rxp", "off again: all modules")
    eq(AllExtensionsDB.ui.onlyMyAddons, nil, "and nothing saved")
    noErrors("browse only my addons")
end

function Scenarios.browse_saved_switch()
    AllExtensionsDB = { version = 2, ui = { onlyMyAddons = true } }
    local AE = start()
    AE:Open()
    window().entries.qol:Click()
    AE.UI.Sidebar.Peek().browse:Click()
    eq(browse().only.switch:GetChecked(), true, "the saved switch is on")
    eq(listed(), "qol", "and filters: only the module that needs no addon")
    noErrors("browse saved switch")
end

-- The card of the chosen module, and its button.
function Scenarios.browse_card()
    local AE = browseLogin()
    AE.UI.Browse.Open()
    local b = browse()
    b.rows.kit:Click()
    eq(browse().chosen, "kit", "a click on a row chooses it")
    local card = b.cards.kit
    check(card and card:IsShown(), "and shows its card")
    check(not b.cards[AE.order[1].id]:IsShown(), "in place of the other one")
    local text = textsIn(card)
    for _, part in ipairs({ "Test Kit", "Running", "A module whose content each test decides.", "By Tester, version 0.1",
        "SOURCES", "INTEGRATIONS", "Open module page" }) do
        has(text, part, "the card")
    end
    check(not text:find("EXTENDS", 1, true), "no EXTENDS for a module that needs no addon")
    eq(lightWord(card, "AllExtensions_TestKit"), "Selected", "its sources: the one chosen")
    eq(lightWord(card, "AllExtensions_TestKit_Fork"), "Not selected", "and the other one")
    eq(lightWord(card, "Other Addon · Ann"), "Loaded", "its integration, with its addon's state")
    eq(lightWord(card, "AllExtensions_TestKit_Other"), "Selected", "the integration's sources under it")
    eq(lightWord(card, "AllExtensions_TestKit_Other_Fork"), "Not selected", "both of them")
    card.open:GetScript("OnEnter")(card.open)
    check(not GameTooltip:IsOwned(card.open), "the button has no tooltip while it works")
    card.open:GetScript("OnLeave")(card.open)

    AE.Units.SetSource(AE.modules.kit, "AllExtensions_TestKit_Fork")
    card = browse().cards.kit
    eq(lightWord(card, "AllExtensions_TestKit_Fork"), "After reload", "the newly chosen source runs after a reload")
    eq(lightWord(card, "AllExtensions_TestKit"), "Until reload", "the loaded one until then")
    AE.Units.SetSource(AE.modules.kit, "AllExtensions_TestKit")

    browse().rows.rxp:Click()
    card = browse().cards.rxp
    eq(lightWord(card, "RestedXP Guides"), "Not installed", "EXTENDS: the addon the module extends, with its state")
    has(textsIn(card), "EXTENDS", "under its caption")
    browse().rows.almanac:Click()
    eq(lightWord(browse().cards.almanac, "Almanac"), "Not loaded", "an addon turned off in the AddOns list")

    -- the button opens the module's page in the main window
    browse().rows.kit:Click()
    browse().cards.kit.open:Click()
    check(window().frame and window().frame:IsShown(), "the button opens the main window")
    eq(window().active, "kit", "on the module's page")
    check(not browse().frame:IsShown(), "and closes Browse modules")

    -- a module whose sidebar entry is hidden: the main window cannot show its page
    AllExtensionsDB.ui.onlyUsable = true
    AE.UI.LayoutSidebar()
    AE.UI.Browse.Open()
    browse().rows.rxp:Click()
    local open = browse().cards.rxp.open
    check(not open:IsEnabled(), "greyed out while Settings hides the module's entry")
    has(tipOf(open), "turn off \"Hide modules for unloaded addons\" in Settings.", "and its tooltip says why")
    open:Click()
    check(browse().frame:IsShown() and window().active == "kit", "a click does nothing")
    AllExtensionsDB.ui.onlyUsable = nil
    AE:RefreshUI()
    check(browse().cards.rxp.open:IsEnabled(), "usable again when the entry is back")
    noErrors("browse card")
end

-- Browse modules follows the Size setting and Reset, can be moved, and keeps its place.
function Scenarios.browse_size_and_place()
    local AE = start()
    AE:Open("settings")
    AE.UI.Sidebar.Peek().browse:Click()
    local frame = browse().frame
    eq(frame:GetScale(), 1, "normal size")
    eq(select(1, frame:GetPoint()), "CENTER", "first opened in the middle of the screen")
    frame:GetScript("OnDragStop")(frame)
    check(AllExtensionsDB.window.browseLeft ~= nil and AllExtensionsDB.window.browseTop ~= nil, "where it was dragged is saved")
    rowByLabel(window().pages.settings, "Size").spec.set(110)
    eq(frame:GetScale(), 1.1, "the Size setting scales it too")
    rowByLabel(window().pages.settings, "Position and size").button:Click()
    eq(frame:GetScale(), 1, "Reset: normal size")
    eq(AllExtensionsDB.window.browseLeft, nil, "and the place is forgotten")
    eq(select(1, frame:GetPoint()), "CENTER", "it is centered")
    noErrors("browse size and place")
end

---------------------------------------------------------------------------------------------
-- Browse modules: the catalog's modules that are not installed
---------------------------------------------------------------------------------------------

local CATALOG_TEXTS = {
    status = "Status", date = "Catalog from %s", caption = "PROJECT LINK", whose = "For %s",
    copy = "Click the link to select it. Copy with Ctrl+C (Cmd+C on Mac).",
    restart = "Restart the game after installing. A reload won't find new addon folders.",
    turnedOff = "If %s is turned off in the AddOns list, enable it and reload.",
    showLink = "Click: show its link", showModuleLink = "Click: show the module's link",
}
local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- A catalog as tools\catalog.py writes it. With browseLogin Kit is installed, the others are
-- not; the addon Other is installed, Zebra Addon is not.
local function testCatalog()
    return { format = 1, date = "2026-11-20", modules = {
        {
            id = "kit", folder = "AllExtensions_TestKit", name = "Test Kit", icon = "Interface\\Icons\\INV_Misc_Note_01",
            desc = "A module whose content each test decides.", author = "Tester", version = "0.1",
            link = "https://github.com/tester/AllExtensions_TestKit",
            integrations = {
                { id = "other", name = "AllExtensions: Test kit for Other", folder = "AllExtensions_TestKit_Other",
                  author = "Ann", addon = "Other", addonTitle = "Other Addon", link = "https://github.com/tester/AllExtensions_TestKit" },
                { id = "extra", name = "AllExtensions: Test kit for Extra", folder = "AllExtensions_TestKit_Extra",
                  author = "Dee", addon = "Extra", addonTitle = "Extra Addon", link = "https://github.com/dee/AllExtensions_TestKit_Extra" },
            },
            sources = {
                { folder = "AllExtensions_TestKit_Fork", author = "Forker", link = "https://github.com/forker/AllExtensions_TestKit_Fork" },
                { folder = "AllExtensions_TestKit_Plus", author = "Pat", link = "https://www.curseforge.com/projects/77" },
                { folder = "AllExtensions_TestKit_Same", author = "Sam", link = "https://github.com/tester/AllExtensions_TestKit" },
            },
            more = { "AllExtensions: Test kit for Other", "Ann", "Other Addon", "Other", "AllExtensions: Test kit for Extra",
                "Dee", "Extra Addon", "Extra", "Forker", "Pat", "Sam" },
        },
        {
            id = "zebra", folder = "AllExtensions_Zebra", name = "Zebra Notes", icon = "Interface\\Icons\\INV_Misc_Note_02",
            desc = "Notes about zebras.", author = "Zed", version = "3.1", addon = "ZebraAddon", addonTitle = "Zebra Addon",
            link = "https://www.curseforge.com/projects/4242", integrations = {}, sources = {}, more = { "Zebra Addon", "ZebraAddon" },
        },
        {
            id = "apple", folder = "AllExtensions_Apple", name = "apple tools", desc = "Tools for apples.", author = "Ann",
            link = "https://github.com/ann/AllExtensions_Apple",
            integrations = {
                { id = "other", name = "AllExtensions: Apple for Other", folder = "AllExtensions_Apple_Other", author = "Bob",
                  addon = "Other", addonTitle = "Other Addon", link = "https://github.com/bob/AllExtensions_Apple_Other" },
            },
            sources = { { folder = "AllExtensions_Apple_Fork", author = "Wren", link = "https://github.com/wren/AllExtensions_Apple_Fork" } },
            more = { "AllExtensions: Apple for Other", "Bob", "Other Addon", "Other", "Wren" },
        },
        {
            id = "mango", folder = "AllExtensions_Mango", name = "Mango", icon = "Interface\\AddOns\\AllExtensions_Mango\\icon",
            desc = "Mangoes for Other.", author = "Mo", version = "1.0", addon = "Other", addonTitle = "Other Addon",
            link = "https://github.com/mo/AllExtensions_Mango", integrations = {}, sources = {}, more = {},
        },
        {
            id = "evil", folder = "AllExtensions_Evil", name = "Evil |cffff0000Red",
            desc = "Line one\nline two |TInterface\\Icons\\x:999|t and |Hurl|h", author = "|Hurl|hMallory",
            link = "https://github.com/mallory/AllExtensions_Evil", integrations = {}, sources = {}, more = {},
        },
    } }
end

local INSTALLED = "rxp almanac qol itemtree second kit"

-- The player opens the dropdown and clicks one of its choices.
local function pick(drop, key)
    drop:Click()
    for _, f in ipairs(S.frames) do
        local menu = f:GetParent()
        if f.key == key and f:IsShown() and menu and menu:IsShown() and menu:GetFrameStrata() == "FULLSCREEN_DIALOG" then
            f:Click()
            return
        end
    end
    error("no menu choice " .. tostring(key), 2)
end

-- The labels of the open menu, top down.
local function menuLabels()
    local labels = {}
    for _, f in ipairs(S.frames) do
        local menu = f:GetParent()
        if f.key ~= nil and f:IsShown() and menu and menu:IsShown() and menu:GetFrameStrata() == "FULLSCREEN_DIALOG" then
            labels[#labels + 1] = f.text:GetText()
        end
    end
    return table.concat(labels, ", ")
end

-- The list: the order, the status words, the Status dropdown, the switch, the search, the
-- date, and text from other people's repositories.
function Scenarios.browse_catalog_list()
    local AE = browseLogin()
    AE.Catalog = testCatalog()
    AE.UI.Browse.Open()
    local b = browse()
    eq(listed(), INSTALLED .. " apple evil mango zebra", "installed modules first, then the catalog's other modules by name")
    eq(b.rows.zebra.state:GetText(), "Not installed", "a module of the catalog that is not installed")
    eq(b.rows.itemtree.state:GetText(), ADDON_MISSING, "an installed module whose addon is missing has a word of its own")
    eq(b.rows.almanac.state:GetText(), "Not loaded", "an installed module whose addon is turned off")
    eq(b.rows.kit.state:GetText(), "Running", "the catalog's entry of an installed module adds no row")
    eq(b.rows.zebra.icon:GetTexture(), "Interface\\Icons\\INV_Misc_Note_02", "a game icon from the catalog")
    eq(b.rows.apple.icon:GetTexture(), DEFAULT_ICON, "no icon: the default one")
    eq(b.rows.mango.icon:GetTexture(), DEFAULT_ICON, "a picture file of the module: the default one")

    -- the Status dropdown
    check(b.statusDrop:IsShown() and b.statusText:IsShown(), "the Status dropdown is offered")
    eq(b.statusText:GetText(), CATALOG_TEXTS.status, "with its label")
    eq(b.statusDrop.label:GetText(), "All", "it starts on All")
    b.statusDrop:Click()
    eq(menuLabels(), "All, Installed, Not installed", "its choices")
    b.statusDrop:Click()
    pick(b.statusDrop, "installed")
    eq(listed(), INSTALLED, "Installed: every installed module, whatever its state")
    pick(b.statusDrop, "missing")
    eq(listed(), "apple evil mango zebra", "Not installed: the catalog's other modules")
    b.frame:Hide()
    AE.UI.Browse.Open()
    eq(listed(), "apple evil mango zebra", "the choice lasts for the session")
    eq(browse().statusDrop.label:GetText(), "Not installed", "and the dropdown shows it")
    local saved = false
    local function scan(t)
        for _, v in pairs(t) do
            if v == "missing" then saved = true elseif type(v) == "table" then scan(v) end
        end
    end
    scan(AllExtensionsDB)
    check(not saved, "but is not saved")
    pick(b.statusDrop, "all")

    -- Only for your addons
    b.only.switch:Click()
    eq(listed(), "almanac qol second kit apple evil mango", "Only for your addons: a catalog module that needs no addon, or one the game finds")
    b.only.switch:Click()

    -- the search looks in the catalog's texts too
    local cases = {
        { "wren", "apple", "by the author of another source" },
        { "apple_fork", "apple", "by the folder of another source" },
        { "apple for other", "apple", "by the name of an integration" },
        { "dee", "kit", "an installed module, by the catalog's texts" },
        { "testkit_plus", "kit", "an installed module, by a folder of the catalog" },
        { "testkit_fork", "kit", "an installed module, by the folder of its second source" },
        { "zebra addon", "zebra", "by the addon a catalog module extends" },
        { "|hurl|h", "evil", "the text as written" },
        { "line two", "evil", "across a line break" },
    }
    for _, case in ipairs(cases) do
        search(case[1])
        eq(listed(), case[2], "search " .. case[3])
    end
    b.search.clear:Click()

    -- the date of the copy
    check(b.date:IsShown(), "the window shows the date of the catalog's copy")
    eq(b.date:GetText(), CATALOG_TEXTS.date:format("2026-11-20"), "the date")

    -- text from other people's repositories is shown as written
    has(textsIn(b.rows.evil), "Evil ||cffff0000Red", "a color code is not a color")
    has(textsIn(b.rows.evil), "Line one line two ||TInterface\\Icons\\x:999||t and ||Hurl||h", "no icon, no link, one line")
    noErrors("browse catalog list")
end

-- The details of a module that is not installed: what the catalog says, and its link.
function Scenarios.browse_catalog_details()
    local AE = browseLogin()
    AE.Catalog = testCatalog()
    AE.UI.Browse.Open()
    browse().rows.zebra:Click()
    local card = browse().cards.zebra
    check(card and card:IsShown(), "a click on the row shows its details")
    local text = textsIn(card)
    for _, part in ipairs({ "Zebra Notes", "Not installed", "Notes about zebras.", "By Zed, version 3.1", "EXTENDS",
        CATALOG_TEXTS.caption, CATALOG_TEXTS.whose:format("Zebra Notes"), CATALOG_TEXTS.copy, CATALOG_TEXTS.restart }) do
        has(text, part, "the details")
    end
    check(card.open == nil and not text:find("Open module page", 1, true), "no Open module page")
    eq(card.icon:GetTexture(), "Interface\\Icons\\INV_Misc_Note_02", "its game icon")
    eq(lightWord(card, "Zebra Addon"), "Not installed", "EXTENDS: the addon, as the game reports it")

    -- the link box
    local box, link = card.box, "https://www.curseforge.com/projects/4242"
    eq(box:GetText(), link, "a CurseForge link, as the catalog has it")
    check(not box:HasFocus(), "the box does not take the keyboard by itself")
    box:SetFocus()
    eq(S.Selected(box), link, "a click selects the whole link")
    box:GetScript("OnMouseUp")(box)
    eq(S.Selected(box), link, "also after the click placed the cursor")
    S.Type(box, "something else")
    eq(box:GetText(), link, "the player cannot change it")
    eq(S.Selected(box), link, "and it stays selected")
    S.Escape()
    check(not box:HasFocus() and browse().frame:IsShown(), "Escape gives the keyboard back")
    eq(S.Selected(box), "", "and nothing is selected")
    box:SetFocus()
    browse().frame:Hide()
    check(not box:HasFocus(), "closing the window gives it back too")
    AE.UI.Browse.Open()

    -- SOURCES and INTEGRATIONS from the catalog; a line with a link of its own
    browse().rows.apple:Click()
    card = browse().cards.apple
    eq(card.icon:GetTexture(), DEFAULT_ICON, "without an icon: the default one")
    eq(card.box:GetText(), "https://github.com/ann/AllExtensions_Apple", "a repository link")
    eq(card.whose:GetText(), CATALOG_TEXTS.whose:format("apple tools"), "the box says whose link it is")
    eq(lightWord(card, "AllExtensions_Apple"), "Not installed", "SOURCES: its own folder")
    eq(lightWord(card, "AllExtensions_Apple_Fork"), "Not installed", "and the other one")
    eq(lightWord(card, "Other Addon · Bob"), "Not installed", "INTEGRATIONS: named as an installed one would be")
    eq(card.links.AllExtensions_Apple, nil, "a line with the module's own link offers no link")
    local fork = card.links.AllExtensions_Apple_Fork
    has(tipOf(fork), CATALOG_TEXTS.showLink, "a line with a link of its own says what a click does")
    fork:Click()
    eq(card.box:GetText(), "https://github.com/wren/AllExtensions_Apple_Fork", "a click puts its link into the box")
    eq(card.whose:GetText(), CATALOG_TEXTS.whose:format("AllExtensions_Apple_Fork"), "and the box says whose it is")
    has(tipOf(fork), CATALOG_TEXTS.showModuleLink, "clicked again it shows the module's link")
    fork:Click()
    eq(card.box:GetText(), "https://github.com/ann/AllExtensions_Apple", "and does")
    card.links["Other Addon · Bob"]:Click()
    eq(card.box:GetText(), "https://github.com/bob/AllExtensions_Apple_Other", "an integration from another repository")

    browse().rows.mango:Click()
    eq(browse().cards.mango.icon:GetTexture(), DEFAULT_ICON, "a picture file of the module is not shown")
    eq(lightWord(browse().cards.mango, "Other Addon"), "Loaded", "EXTENDS: an addon the game has")

    -- text from other people's repositories
    browse().rows.evil:Click()
    text = textsIn(browse().cards.evil)
    has(text, "Evil ||cffff0000Red", "the name as written")
    has(text, "Line one line two ||TInterface\\Icons\\x:999||t and ||Hurl||h", "the description as written")
    has(text, "By ||Hurl||hMallory", "the author as written")

    -- a name too long for one line in the head: it wraps, and what is under it moves down
    browse().rows.zebra:Click()
    local top = browse().cards.zebra.view:GetTop()
    AE.Catalog.modules[2].name = "Zebra Notes With A Name Far Too Long For The Head Of The Details"
    AE.Catalog = { format = 1, date = "2026-11-20", modules = AE.Catalog.modules }
    AE:RefreshUI()
    browse().rows.zebra:Click()
    card = browse().cards.zebra
    eq(card.name:GetText(), "Zebra Notes With A Name Far Too Long For The Head Of The Details", "the whole name")
    check(card.name:GetNumLines() > 1 and not card.name:IsTruncated(), "on more than one line, nothing cut off")
    check(card.state:GetTop() <= card.name:GetBottom(), "the status stays under it")
    check(card.view:GetTop() < top, "and the details under the head move down")
    local row = browse().rows.zebra
    has(textsIn(row), "Zebra Notes With A Name Far Too Long For The Head Of The Details", "the list shows the whole name too")
    check(row:GetHeight() > core().Theme.size.browseRowH, "and its row grows")
    noErrors("browse catalog details")
end

-- An installed module: the catalog adds its integrations and folders that are not installed.
function Scenarios.browse_catalog_installed()
    local AE = browseLogin()
    AE.Catalog = testCatalog()
    AE.UI.Browse.Open()
    browse().rows.kit:Click()
    local card = browse().cards.kit
    eq(lightWord(card, "AllExtensions_TestKit"), "Selected", "its own folders as before")
    eq(lightWord(card, "AllExtensions_TestKit_Plus"), "Not installed", "SOURCES: a folder of the catalog that is not installed")
    eq(lightWord(card, "AllExtensions_TestKit_Same"), "Not installed", "another one")
    eq(lightWord(card, "Other Addon · Ann"), "Loaded", "INTEGRATIONS: the installed one")
    eq(lightWord(card, "Extra Addon · Dee"), "Not installed", "and the catalog's one that is not installed")
    local _, twice = textsIn(card):gsub("Other Addon · Ann", "")
    eq(twice, 1, "an integration that is installed is not added again")
    eq(card.links.AllExtensions_TestKit_Same, nil, "a line with the module's link offers none of its own")
    eq(card.box:GetText(), "https://www.curseforge.com/projects/77", "the link box shows the first link of its own")
    eq(card.whose:GetText(), CATALOG_TEXTS.whose:format("AllExtensions_TestKit_Plus"), "and whose it is")
    has(textsIn(card), CATALOG_TEXTS.restart, "with the restart note")
    check(card.open:IsShown(), "Open module page stays")
    eq(tipOf(card.links.AllExtensions_TestKit_Plus), "AllExtensions_TestKit_Plus", "the line whose link is shown: no hint, a click changes nothing")
    local extra = card.links["Extra Addon · Dee"]
    has(tipOf(extra), CATALOG_TEXTS.showLink, "another line says what a click does")
    extra:Click()
    eq(card.box:GetText(), "https://github.com/dee/AllExtensions_TestKit_Extra", "a click on another line shows its link")
    eq(tipOf(extra), "Extra Addon · Dee", "an installed module has no link of its own to go back to")
    extra:Click()
    eq(card.box:GetText(), "https://github.com/dee/AllExtensions_TestKit_Extra", "so the line's link stays")
    browse().rows.second:Click()
    eq(browse().cards.second.box, nil, "a module without such a line has no link box")

    -- the catalog is gone: the details are built again
    AE.Catalog = { format = 1, date = "2026-11-21", modules = {} }
    AE:RefreshUI()
    browse().rows.kit:Click()
    card = browse().cards.kit
    check(card.box == nil and lightWord(card, "AllExtensions_TestKit_Plus") == nil, "without the catalog its lines are gone")
    noErrors("browse catalog installed")
end

-- No catalog: no rows from it, no dropdown and no date.
function Scenarios.browse_catalog_none()
    local AE = browseLogin()
    AE.UI.Browse.Open()
    local b = browse()
    eq(AE.Catalog.format, 1, "the data file is loaded")
    AE.Catalog = { format = 1, date = "2026-11-20", modules = {} }
    AE:RefreshUI()
    eq(listed(), INSTALLED, "an empty catalog: the installed modules")
    check(not b.statusDrop:IsShown() and not b.statusText:IsShown(), "no Status dropdown")
    check(not b.date:IsShown(), "and no date")

    local unknown = testCatalog()
    unknown.format = 2
    AE.Catalog = unknown
    AE:RefreshUI()
    eq(listed(), INSTALLED, "a format this version does not read: no catalog")
    check(not b.statusDrop:IsShown() and not b.date:IsShown(), "no dropdown, no date")
    AE.Catalog = nil
    AE:RefreshUI()
    eq(listed(), INSTALLED, "no data at all")

    AE.Catalog = { format = 1, date = "2026-11-20", modules = { testCatalog().modules[1] } }
    AE:RefreshUI()
    check(not b.statusDrop:IsShown(), "every module of the catalog is installed: no dropdown, its choice would change nothing")
    check(b.date:IsShown(), "the date still")

    AE.Catalog = testCatalog()
    AE:RefreshUI()
    pick(b.statusDrop, "missing")
    AE.Catalog = { format = 1, date = "2026-11-20", modules = {} }
    AE:RefreshUI()
    eq(listed(), INSTALLED, "the dropdown goes away and its choice with it")
    AE.Catalog = testCatalog()
    AE:RefreshUI()
    eq(b.statusDrop.label:GetText(), "All", "back on All")
    noErrors("browse catalog none")
end

-- A module folder the game finds but that is turned off in the AddOns list.
function Scenarios.browse_catalog_turned_off()
    S.Install("AllExtensions_TestSecond")
    S.disabled.AllExtensions_TestSecond = true
    local AE = start()
    eq(AE.modules.second, nil, "the core does not offer it")
    AE.Catalog = { format = 1, date = "2026-11-20", modules = {
        { id = "second", folder = "AllExtensions_TestSecond", name = "Second", desc = "A second module for the tests.",
          link = "https://github.com/tester/AllExtensions_TestSecond", integrations = {}, sources = {}, more = {} },
        testCatalog().modules[2],
    } }
    AE.UI.Browse.Open()
    local b = browse()
    eq(b.rows.second.state:GetText(), "Not loaded", "installed, though it does not run")
    pick(b.statusDrop, "installed")
    eq(listed(), "rxp almanac qol itemtree second", "it counts as installed")
    b.rows.second:Click()
    local card = browse().cards.second
    has(textsIn(card), CATALOG_TEXTS.turnedOff:format("AllExtensions_TestSecond"), "its details say what to do")
    eq(card.box, nil, "and offer no link to install it")
    noErrors("browse catalog turned off")
end

-- An installed module or integration whose addon is missing has one word, everywhere.
function Scenarios.addon_missing_word()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    local AE = start()
    AE:Open("rxp")
    has(textsIn(window().pages.rxp), ADDON_MISSING, "the module's page")
    local settings = openPage("settings")
    eq(lightWord(settings, "RestedXP"), ADDON_MISSING, "the Settings page")
    eq(rowByLabel(settings, "Hide modules for unloaded addons").spec.desc,
        "Hides modules marked \"" .. ADDON_MISSING .. "\" or \"Not loaded\" from the sidebar.", "the switch that hides them")
    has(tipOf(AllExtensionsMinimapButton), "RestedXP | " .. ADDON_MISSING, "the minimap button")
    has(tipOf(window().entries.rxp), "RestedXP Guides is not installed.", "the sidebar entry says which addon")
    eq(lightWord(openPage("kit"), "Other Addon · Ann"), ADDON_MISSING, "an integration whose addon is missing")
    AE.UI.Browse.Open()
    eq(browse().rows.rxp.state:GetText(), ADDON_MISSING, "a row of Browse modules")
    browse().rows.rxp:Click()
    eq(browse().cards.rxp.state:GetText(), ADDON_MISSING, "its details")
    eq(lightWord(browse().cards.rxp, "RestedXP Guides"), "Not installed", "EXTENDS: the addon itself is not installed")
    browse().rows.kit:Click()
    eq(lightWord(browse().cards.kit, "Other Addon · Ann"), ADDON_MISSING, "the integration in the details")
    noErrors("addon missing word")
end

--@do-not-package@
-- /ae browse demo: demo modules in place of the catalog.
function Scenarios.browse_demo()
    local AE = start()
    SlashCmdList.ALLEXTENSIONS("browse demo")
    check(AE.UI.Browse.IsShown(), "/ae browse demo opens Browse modules")
    local b = browse()
    local others = 0
    for _, key in ipairs(b.listed) do
        if not AE.modules[key] then others = others + 1 end
    end
    eq(others, 11, "with the demo modules that are not installed")
    check(b.statusDrop:IsShown() and b.date:IsShown(), "the dropdown and the date")
    for _, key in ipairs(b.listed) do b.rows[key]:Click() end
    check(browse().cards.qol.box ~= nil, "Quality of Life is in the demo too: its details get the added lines")
    AE:Open("settings")
    has(textsIn(window().pages.settings), "/ae browse demo", "the Settings card lists the command")
    SlashCmdList.ALLEXTENSIONS("browse demo")
    eq(listed(), "rxp almanac qol itemtree", "a second call turns the demo off")
    check(not browse().statusDrop:IsShown(), "and the dropdown goes")
    noErrors("browse demo")
end
--@end-do-not-package@

-- Both windows always fit the screen. A saved size that does not fit is used smaller, and kept.
function Scenarios.windows_fit_screen()
    UIParent:SetSize(1365, 768) -- 16:9 at the game's usual UI scale
    AllExtensionsDB = { version = 2, window = { scale = 1.3 } }
    local AE = start()
    AE:Open("settings")
    local w = window()
    eq(w.frame:GetScale(), 1.2, "130 % does not fit: the window uses 120 %")
    check(w.frame:GetWidth() * 1.2 <= 1365 and w.frame:GetHeight() * 1.2 <= 768, "which fits")
    eq(AllExtensionsDB.window.scale, 1.3, "the saved size stays")
    local keys = {}
    for _, option in ipairs(AE.UI.SizeChoices()) do keys[#keys + 1] = option.key end
    eq(table.concat(keys, " "), "70 80 90 100 110 120", "the Size dropdown offers no size the screen cuts down")
    local size = rowByLabel(w.pages.settings, "Size")
    eq(size.drop.label:GetText(), "120 %", "and shows the size in use")
    has(tipOf(size), "only sizes that fit", "its tooltip says why 130 % is missing")
    AE.UI.Sidebar.Peek().browse:Click()
    eq(browse().frame:GetScale(), 1.2, "Browse modules uses the same size")

    -- a smaller screen while the windows are open: the limit is no step of the list
    UIParent:SetSize(1250, 700)
    S.Fire("DISPLAY_SIZE_CHANGED")
    eq(w.frame:GetScale(), 1.09, "both windows shrink at once")
    eq(browse().frame:GetScale(), 1.09, "Browse modules too")
    keys = {}
    for _, option in ipairs(AE.UI.SizeChoices()) do keys[#keys + 1] = option.key end
    eq(table.concat(keys, " "), "70 80 90 100 109", "the largest size that fits is the last choice")
    eq(size.drop.label:GetText(), "109 %", "the dropdown follows")
    size.spec.set(109)
    eq(AllExtensionsDB.window.scale, 1.09, "it can be chosen")

    -- a large screen: the saved size counts again
    AllExtensionsDB.window.scale = 1.3
    UIParent:SetSize(1920, 1080)
    S.Fire("UI_SCALE_CHANGED")
    eq(w.frame:GetScale(), 1.3, "on a screen where it fits, the saved size is used")
    eq(#AE.UI.SizeChoices(), 7, "with every choice")
    rowByLabel(w.pages.settings, "Position and size").button:Click()
    eq(w.frame:GetScale(), 1, "Reset: 100 %")
    UIParent:SetSize(1000, 600)
    S.Fire("DISPLAY_SIZE_CHANGED")
    rowByLabel(window().pages.settings, "Position and size").button:Click()
    eq(w.frame:GetScale(), 0.9, "Reset on a screen too small for 100 %: the limit")
    noErrors("windows fit screen")
end

-- Saved settings from an earlier session are used; a module that is off is not loaded.
function Scenarios.saved_settings()
    S.cvars.GamePadEnable = "1"
    AllExtensionsDB = {
        version = 2,
        window = { scale = 1.2, left = 300, top = 700 },
        ui = { lastTab = "qol", sidebar = true }, -- sidebar: left by a test version, no longer read
        modules = { qol = { enabled = false, features = { ["no-gamepad"] = true } } },
    }
    local AE = start()
    eq(AE.modules.qol.state, "off", "module saved as off")
    check(not S.loaded.AllExtensions_QoL, "an off module is not loaded at all")
    eq(S.cvars.GamePadEnable, "1", "so the gamepad setting is untouched")
    AE:Open()
    local w = window()
    eq(w.frame:GetScale(), 1.2, "saved size")
    eq(w.active, "qol", "opens on the module used last")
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
    rowByLabel(page, "Show loot competition in the Group Finder").switch:Click()
    check(not badge(rows[1]):IsShown(), "everything off: hidden at once")
    check(not rowByLabel(page, "Armor icon next to the leader").switch:IsEnabled(), "what is indented under it is greyed out")
    eq(rowByLabel(page, "Armor icon next to the leader").switch:GetChecked(), true, "and keeps its own state")
    LFGBrowseSearchEntryTooltip:Show()
    S.Update(0.3)
    check(not AllExtensionsGroupLootBox:IsShown(), "everything off: no box")
    S.Fire("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
    S.Update(0.3)
    check(not badge(rows[1]):IsShown(), "off: events and the timer no longer reach it")
    rowByLabel(page, "Show loot competition in the Group Finder").switch:Click()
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
    S.Install("AllExtensions_TestKit_Other")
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
        bad("a need of three parts", function() m:Feature({ id = "six", label = "Six", needs = "other/a/b" }) end)
        bad("a need in another integration with a bad id", function() m:Feature({ id = "six", label = "Six", needs = "Other/a" }) end)
        bad("a need in another integration without a feature id", function() m:Feature({ id = "six", label = "Six", needs = "other/" }) end)
        bad("a bad id", function() m:Feature({ id = "Bad Id", label = "X" }) end)
        bad("no label", function() m:Feature({ id = "four" }) end)
        bad("a base feature that starts off", function() m:Feature({ id = "five", base = true, default = false }) end)
        bad("a job that does not exist", function() m:Job("nonsense") end)
        bad("a command of two kinds", function() m:Command({ name = "x", run = function() end, feature = "one" }) end)
        bad("a command for a feature without a switch", function() m:Command({ name = "x", feature = "base" }) end)
        bad("a method that does not exist", function() return m.Frobnicate end)
        bad("a field set on the object", function() m.foo = 1 end)
        local function action(extra)
            local spec = { label = "A", run = function() end }
            for key, value in pairs(extra) do spec[key] = value end
            return function() m:Action(spec) end
        end
        local function image(extra)
            local spec = { file = "Art\\a.tga", width = 64, height = 32 }
            for key, value in pairs(extra) do spec[key] = value end
            return function() m:Feature({ id = "img", label = "Img", image = spec }) end
        end
        bad("an action's command that is no text", action({ command = 5 }))
        bad("an image that is no table", function() m:Feature({ id = "img", label = "Img", image = "a.tga" }) end)
        bad("an image with an unknown field", image({ alpha = 1 }))
        bad("an image without a file", image({ file = false }))
        bad("an image file with a bar", image({ file = "Art|a.tga" }))
        bad("an image file with a colon", image({ file = "C:\\a.tga" }))
        bad("an image without a width", image({ width = false }))
        bad("an image width that is text", image({ width = "64" }))
        bad("an image width of 15", image({ width = 15 }))
        bad("an image width of 513", image({ width = 513 }))
        bad("an image height of 15", image({ height = 15 }))
        bad("an image height that is not whole", image({ height = 20.5 }))
        local function pair(extra)
            local spec = { on = "Art\\on.tga", off = "Art\\off.tga", width = 64, height = 32 }
            for key, value in pairs(extra or {}) do spec[key] = value end
            return spec
        end
        bad("an image pair without 'off'", function()
            m:Feature({ id = "img", label = "Img", image = { on = "Art\\on.tga", width = 64, height = 32 } })
        end)
        bad("an image pair without 'on'", function()
            m:Feature({ id = "img", label = "Img", image = { off = "Art\\off.tga", width = 64, height = 32 } })
        end)
        bad("an image pair with a file", function() m:Feature({ id = "img", label = "Img", image = pair({ file = "Art\\a.tga" }) }) end)
        bad("an image pair with a bar in 'on'", function() m:Feature({ id = "img", label = "Img", image = pair({ on = "Art|on.tga" }) }) end)
        bad("an image pair without a width", function() m:Feature({ id = "img", label = "Img", image = pair({ width = false }) }) end)
        bad("an image pair on a base feature", function() m:Feature({ id = "img", base = true, image = pair() }) end)
        bad("an image pair on a setting", function()
            m:Setting({ id = "x", label = "X", kind = "number", min = 1, max = 2, default = 1, image = pair() })
        end)
        bad("an image pair on an action", function() m:Action({ label = "A", image = pair(), run = function() end }) end)
        bad("a break with a title", function() m:Break("Reset") end)
        m:Setting({ id = "size", kind = "choice", label = "Size", options = { "Small", "Large" }, default = "Small" })
        m:Setting({ id = "count", kind = "number", label = "Count", min = 1, max = 5, default = 3 })
    end
    TestKitOther = function(i)
        bad("an integration naming itself", function() i:Feature({ id = "self", label = "Self", needs = "other/a" }) end)
        bad("an image pair, from API 2", function()
            i:Feature({ id = "img", label = "Img", image = { on = "on.tga", off = "off.tga", width = 64, height = 32 } })
        end)
    end
    S.meta.AllExtensions_TestKit_Other = { ["X-AllExtensions-API"] = "2" }
    TestSecond = function(m)
        bad("a need in another integration, from API 1", function() m:Feature({ id = "x", label = "X", needs = "other/a" }) end)
        bad("a job the TOC does not name", function() m:Job("route") end)
        bad("an integration's call in a module", function() AllExtensions:Integration("AllExtensions_TestSecond") end)
        bad("another addon's name", function() AllExtensions:Module("AllExtensions_TestKit") end)
        local picture = { file = "a.tga", width = 64, height = 32 }
        bad("a command on an action, from API 1", function() m:Action({ label = "A", command = "x", run = function() end }) end)
        bad("an image on a feature, from API 1", function() m:Feature({ id = "img", label = "Img", image = picture }) end)
        bad("an image on a setting, from API 1", function()
            m:Setting({ id = "x", label = "X", kind = "number", min = 1, max = 2, default = 1, image = picture })
        end)
        bad("an image on an action, from API 1", function() m:Action({ label = "A", image = picture, run = function() end }) end)
        bad("a break, from API 1", function() m:Break() end)
    end
    local AE = start({ Other = "2.0" })
    local n = 0
    for what, problem in pairs(problems) do
        n = n + 1
        check(problem ~= "accepted", what .. " is refused")
    end
    eq(n, 54, "every bad declaration was tried")
    for _, what in ipairs({ "a need of three parts", "a need in another integration with a bad id",
        "a need in another integration without a feature id" }) do
        has(problems[what], "which is no feature id and no '<integration id>/<feature id>'", what .. ": the error names both forms")
    end
    has(problems["a need of three parts"], "feature 'six' needs 'other/a/b'", "the error names the feature and the text")
    has(problems["an integration naming itself"], "an integration names its own features by the plain feature id", "an integration naming itself")
    has(problems["a need in another integration, from API 1"], "feature 'x': a need in another integration needs X-AllExtensions-API: 2",
        "a need in another integration from API 1")
    for _, what in ipairs({ "a command on an action, from API 1", "an image on a feature, from API 1",
        "an image on a setting, from API 1", "an image on an action, from API 1" }) do
        has(problems[what], "needs X-AllExtensions-API: 2", what .. ": the error names the API")
    end
    has(problems["a break, from API 1"], "a break needs X-AllExtensions-API: 3", "a break from API 1")
    has(problems["a break with a title"], "Break() takes no arguments", "a break with a title")
    has(problems["an action's command that is no text"], "'command' must be text", "a command that is no text")
    has(problems["an image that is no table"], "'image' must be a table", "an image that is no table")
    has(problems["an image with an unknown field"], "image has no field 'alpha'", "an image's unknown field is named")
    has(problems["an image file with a bar"], "'file' must be text without | and :", "a file with a bar")
    has(problems["an image width of 513"], "'width' must be a whole number from 16 to 512", "a width out of range")
    has(problems["an image pair without 'off'"], "the image needs 'off' when 'on' is set", "a pair without 'off'")
    has(problems["an image pair without 'on'"], "the image needs 'on' when 'off' is set", "a pair without 'on'")
    has(problems["an image pair with a file"], "use either 'file' or both 'on' and 'off' in the image", "a pair with a file")
    has(problems["an image pair with a bar in 'on'"], "the image's 'on' must be text without | and :", "a pair's file with a bar")
    has(problems["an image pair without a width"], "'width' must be a whole number from 16 to 512", "a pair without a width")
    for _, what in ipairs({ "an image pair on a base feature", "an image pair on a setting", "an image pair on an action" }) do
        has(problems[what], "an image's 'on' and 'off' are for a feature with a switch", what)
    end
    has(problems["an image pair, from API 2"], "feature 'img': an image's 'on' and 'off' need X-AllExtensions-API: 3",
        "a pair from API 2")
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

-- The box of a section stands at least 8 below the lowest part of its heading (text and
-- switch), and a heading is farther from the box above it than from its own.
local function checkHeadings(page, what)
    local boxes = {}
    for _, m in ipairs(page.marks) do boxes[#boxes + 1] = m.box end
    local heads = {}
    for _, f in ipairs({ page.scroll.child:GetChildren() }) do
        if f.title then heads[#heads + 1] = f end
    end
    table.sort(heads, function(a, b) return a:GetTop() > b:GetTop() end)
    for i, head in ipairs(heads) do
        local lowest = head.title:GetBottom()
        for _, part in ipairs({ head:GetChildren() }) do
            if part:IsShown() and part:GetObjectType() == "Button" and part ~= head.hit then
                lowest = math.min(lowest, part:GetBottom())
            end
        end
        local own
        for _, box in ipairs(boxes) do
            if box:GetTop() <= head:GetBottom() + 1 and (not own or box:GetTop() > own:GetTop()) then own = box end
        end
        if own then
            check(lowest - own:GetTop() >= 8, what .. ": the box starts 8 below the heading's lowest part: " .. (lowest - own:GetTop()))
            for _, above in ipairs(boxes) do
                if above:GetBottom() >= head:GetTop() and above:GetBottom() <= head:GetTop() + 40 and i > 1 then
                    check(above:GetBottom() - head:GetTop() > head:GetBottom() - own:GetTop(),
                        what .. ": more room above a heading than under it")
                end
            end
        end
    end
end

-- A section is one box; a hairline stands between two of its rows. A child's switch starts at
-- its master's label.
function Scenarios.sections()
    S.Install("AllExtensions_TestKit")
    TestKit = function(M)
        M:Setting({ id = "mode", kind = "choice", label = "Mode", default = "a",
            options = { { key = "a", label = "First" }, { key = "b", label = "Second" } } })
        M:Feature({
            id = "parent", label = "Parent",
            settings = { { id = "amount", kind = "number", label = "Amount", min = 0, max = 1, step = 0.25, default = 0.5 } },
            notes = { "About the parent." },
        })
        M:Feature({ id = "child", label = "Child", needs = "parent",
            desc = string.rep("A long line that needs more than one line of the row it stands in. ", 6) })
        M:Feature({ id = "grandchild", label = "Grandchild", needs = "child", default = false })
    end
    local AE = start()
    AE:Open("kit")
    local kit = window().pages.kit

    local function labelLeft(r, text)
        for _, region in ipairs({ r:GetRegions() }) do
            if region:GetObjectType() == "FontString" and region:GetText() == text then return region:GetLeft() end
        end
    end
    local function noteRow()
        for _, r in ipairs(kit.rows) do
            if r.spec.kind == "note" then return r end
        end
    end
    local function row(label) return rowByLabel(kit, label) end
    local parentLabel, childLabel = labelLeft(row("Parent"), "Parent"), labelLeft(row("Child"), "Child")
    eq(row("Child").switch:GetLeft(), parentLabel, "a child's switch starts at its master's label")
    eq(row("Grandchild").switch:GetLeft(), childLabel, "and one level deeper, at the label of its master")
    eq(labelLeft(row("Amount"), "Amount"), parentLabel, "a setting under the master starts at its text")
    eq(labelLeft(noteRow(), noteRow().spec.text), parentLabel, "so does a note")

    local function boxesOf(page)
        local list = {}
        for _, m in ipairs(page.marks) do list[#list + 1] = m end
        return list
    end
    local function checkPage(page, what, sections)
        local list = boxesOf(page)
        eq(#list, sections, what .. ": one box for each section")
        local inRows = {}
        for _, m in ipairs(list) do
            for _, p in ipairs(m.rows) do inRows[p.frame] = m end
        end
        for _, row in ipairs(page.rows) do
            local m = inRows[row]
            check(m ~= nil, what .. ": every row is in a box")
            if m then
                check(row:GetTop() <= m.box:GetTop() and row:GetBottom() >= m.box:GetBottom()
                    and row:GetLeft() >= m.box:GetLeft() and row:GetRight() <= m.box:GetRight(), what .. ": " .. tostring(row.spec.label) .. " is inside its box")
                for _, other in ipairs(list) do
                    if other ~= m then
                        check(row:GetBottom() >= other.box:GetTop() or row:GetTop() <= other.box:GetBottom(), what .. ": and outside the others")
                    end
                end
            end
        end
        for i, m in ipairs(list) do
            local n = #m.rows
            local rules = 0
            for _, rule in ipairs(m.rules) do
                if rule:IsShown() then
                    rules = rules + 1
                    local row = rule.row.frame
                    eq(rule:GetTop(), row:GetTop(), what .. ": a hairline is on the top of the row below it")
                    eq(rule:GetLeft(), row:GetLeft() + (row.switch and 58 or 8) + (row.spec.indent or 0) * 50, what .. ": it starts at that row's text")
                    check(rule:GetRight() < m.box:GetRight(), what .. ": and stops before the border")
                end
            end
            eq(rules, n - 1, what .. ": a hairline between two rows only")
            if list[i + 1] then check(list[i + 1].box:GetTop() < m.box:GetBottom(), what .. ": boxes do not overlap") end
        end
        for _, f in ipairs({ page.scroll.child:GetChildren() }) do
            if f.title and f:IsShown() then
                for _, m in ipairs(list) do
                    check(f:GetBottom() >= m.box:GetTop() or f:GetTop() <= m.box:GetBottom(), what .. ": a heading is outside the boxes")
                end
            end
        end
    end
    checkPage(kit, "kit page", 1)
    checkHeadings(kit, "kit page")
    local settings = openPage("settings")
    checkPage(settings, "Settings page", 3)
    checkHeadings(settings, "Settings page")

    local list = boxesOf(kit)
    local childRow = rowByLabel(kit, "Child")
    local height = list[1].box:GetHeight()
    local childH = childRow:GetHeight()
    check(childH > 38, "the Child row wraps")
    childRow.spec.desc = "Short."
    kit:Refresh()
    eq(list[1].box:GetHeight(), height - (childH - childRow:GetHeight()), "the box follows a row that got shorter")
    checkPage(kit, "kit page after the refresh", 1)

    eq(list[1].box:GetAlpha(), 1, "the box is at full strength")
    row("Parent").switch:Click()
    eq(list[1].box:GetAlpha(), 1, "a master that is off does not fade the box: only its children are off")
    row("Parent").switch:Click()
    noErrors("sections")
end

-- A row without a switch starts its text where a switch of its level would start.
function Scenarios.row_text_start()
    S.Install("AllExtensions_TestKit")
    TestKit = function(M)
        M:Setting({ id = "mode", kind = "choice", label = "Mode", default = "a",
            options = { { key = "a", label = "First" }, { key = "b", label = "Second" } } })
        M:Setting({ id = "cut", kind = "number", label = "Cut", min = 0, max = 10, step = 1, default = 5 })
        M:Action({ label = "Press me", button = "Go", run = function() end })
        M:Note("A paragraph without a control.")
        M:Feature({
            id = "parent", label = "Parent",
            settings = {
                { id = "amount", kind = "number", label = "Amount", min = 0, max = 1, step = 0.25, default = 0.5 },
                { id = "way", kind = "choice", label = "Way", options = { "Near", "Far" }, default = "Near" },
            },
            actions = { { label = "Parent action", run = function() end } },
            notes = { "About the parent." },
        })
        M:Feature({ id = "child", label = "Child", needs = "parent" })
    end
    local AE = start()
    AE:Open("kit")
    local page = window().pages.kit
    local function row(label) return rowByLabel(page, label) end
    local function textLeft(r, text)
        for _, region in ipairs({ r:GetRegions() }) do
            if region:GetObjectType() == "FontString" and region:GetText() == text then return region:GetLeft() end
        end
    end
    local function noteRow(text)
        for _, r in ipairs(page.rows) do
            if r.spec.text == text then return r end
        end
    end
    local function labelOf(label) return textLeft(row(label), label) end
    local switch = row("Parent"):GetLeft() + 8
    for _, label in ipairs({ "Mode", "Cut", "Press me" }) do
        eq(labelOf(label), row(label):GetLeft() + 8, label .. " at level 0 starts where a switch would")
    end
    local plain = noteRow("A paragraph without a control.")
    eq(textLeft(plain, plain.spec.text), plain:GetLeft() + 8, "a note at level 0 does too")
    eq(labelOf("Parent"), row("Parent"):GetLeft() + 58, "a switch row is where it was")
    eq(row("Parent").switch:GetLeft(), switch, "and its switch")
    for _, label in ipairs({ "Amount", "Way", "Parent action" }) do
        eq(labelOf(label), labelOf("Parent"), label .. " at level 1 starts at the label of its master")
    end
    local under = noteRow("About the parent.")
    eq(textLeft(under, under.spec.text), labelOf("Parent"), "so does a note under it")
    eq(row("Child").switch:GetLeft(), labelOf("Parent"), "and the switch of a child")
    for _, r in ipairs({ row("Cut"), row("Amount"), plain }) do
        local found
        for _, m in ipairs(page.marks) do
            for _, rule in ipairs(m.rules) do
                if rule:IsShown() and rule.row.frame == r then found = rule end
            end
        end
        check(found ~= nil, "a hairline above the row")
        if found then
            local text = r.spec.label and textLeft(r, r.spec.label) or textLeft(r, r.spec.text)
            eq(found:GetLeft(), text, "starts at the text of the row without a switch")
        end
    end
    noErrors("row text start")
end

-- A section whose rows are all turned off is fainter.
function Scenarios.sections_off()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    TestKit = function(M) M:Feature({ id = "own", label = "Own" }) end
    TestKitOther = function(I) I:Feature({ id = "inner", label = "Inner" }) end
    local AE = start({ Other = "2.0" })
    AE:Open("kit")
    local kit = window().pages.kit
    local list = {}
    for _, m in ipairs(kit.marks) do list[#list + 1] = m end
    eq(#list, 2, "a box for the module and one for the integration")
    checkHeadings(kit, "an integration page")
    eq(list[1].box:GetAlpha(), 1, "both on: full strength")
    eq(list[2].box:GetAlpha(), 1, "and the integration too")
    kit.sections.other:Click()
    list = {}
    for _, m in ipairs(window().pages.kit.marks) do list[#list + 1] = m end
    check(list[2].box:GetAlpha() < 1, "the integration is off: its box is fainter")
    eq(list[1].box:GetAlpha(), 1, "the module's box is not")
    noErrors("sections off")
end

-- A break puts the rows after it into a box of their own, under the same heading. A master
-- and what stands under it stay in one box.
function Scenarios.blocks()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    TestKit = function(M)
        M:Break() -- no row above it
        M:Feature({ id = "parent", label = "Parent" })
        M:Break()
        M:Feature({ id = "kid", label = "Kid", needs = "parent" }) -- stands under Parent, above the break
        M:Feature({ id = "quiet", base = true }) -- has no row
        M:Break() -- the second break in a row
        M:Feature({ id = "second", label = "Second" })
        M:Note("About the second.")
        M:Break()
        M:Action({ label = "Choices", button = "Reset", run = function() end })
        M:Break() -- no row after it
    end
    TestKitOther = function(I)
        I:Feature({ id = "first", label = "First" })
        I:Break()
        I:Feature({ id = "last", label = "Last" })
    end
    local AE = start({ Other = "2.0" })
    AE:Open("kit")
    local function boxes()
        local list = {}
        for _, m in ipairs(window().pages.kit.marks) do
            local names = {}
            for i, p in ipairs(m.rows) do names[i] = p.frame.spec.label or p.frame.spec.text end
            list[#list + 1] = { box = m.box, rows = table.concat(names, ", ") }
        end
        return list
    end
    local function rowsOf(list)
        local texts = {}
        for i, b in ipairs(list) do texts[i] = b.rows end
        return table.concat(texts, " | ")
    end
    local function gap(list, i) return list[i].box:GetBottom() - list[i + 1].box:GetTop() end

    local page = window().pages.kit
    local list = boxes()
    eq(rowsOf(list), "Parent, Kid | Second, About the second. | Choices | First | Last",
        "a box for each block: a break with no row above or after it, or after another break, adds none")
    local heads = 0
    for _, f in ipairs({ page.scroll.child:GetChildren() }) do
        if f.title and f:IsShown() then heads = heads + 1 end
    end
    eq(heads, 2, "a block has no heading")
    eq(gap(list, 1), 8, "two blocks of the module's section are 8 apart")
    eq(gap(list, 2), 8, "the next two as well")
    eq(gap(list, 4), 8, "and so are an integration's")
    check(gap(list, 3) > 8 + 8, "a section is farther from the one above it")
    for i, b in ipairs(list) do
        eq(b.box:GetLeft(), list[1].box:GetLeft(), "box " .. i .. " starts at the same place")
        eq(b.box:GetWidth(), list[1].box:GetWidth(), "and is as wide")
    end
    checkHeadings(page, "a page with blocks")

    -- folding and switching off work as for a section with one box
    local height = list[1].box:GetHeight()
    rowByLabel(page, "Parent").foldButton:Click()
    list = boxes()
    eq(rowsOf(list), "Parent | Second, About the second. | Choices | First | Last", "a folded master keeps its block")
    check(list[1].box:GetHeight() < height, "which gets shorter")
    eq(gap(list, 1), 8, "and the block under it follows")
    for _, f in ipairs({ page.scroll.child:GetChildren() }) do
        if f.hit then f.hit:Click() end
    end
    eq(rowsOf(boxes()), "Parent | Second, About the second. | Choices", "a folded section hides all its blocks")
    for _, f in ipairs({ page.scroll.child:GetChildren() }) do
        if f.hit then f.hit:Click() end
    end
    page.sections.other:Click()
    list = boxes()
    check(list[4].box:GetAlpha() < 1 and list[5].box:GetAlpha() < 1, "an integration that is off: both its blocks are fainter")
    eq(list[3].box:GetAlpha(), 1, "the module's are not")
    noErrors("blocks")
end

-- Folding: an integration's section and a master row hide and show their rows.
function Scenarios.folding()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    TestKit = function(M)
        M:Feature({ id = "parent", label = "Parent" })
        M:Feature({ id = "kid", label = "Kid", needs = "parent" })
        M:Feature({ id = "grand", label = "Grand", needs = "kid" })
        M:Feature({ id = "last", label = "Last" })
        M:Command({ name = "ping", summary = "Say hello", run = function() end })
    end
    TestKitOther = function(I)
        I:Feature({ id = "first", label = "First" })
        I:Feature({ id = "second", label = "Second", needs = "first" })
    end
    local AE = start({ Other = "2.0" })
    AE:Open("kit")
    local page = window().pages.kit
    local function row(label) return rowByLabel(window().pages.kit, label) end

    -- the commands on the card: folded until the player opens them
    local function onCard(text) return textsIn(window().pages.kit.card):find(text, 1, true) ~= nil end
    local commands, cardHeight = page.commands, page.card.y
    check(onCard("USEFUL COMMANDS") and not onCard("/ae kit ping") and not onCard("Say hello"),
        "the card names its useful commands and hides them at first")
    check(commands.chevron:GetRotation() > 0, "the chevron points right")
    check(commands.hit:GetLeft() <= commands.title:GetLeft() and commands.hit:GetRight() >= commands.chevron:GetRight(),
        "a click on the caption or on the chevron reaches the same control")
    commands.hit:Click()
    check(onCard("/ae kit ping") and onCard("Say hello"), "a click shows them")
    eq(commands.chevron:GetRotation(), 0, "the chevron points down")
    check(page.card.y > cardHeight, "and the card grows")
    eq(AllExtensionsDB.ui.folded["kit:commands"], false, "the state is saved")
    AE.modules.kit.version = (AE.modules.kit.version or 0) + 1
    AE:Open("kit")
    page = window().pages.kit
    check(onCard("/ae kit ping"), "a new page starts with them shown")
    page.commands.hit:Click()
    check(not onCard("/ae kit ping"), "a second click hides them")
    eq(page.card.y, cardHeight, "and the card is as long as before")
    eq(AllExtensionsDB.ui.folded, nil, "and nothing is left in the saved state")

    local function headings()
        local list = {}
        for _, f in ipairs({ window().pages.kit.scroll.child:GetChildren() }) do
            if f.title then list[#list + 1] = f end
        end
        return list
    end
    local own, other = headings()[1], headings()[2]
    check(own.hit == nil and own.chevron == nil, "a module's own section has no chevron")
    check(other.hit ~= nil and other.chevron ~= nil, "an integration's section has one")
    check(row("Parent").foldButton ~= nil and row("Kid").foldButton ~= nil, "a row with children has a chevron")
    check(row("Grand").foldButton == nil and row("Last").foldButton == nil and row("First").foldButton ~= nil
        and row("Second").foldButton == nil, "a row without children has none")
    check(other.hit:GetLeft() <= other.title:GetLeft() and other.hit:GetRight() >= other.chevron:GetRight(),
        "a click on the heading text or on the chevron reaches the same control")
    eq(other.chevron:GetRotation(), 0, "the chevron points down while the rows are shown")
    check(row("Parent").foldButton:GetWidth() >= 20, "the click area of a master's chevron is 20 wide")
    local height = page.scroll.child:GetHeight()

    -- the integration's section
    other.hit:Click()
    check(not row("First"):IsShown() and not row("Second"):IsShown(), "a folded section hides its rows")
    eq(#page.marks, 1, "and its box is gone")
    check(page.scroll.child:GetHeight() < height, "the scroll range follows")
    check(other.chevron:GetRotation() > 0, "the chevron points right")
    eq(AllExtensionsDB.ui.folded["kit+other"], true, "the state is saved")
    page.sections.other:Click()
    eq(AE.modules.kit.integrationById.other.state, "off", "the switch of a folded section still works")
    window().pages.kit.sections.other:Click()
    eq(AE.modules.kit.integrationById.other.state, "active", "and turns it on again")
    check(not row("First"):IsShown(), "the section stays folded")
    other = headings()[2]

    -- a master
    local lastTop = row("Last"):GetTop()
    row("Parent").foldButton:Click()
    check(not row("Kid"):IsShown() and not row("Grand"):IsShown(), "a folded master hides the rows at every level under it")
    check(row("Parent"):IsShown() and row("Last"):IsShown(), "and nothing else")
    check(row("Last"):GetTop() > lastTop, "the rows below move up")
    eq(AllExtensionsDB.ui.folded["kit/parent"], true, "the state is saved")
    local on = AllExtensionsDB.modules.kit.features.parent
    row("Parent"):Click()
    check(AllExtensionsDB.modules.kit.features.parent ~= on, "a click on the row still turns the switch")
    check(not row("Kid"):IsShown(), "and does not fold or unfold")
    row("Parent"):Click()

    -- a master inside a folded section keeps its own state
    row("First").foldButton:Click()
    check(not row("Second"):IsShown(), "the master in the section is folded")
    eq(AllExtensionsDB.ui.folded["kit+other"], true, "the section is still folded")
    other.hit:Click()
    check(row("First"):IsShown() and not row("Second"):IsShown(), "the section is open again: the master is still folded")

    -- applied when the page is built again
    local module = AE.modules.kit
    module.version = (module.version or 0) + 1
    AE:Open("kit")
    local again = headings()[2]
    check(row("Kid") and not row("Kid"):IsShown() and not row("Second"):IsShown(), "a new page starts with the saved state")
    eq(again.chevron:GetRotation(), 0, "its section is open")
    row("Parent").foldButton:Click()
    row("First").foldButton:Click()
    check(row("Kid"):IsShown() and row("Grand"):IsShown() and row("Second"):IsShown(), "everything open again")
    eq(AllExtensionsDB.ui.folded, nil, "and nothing is left in the saved state")
    openPage("settings")
    for _, f in ipairs({ window().pages.settings.scroll.child:GetChildren() }) do
        check(f.hit == nil, "no chevron on a heading of the Settings page")
    end
    noErrors("folding")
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
        M:Feature({ id = "plain", label = "Plain", tip = "Only a tip.", default = false })
        M:Feature({ id = "bare", label = "Bare", default = false })
        M:Command({ name = "lamp", feature = "lamp", on = { "lit" }, off = { "out" } })
        M:Command({ name = "lantern", feature = "lamp" })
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
    eq(window().active, "kit", "and opens the module named")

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
    eq(lamp.running, true, "its own word for on, without the module")

    -- the command on the feature's row
    eq(lamp.command.text, "/ae kit lamp", "the feature keeps the typed form of its first command")
    local page = openPage("kit")
    local lampRow = rowByLabel(page, "Lamp")
    eq(lampRow.spec.command, "/ae kit lamp", "its row names the first, not the second")
    for what, widget in pairs({ row = lampRow, switch = lampRow.switch }) do
        local text, owned = hover(widget)
        check(owned, "the " .. what .. " shows a tooltip without a tip")
        eq(text, "Lamp\nCommand | /ae kit lamp", "its " .. what .. " shows the title and the command only")
    end
    local plainRow, bareRow = rowByLabel(page, "Plain"), rowByLabel(page, "Bare")
    local text, owned = hover(plainRow)
    eq(text, "Plain\nOnly a tip.", "a feature without a command shows no command line")
    check(owned, "in a tooltip")
    text, owned = hover(bareRow.switch)
    check(not owned, "a feature with no tip and no command has no tooltip")
    eq(text, "", "and nothing is shown")

    -- the same name in two modules, and in a module and the window
    ran = {}
    eq(AE:Command("both"), false, "a command two modules have needs its module")
    eq(#ran, 0, "and runs neither without")
    AE:Command("kit both")
    AE:Command("second both")
    eq(table.concat(ran, ", "), "kit both, second both", "with the module, each runs its own")
    ran = {}
    AllExtensionsDB.window.scale = 1.2
    AE:Command("reset")
    eq(AllExtensionsDB.window.scale, nil, "/ae reset is the window's command")
    eq(#ran, 0, "not the module's")
    AE:Command("kit reset")
    eq(ran[1], "kit reset", "/ae kit reset is the module's")

    -- modules, and what is not understood
    AE:Command("second")
    eq(window().active, "second", "/ae second opens the module")
    eq(AE:Command("kit settings"), true, "/ae kit settings")
    eq(window().active, "kit", "opens the module")
    local function listed() return textsIn(window().pages.kit.card):find("/ae kit ping", 1, true) ~= nil end
    check(not listed(), "with its useful commands folded")
    eq(AE:Command("kit nonsense"), false, "a word that is no command of the open module")
    check(listed(), "shows the module's useful commands without a click")
    eq(AllExtensionsDB.ui.folded, nil, "and does not save that")
    openPage("second")
    openPage("kit")
    check(not listed(), "they are folded again after the page was left")
    eq(AE:Command("lamp banana"), false, "a command without its module, with a word it does not know")
    check(listed(), "shows them too")
    window().pages.kit.commands.hit:Click()
    check(not listed(), "a click folds them")
    eq(AllExtensionsDB.ui.folded, nil, "and saves nothing, as folded is the default")
    AE:Command("kit nonsense")
    AE:Command("")
    AE:Command("kit")
    check(not listed(), "they are folded again after the window was closed")
    eq(AE:Command("second nonsense"), false, "a module with a word that is no command of it")
    eq(window().active, "second", "opens the module")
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

-- The button beside a useful command: it creates a macro of the command, and once there is
-- one it puts that macro on the cursor.
function Scenarios.command_macros()
    local CREATE, PICK_UP = "Create macro", "Macro"
    S.Install("AllExtensions_TestKit")
    TestKit = function(M)
        M:Command({ name = "ping", summary = "Say hello", run = function() end })
        M:Command({ name = "a command with a long name", summary = "Go far", run = function() end })
        M:Command({ name = "quiet", run = function() end })
        M:Command({ name = "привет мир", summary = "Greet", run = function() end })
    end
    local AE = start()
    AE:Open("kit")
    local page = window().pages.kit
    local card = page.card
    eq(#card.macros, 3, "each listed command has a button")
    local ping, long = card.macros[1], card.macros[2]
    local function word(button) return button.label:GetText() end
    local function lastError() return UIErrorsFrame.messages[#UIErrorsFrame.messages] end
    -- The player's macros changed outside the window: the game tells with this event.
    local function macrosChanged() S.Fire("UPDATE_MACROS") end
    local function inside(button, what)
        local text = button:GetParent():GetRegions()
        check(text:GetRight() <= button:GetLeft(), what .. ": the button stands right of the command")
        check(button:GetRight() <= card:GetLeft() + card.width - AE.Pages.PAD + 0.5, what .. ": inside the card")
    end
    check(not ping:IsVisible(), "hidden while the list is folded")
    page.commands.hit:Click()
    check(ping:IsVisible() and long:IsVisible(), "and shown with it")
    eq((ping:GetParent():GetRegions()):GetText(), "/ae kit ping", "the button stands on its command's line")
    local settings = openPage("settings")
    has(textsIn(settings.card), "/ae minimap", "the Settings card lists commands")
    eq(settings.card.macros, nil, "without buttons")
    openPage("kit")

    -- no macro yet: the button creates one and leaves the cursor alone
    eq(word(ping), CREATE, "without a macro the button offers to create one")
    inside(ping, "create")
    has(hover(ping), "Save this command", "its tooltip says so")
    ping:GetScript("OnDragStart")(ping)
    eq(GetNumMacros(), 0, "a drag creates nothing")
    hover(ping)
    GameTooltip:SetOwner(ping, "ANCHOR_RIGHT")
    ping:Click()
    local account, character = GetNumMacros()
    eq(account, 1, "a click makes the macro")
    eq(character, 0, "in the account's list")
    local name, icon, body = GetMacroInfo(1)
    eq(name, "kit ping", "named after the command")
    eq(body, "/ae kit ping", "with the command as its text")
    eq(icon, 134400, "and the game's question mark as its icon")
    eq(S.cursor, nil, "nothing is on the cursor")
    eq(word(ping), PICK_UP, "the button now offers the macro")
    has(GameTooltip:Lines(), "Add to an action bar", "and a tooltip that was open follows")
    GameTooltip:Hide()
    inside(ping, "pick up")
    eq(word(long), CREATE, "the other command's button is as it was")

    -- the macro is there: a click or a drag puts it on the cursor, under any name
    has(hover(ping), "Add to an action bar", "its tooltip says what it is for")
    ping:Click()
    eq(GetNumMacros(), 1, "a second click makes no second macro")
    eq(S.cursor, S.macros.account[1], "and puts the macro on the cursor")
    S.cursor = nil
    S.macros.account[1].name = "Hello"
    ping:GetScript("OnDragStart")(ping)
    eq(S.cursor, S.macros.account[1], "a drag does the same, whatever the macro's name")

    -- the macro is deleted in the game's Macros window: back to the first state
    S.cursor = nil
    S.macros.account = {}
    macrosChanged()
    eq(word(ping), CREATE, "without its macro the button offers to create one again")

    -- a macro of the player's own with the command, in the character's list
    S.macros.character[1] = { name = "Mine", icon = 1, body = "/ae kit ping\n" }
    macrosChanged()
    eq(word(ping), PICK_UP, "the player's own macro of the command counts")
    ping:Click()
    eq(S.cursor, S.macros.character[1], "and is the one picked up")
    eq(GetNumMacros(), 0, "none is made")
    S.cursor = nil
    S.macros.character = {}
    macrosChanged()

    -- a long name is cut, and the list is in name order
    CreateMacro("aaa", 1, "/dance")
    CreateMacro("zzz", 1, "/dance")
    long:Click()
    eq(GetNumMacros(), 3, "a macro for the second command")
    eq(S.macros.account[2].name, "kit a command wi", "its name holds 16 letters")
    eq(S.macros.account[2].body, "/ae kit a command with a long name", "its text is the whole command")
    long:Click()
    eq(S.cursor, S.macros.account[2], "picked up where the game sorted it")
    inside(long, "a long command")

    -- combat: nothing is made or picked up
    S.cursor = nil
    S.combat = true
    ping:Click()
    eq(GetNumMacros(), 3, "in combat no macro is made")
    eq(lastError(), "Can't create macros in combat.", "the player is told why")
    long:Click()
    eq(S.cursor, nil, "and none picked up")
    eq(lastError(), "Can't pick up macros in combat.", "the player is told why")
    S.combat = false

    -- the account's list is full: the character's list
    S.macros.account = {}
    for i = 1, Constants.MacroConsts.MAX_ACCOUNT_MACROS do
        S.macros.account[i] = { name = "m" .. i, icon = 1, body = "/dance" }
    end
    macrosChanged()
    ping:Click()
    account, character = GetNumMacros()
    eq(account, 120, "a full account list stays as it is")
    eq(character, 1, "the macro goes to the character's list")
    eq(word(ping), PICK_UP, "and the button offers it")

    -- both lists are full
    S.macros.character = {}
    for i = 1, Constants.MacroConsts.MAX_CHARACTER_MACROS do
        S.macros.character[i] = { name = "c" .. i, icon = 1, body = "/dance" }
    end
    macrosChanged()
    local told = #UIErrorsFrame.messages
    ping:Click()
    eq(#UIErrorsFrame.messages, told + 1, "with both lists full: one message")
    eq(lastError(), "Both macro lists are full.", "says why")
    S.macros.character[3].body = " /ae kit ping "
    macrosChanged()
    ping:Click()
    eq(S.cursor, S.macros.character[3], "full lists still give a macro that is there")
    eq(#UIErrorsFrame.messages, told + 1, "without a message")
    noErrors("macros")

    -- the game refuses: an error for the error handler, a message for the player
    S.cursor = nil
    S.macros.account, S.macros.character = {}, {}
    macrosChanged()
    local create, pickUp = CreateMacro, PickupMacro
    CreateMacro = function() error("no") end
    ping:Click()
    CreateMacro = create
    eq(lastError(), "Can't create the macro.", "a refusal to create is told")
    eq(#S.errors, 1, "and its error goes to the error handler")
    ping:Click()
    PickupMacro = function() error("no") end
    ping:Click()
    PickupMacro = pickUp
    eq(lastError(), "Can't pick up the macro.", "a refusal to pick up is told")
    eq(#S.errors, 2, "and its error goes to the error handler")

    -- a name in another alphabet is cut between letters
    eq(AE.modules.kit.commandList[1].macro, "kit ping", "a short name is the command without /ae")
    eq(AE.modules.kit.commandList[3].macro, "kit привет", "a name of 16 bytes at most, no letter cut in two")
    eq(#AE.modules.kit.commandList[3].macro, 16, "that is 16 bytes")
end

-- An action names a command of its module; the command may be declared after it.
function Scenarios.action_commands()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    local function run() end
    TestKit = function(M)
        M:Action({ label = "Plain action", button = "Go", command = "ping", run = run })
        M:Action({ label = "Alias action", button = "Go", command = "Say Hello", run = run })
        M:Action({ label = "Lost action", button = "Go", command = "nobody", run = run })
        M:Feature({
            id = "host", label = "Host",
            actions = { { label = "Inner action", button = "Go", command = "later", run = run } },
        })
        M:Command({ name = "ping", alias = { "say hello" }, run = run })
        M:Command({ name = "later", needs = "host", run = run })
    end
    TestKitOther = function(I)
        I:Action({ label = "Other action", button = "Go", command = "ping", run = run })
    end
    local AE = start({ Other = "2.0" })
    AE:Open("kit")
    local page = window().pages.kit
    for _, label in ipairs({ "Plain action", "Alias action" }) do
        local row = rowByLabel(page, label)
        eq(hover(row), label .. "\nCommand | /ae kit ping", label .. ": its row shows the command")
        eq(hover(row.button), label .. "\nCommand | /ae kit ping", label .. ": and its button")
    end
    eq(hover(rowByLabel(page, "Inner action")), "Inner action\nCommand | /ae kit later", "an action of a feature")
    eq(hover(rowByLabel(page, "Other action")), "Other action\nCommand | /ae kit ping", "an action of an integration")
    local lost = rowByLabel(page, "Lost action")
    eq(lost.spec.command, nil, "an action that names no command of the module has none")
    local text, shown = hover(lost.button)
    check(not shown, "and no tooltip: " .. text)
    eq(#S.errors, 1, "one error was reported")
    has(S.errors[1], "action 'Lost action' names the command 'nobody'", "it names the action and the command")
end

-- A row's tooltip: the text, the image, the command, with one empty line between them.
function Scenarios.tooltip_images()
    S.Install("AllExtensions_TestKit")
    local function pic(file) return { file = file, width = 256, height = 128 } end
    local own = "|TInterface\\AddOns\\AllExtensions_TestKit\\Art\\shot.tga:128:256|t"
    TestKit = function(M)
        M:Feature({ id = "shot", label = "Shot", tip = "A tip.", image = pic("Art\\shot.tga"), default = false })
        M:Command({ name = "shot", feature = "shot" })
        M:Feature({ id = "only", label = "Only", image = pic("Art\\shot.tga") })
        M:Feature({ id = "whole", label = "Whole", image = pic("Interface\\Icons\\Whole.blp") })
        M:Feature({ id = "slash", label = "Slash", image = pic("INTERFACE/Icons/Slash.blp") })
        M:Setting({ id = "pic", kind = "number", label = "Picture", min = 1, max = 5, default = 1, image = pic("Art\\shot.tga") })
        M:Action({ label = "Snap", button = "Go", image = pic("Art\\shot.tga"), run = function() end })
    end
    local AE = start()
    AE:Open("kit")
    local page = window().pages.kit
    eq(hover(rowByLabel(page, "Shot")), "Shot\nA tip.\n \n" .. own .. "\n \nCommand | /ae kit shot", "text, image, command")
    eq(hover(rowByLabel(page, "Shot").switch), "Shot\nA tip.\n \n" .. own .. "\n \nCommand | /ae kit shot", "the same on the switch")
    eq(hover(rowByLabel(page, "Only")), "Only\n" .. own, "an image alone: no empty line")
    eq(hover(rowByLabel(page, "Whole")), "Whole\n|TInterface\\Icons\\Whole.blp:128:256|t", "a path in Interface\\ is used as it is")
    eq(hover(rowByLabel(page, "Slash")), "Slash\n|TINTERFACE/Icons/Slash.blp:128:256|t", "also with a slash, in any case")
    eq(hover(rowByLabel(page, "Picture")), "Picture\n" .. own, "a setting's image")
    eq(hover(rowByLabel(page, "Snap")), "Snap\n" .. own, "an action's image")
    eq(hover(rowByLabel(page, "Snap").button), "Snap\n" .. own, "also on its button")
    noErrors("tooltip images")
end

-- A switch's image pair: the tooltip shows the picture of the switch's position under a
-- caption, and an open tooltip follows the switch.
function Scenarios.tooltip_image_pairs()
    S.Install("AllExtensions_TestKit")
    local function pair(on, off) return { on = on, off = off, width = 256, height = 128 } end
    local on = "While on\n|TInterface\\AddOns\\AllExtensions_TestKit\\Art\\on.tga:128:256|t"
    local off = "While off\n|TInterface\\Icons\\Off.blp:128:256|t"
    TestKit = function(M)
        M:Feature({ id = "pair", label = "Pair", tip = "A tip.", image = pair("Art\\on.tga", "Interface\\Icons\\Off.blp"), default = false })
        M:Command({ name = "pair", feature = "pair" })
        M:Feature({ id = "bare", label = "Bare", image = pair("Art\\on.tga", "Interface\\Icons\\Off.blp") })
        M:Feature({ id = "plain", label = "Plain", default = false })
    end
    local AE = start()
    AE:Open("kit")
    local page = window().pages.kit
    local row, bare = rowByLabel(page, "Pair"), rowByLabel(page, "Bare")
    eq(hover(row), "Pair\nA tip.\n \n" .. off .. "\n \nCommand | /ae kit pair", "off: text, caption, the off image, command")
    eq(hover(row.switch), "Pair\nA tip.\n \n" .. off .. "\n \nCommand | /ae kit pair", "the same on the switch")
    eq(hover(bare), "Bare\n" .. on, "a pair alone, on by default: the on image, no empty line")

    -- the tooltip is open on the row: a click on the row flips the picture in place
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    row:GetScript("OnEnter")(row)
    row:Click()
    eq(row.spec.get(), true, "a click on the row turns the feature on")
    eq(GameTooltip:Lines(), "Pair\nA tip.\n \n" .. on .. "\n \nCommand | /ae kit pair", "the open tooltip shows the on image")
    check(GameTooltip:IsOwned(row), "at the same row")
    row:GetScript("OnLeave")(row)

    -- opened from the switch, and flipped by the command
    row.switch:GetScript("OnEnter")(row.switch)
    row.switch:Click()
    eq(GameTooltip:Lines(), "Pair\nA tip.\n \n" .. off .. "\n \nCommand | /ae kit pair", "from the switch: back to the off image")
    eq(AE:Command("kit pair"), true, "the command flips the switch")
    eq(GameTooltip:Lines(), "Pair\nA tip.\n \n" .. on .. "\n \nCommand | /ae kit pair", "and the open tooltip follows")
    row:GetScript("OnLeave")(row)
    eq(hover(row), "Pair\nA tip.\n \n" .. on .. "\n \nCommand | /ae kit pair", "a new hover shows the on image")

    -- a row without a tooltip stays without one when the page is drawn again
    local plain = rowByLabel(page, "Plain")
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    plain:GetScript("OnEnter")(plain)
    plain:Click()
    check(GameTooltip:IsOwned(UIParent) and GameTooltip:NumLines() == 0, "a row without a tooltip opens none when it is clicked")
    noErrors("tooltip image pairs")
end

--@do-not-package@
-- /ae tooltip demo: a demo image in the tooltip of each row of the Settings page.
function Scenarios.tooltip_demo()
    start()
    local function image(file, width, height)
        return ("|TInterface\\AddOns\\AllExtensions\\Assets\\do-not-package\\%s:%d:%d|t"):format(file, height, width)
    end
    SlashCmdList.ALLEXTENSIONS("tooltip demo")
    local w = window()
    check(w.frame:IsShown() and w.active == "settings", "/ae tooltip demo opens Settings")
    local page = w.pages.settings
    local size, minimap = rowByLabel(page, "Size"), rowByLabel(page, "Show minimap button")
    local bare = rowByLabel(page, "Hide modules for unloaded addons")
    eq(hover(size), "Size\n" .. size.spec.tip .. "\n \n" .. image("tip-256", 256, 128), "text and image")
    eq(hover(rowByLabel(page, "Position and size")),
        "Position and size\n" .. image("tip-128", 128, 64) .. "\n \nCommand | /ae reset", "image and command")
    eq(hover(minimap), "Show minimap button\n" .. minimap.spec.tip .. "\n \n" .. image("tip-512", 512, 256)
        .. "\n \nCommand | /ae minimap", "text, image and command")
    eq(hover(bare), "Hide modules for unloaded addons\nWhile off\n" .. image("tip-off-256.png", 256, 128),
        "a pair alone, from PNG files: the off image")
    eq(hover(bare.switch), "Hide modules for unloaded addons\nWhile off\n" .. image("tip-off-256.png", 256, 128), "the same on its switch")
    bare.switch:Click()
    eq(hover(bare), "Hide modules for unloaded addons\nWhile on\n" .. image("tip-on-256.png", 256, 128), "the switch on: the on image")
    bare.switch:Click()
    has(textsIn(page), "/ae tooltip demo", "the Settings card lists the command")
    SlashCmdList.ALLEXTENSIONS("tooltip demo")
    eq(hover(size), "Size\n" .. size.spec.tip, "a second call takes the images away")
    local _, shown = hover(bare)
    eq(shown, false, "and a row without a tooltip has none again")
    noErrors("tooltip demo")
end
--@end-do-not-package@

-- A need on a feature of another integration ("other/source"): the integration loads after the
-- module, the order of on and off, the line and the tooltip, a circle, and a feature that is not declared.
function Scenarios.needs_across_integrations()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    local log = {}
    local function note(text) return function() log[#log + 1] = text end end
    TestKit = function(M)
        M:Feature({ id = "needy", label = "Needy", tip = "A tip.", needs = "other/source", on = note("needy on"), off = note("needy off") })
        M:Command({ name = "needy", feature = "needy" })
        M:Feature({ id = "alone", label = "Alone", needs = "other/source" })
        M:Feature({ id = "parent", label = "Parent" })
        M:Feature({ id = "child", label = "Child", tip = "Child tip.", needs = "parent" })
        M:Feature({ id = "circle-a", label = "Circle A", needs = "other/circle-b" })
        M:Feature({ id = "ghost", label = "Ghost", needs = "other/nothing" })
    end
    TestKitOther = function(I)
        I:Feature({ id = "source", label = "Source", on = note("source on"), off = note("source off") })
        I:Feature({ id = "after-module", label = "After module", needs = "parent" })
        I:Feature({ id = "circle-b", label = "Circle B", needs = "circle-a" })
    end
    local AE = start({ Other = "2.0" })
    local kit = AE.modules.kit
    local other = kit.integrationById.other
    eq(other.state, "active", "the integration loaded after the module")
    eq(table.concat(log, ", "), "source on, needy on", "the needed feature goes on first, although its folder came later")
    eq(kit.featureById.needy.running, true, "the module's feature runs")
    eq(kit.featureById["circle-a"].running or other.featureById["circle-b"].running, false, "a circle: neither runs")
    eq(kit.featureById.ghost.running, false, "a need that is not declared: it does not run")
    eq(#S.errors, 1, "one error was reported")
    eq(S.errors[1], "AllExtensions (kit): feature 'ghost' needs 'other/nothing', which other does not declare", "it names the feature and the need")

    AE:Open("kit")
    local page = window().pages.kit
    local needed = "Needs | \"Source\" in Other Addon" -- the addon's name, without the author of the heading
    eq(hover(rowByLabel(page, "Needy")), "Needy\nA tip.\n \n" .. needed .. "\nCommand | /ae kit needy", "text, a space line, the need, the command")
    eq(hover(rowByLabel(page, "Needy").switch), "Needy\nA tip.\n \n" .. needed .. "\nCommand | /ae kit needy", "the same on the switch")
    eq(hover(rowByLabel(page, "Alone")), "Alone\n" .. needed, "a need alone: title and the need")
    eq(hover(rowByLabel(page, "Child")), "Child\nChild tip.", "a need in its own section is shown by the indent, not a line")
    eq(rowByLabel(page, "Needy").spec.desc(), nil, "a met need says nothing under the label")

    local row = rowByLabel(page, "Needy")
    rowByLabel(page, "Source").switch:Click()
    eq(table.concat(log, ", "), "source on, needy on, needy off, source off", "the feature that needs goes off first")
    row:Refresh()
    check(not row.switch:IsEnabled(), "its switch is greyed out")
    eq(row.spec.desc(), "Needs \"Source\" in Other Addon.", "and its line says what it needs")
    rowByLabel(page, "Source").switch:Click()
    eq(table.concat(log, ", "), "source on, needy on, needy off, source off, source on, needy on", "on again: the needed feature first")
    row:Refresh()
    check(row.switch:IsEnabled(), "its switch is usable again")

    -- an integration's feature that needs one of its module's
    local after = rowByLabel(page, "After module")
    eq(hover(after), "After module\nNeeds | \"Parent\" in " .. kit.label, "its tooltip has the need too")
    rowByLabel(page, "Parent").switch:Click()
    eq(after.spec.desc(), "Needs \"Parent\" in " .. kit.label .. ".", "the line under it is the same as before")
    rowByLabel(page, "Parent").switch:Click()

    -- the whole integration off
    AE.Units.SetEnabled(other, false)
    eq(kit.featureById.needy.running, false, "the integration off: the feature that needs its feature stops")
    eq(table.concat(log, ", ", 7), "needy off, source off", "in that order")
    AE.Units.SetEnabled(other, true)
    eq(kit.featureById.needy.running, true, "and runs again with it")
    eq(#S.errors, 1, "the missing feature was reported once, not again")
end

-- The integration is installed and its addon is not (it never loads), or it does not exist.
function Scenarios.needs_across_integrations_absent()
    S.Install("AllExtensions_TestKit")
    S.Install("AllExtensions_TestKit_Other")
    TestKit = function(M)
        M:Feature({ id = "waits", label = "Waits", needs = "other/source" })
        M:Feature({ id = "lost", label = "Lost", needs = "gone/source" })
    end
    TestKitOther = function(I)
        I:Feature({ id = "source", label = "Source" })
    end
    local AE = start()
    local kit = AE.modules.kit
    eq(kit.integrationById.other.state, "missing", "the integration's addon is not installed")
    eq(kit.featureById.waits.running, false, "a feature that needs it does not run")
    eq(kit.featureById.lost.running, false, "nor one that needs an integration that does not exist")
    AE:Open("kit")
    local page = window().pages.kit
    eq(rowByLabel(page, "Waits").spec.desc(), "Needs the Other Addon integration.", "the line names the integration")
    eq(rowByLabel(page, "Lost").spec.desc(), "Needs an integration that isn't installed.", "the line for an integration that is not there")
    eq(hover(rowByLabel(page, "Lost")), "Lost\nNeeds | an integration that isn't installed", "the tooltip has it too")
    local row = rowByLabel(page, "Lost")
    row:Refresh()
    check(not row.switch:IsEnabled(), "the switch is greyed out")
    noErrors("needs across integrations, absent")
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
    eq(#AE.order, 5, "one sidebar entry for the module, not two")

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

-- A module needs IconTexture; the question mark stands in for a refused one.
function Scenarios.module_icon_rule()
    S.Install("AllExtensions_TestIconless")
    S.Install("AllExtensions_TestNewer")
    S.Install("AllExtensions_TestSecond")
    local called = {}
    TestIconless = function() called.iconless = true end
    local AE = start()
    local iconless = AE.modules.iconless
    eq(iconless.state, "error", "a module without IconTexture is refused")
    eq(iconless.error, "The TOC needs IconTexture.", "with exactly this text")
    check(not S.loaded.AllExtensions_TestIconless and not called.iconless, "and does not run")
    eq(AE.ModuleIcon(iconless), "Interface\\Icons\\INV_Misc_QuestionMark", "it gets the question mark icon")
    eq(AE.modules.newer.state, "outdated", "a module for a newer API without the line still needs an update")
    eq(AE.modules.second.state, "active", "a module with the line runs")
    eq(AE.ModuleIcon(AE.modules.second), "Interface\\Icons\\INV_Misc_Note_01", "and shows its own icon")
    AE:Open("iconless")
    eq(#window().pages.iconless.rows, 0, "its page has a notice instead of options")
    noErrors("module icon rule")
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
    eq(AE.Meta("AllExtensions_TestKit_Other", "IconTexture"), nil, "its TOC has no IconTexture, which an integration may do")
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
    eq(table.concat(drawn, " | "), "Track only step quests 0 | Show guide panels 0 | Missing and unavailable quests 1 | "
        .. "Quests not needed 1 | Mark quests needed later 0 | Hide the guide's map pins and lines when you hide it 0 | "
        .. "Quest choices 0", "the module's own section")
    -- The reset covers the tracker and the panels: it is the last row, in a block of its own.
    local blockOf = {}
    for _, m in ipairs(page.marks) do
        for _, p in ipairs(m.rows) do blockOf[p.frame.spec.label or p.frame] = m end
    end
    eq(#blockOf["Quest choices"].rows, 1, "the reset row stands alone in its block")
    eq(#blockOf["Track only step quests"].rows, 6, "the six feature rows share one")
    eq(blockOf["Hide the guide's map pins and lines when you hide it"], blockOf["Track only step quests"],
        "from the first to the last")
    check(page.sections.questie ~= nil and page.sections.almanac ~= nil, "its integrations have their sections")
    eq(mod.integrationById.questie.state, "missing", "the one for Questie waits for Questie")
    eq(mod.integrationById.almanac.label, "Almanac · Oldkisik", "each named after its addon and author")
    exercise(page, "rxp")

    -- the tracker follows the guide's steps
    S.quests = { { questID = 1, title = "Step quest" }, { questID = 2, title = "Other quest" } }
    RXP.RXPFrame.activeSteps = { { elements = { { tag = "turnin", questId = 1 } } } }
    local focus = rowByLabel(page, "Track only step quests")
    local focusTip = hover(focus)
    has(focusTip, "\nCommand | /ae rxp focus", "its tooltip shows the command")
    has(focusTip, "\n \nCommand", "after an empty line")
    eq(focusTip:gsub("\nCommand | [^\n]*", ""):find("/ae", 1, true), nil, "and the rest of it names no command")
    local choices = rowByLabel(page, "Quest choices")
    eq(hover(choices), "Quest choices\nCommand | /ae rxp reset", "the reset row shows its command")
    eq(hover(choices.button), "Quest choices\nCommand | /ae rxp reset", "and so does its button")
    eq(rxpFeatures()["step-quests"], false, "all quests mode to begin with")
    focus.switch:Click()
    check(S.watched[1] and not S.watched[2], "step quests mode: only the step's quest is tracked")
    focus.switch:Click()
    check(S.watched[1] and S.watched[2], "all quests mode: everything is tracked again")
    C_QuestLog.RemoveQuestWatch(2) -- untracked by hand
    focus.switch:Click()
    focus.switch:Click()
    check(S.watched[1] and not S.watched[2], "a quest you untracked in all quests mode stays untracked")
    rowByLabel(page, "Quest choices").button:Click()
    check(S.watched[2], "Reset forgets that")

    -- commands
    local feat = mod.featureById["step-quests"]
    SlashCmdList.ALLEXTENSIONS("rxp focus")
    eq(rxpFeatures()["step-quests"], true, "/ae rxp focus switches to step quests")
    eq(focus.switch:GetChecked(), true, "and the page's switch follows")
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
    eq(focus.switch:GetChecked(), false, "and the page's switch follows")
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
    eq(window().active, "rxp", "/rxpfocus settings opens the module")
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

-- Hiding RestedXP Guides. Its own toggle hides the frames, leaves the pins on the map and
-- keeps isHidden as it was. The feature finishes the hide; /ae rxp guide shows or hides.
function Scenarios.rxp_guide_hide()
    fakeRXP()
    local profile = RXP.settings.profile
    profile.showEnabled, profile.numMapPins, profile.hideMiniMapPins = true, 5, false
    RXP.isHidden = false
    local toggles, drawn, later, step, extra = 0, nil, 0, nil, nil
    RXP.settings.ToggleActive = function()
        toggles = toggles + 1
        profile.showEnabled = not profile.showEnabled
        RXP.RXPFrame:SetShown(profile.showEnabled)
    end
    -- As RXP's map.lua: a rebuild draws nothing for an empty guide; without the flag it only
    -- asks for a rebuild later.
    RXP.UpdateMap = function(reset)
        if reset then drawn = RXP.currentGuide.empty and "nothing" or "pins" else later = later + 1 end
    end
    RXP.GetGuideProgress = function() return 3, "step id" end
    RXP.SetStep = function(n, n2) step, extra = n, n2 end
    local AE = start({ RXPGuides = "v4.11.40" })
    local mod = AE.modules.rxp
    S.Advance(30)
    eq(mod.commandList[2][1], "/ae rxp guide", "the card lists the command")
    eq(mod.commandList[2][2], "Show or hide RestedXP Guides", "with what it does")
    eq(drawn, nil, "shown at login: the map is left alone")

    SlashCmdList.ALLEXTENSIONS("rxp guide")
    eq(profile.showEnabled, false, "/ae rxp guide hides RestedXP Guides")
    eq(RXP.isHidden, true, "isHidden follows at once")
    eq(drawn, "nothing", "and the map is drawn again without pins and lines")
    eq(RXP.currentGuide.empty, nil, "the guide is as it was after that")
    eq(profile.numMapPins, 5, "and so are your pin settings")
    eq(profile.hideMiniMapPins, false, "both of them")
    drawn = nil
    RXP.UpdateMap(true)
    eq(drawn, "nothing", "a rebuild by RXP while hidden draws nothing either")
    RXP.UpdateMap()
    eq(later, 1, "a rebuild asked for later is passed on")
    SlashCmdList.ALLEXTENSIONS("rxp guide hide")
    eq(toggles, 1, "/ae rxp guide hide while hidden does nothing")

    SlashCmdList.ALLEXTENSIONS("rxp guide show")
    eq(profile.showEnabled, true, "/ae rxp guide show shows it")
    eq(RXP.isHidden, false, "isHidden follows")
    eq(step, 3, "the current step is set again")
    eq(extra, nil, "by its number alone")
    eq(later, 2, "and the map is asked to draw")
    RXP.UpdateMap(true)
    eq(drawn, "pins", "with its pins")
    SlashCmdList.ALLEXTENSIONS("rxp guide on")
    eq(toggles, 2, "/ae rxp guide on while shown does nothing")

    -- RXP's own toggle: its minimap button, /rxp hide, its settings
    RXP.settings.ToggleActive()
    eq(RXP.isHidden, true, "RXP's own hide: isHidden follows")
    eq(drawn, "nothing", "and the pins go")
    profile.hideGuideWindow, step = true, nil
    RXP.settings.ToggleActive()
    eq(RXP.isHidden, true, "shown with \"Hide Window\" on: isHidden stays, as RXP has it")
    eq(step, nil, "and the step is left alone")
    profile.hideGuideWindow = nil
    RXP.settings.ToggleActive()

    -- the switch
    AE:Open("rxp")
    local row = rowByLabel(window().pages.rxp, "Hide the guide's map pins and lines when you hide it")
    eq(row.switch:GetChecked(), true, "the feature starts on")
    row.switch:Click()
    eq(drawn, "pins", "turned off while hidden: RXP draws its pins again")
    drawn = nil
    RXP.settings.ToggleActive()
    RXP.settings.ToggleActive()
    eq(drawn, nil, "off: RXP's own toggle leaves the map alone")
    eq(profile.showEnabled, false, "hidden again")
    row.switch:Click()
    eq(drawn, "nothing", "turned on while hidden: the pins go")
    AE.Units.SetEnabled(mod, false)
    eq(drawn, "pins", "module off: the pins are back")
    eq(AE:Command("rxp guide"), false, "and the command is gone")
    eq(profile.showEnabled, false, "RXP stays as it was")
    noErrors("rxp guide hide")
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
    local AE = start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPMissing
    check(not (panel and panel:IsShown()), "no missing quests when the step picks up and turns in 583"
        .. (panel and panel:IsShown() and (" (" .. tostring(panel.tab.text:GetText()) .. ")") or ""))

    -- Control: a step that only turns in 583, without picking it up, lists all three: 583 as
    -- missing, and the two that wait for it as unavailable.
    table.remove(step.elements, 1)
    S.Fire("QUEST_REMOVED", 1)
    S.Advance(5)
    panel = _G.AllExtensionsRXPMissing
    check(panel and panel:IsShown(), "missing quest shown when 583 is neither in the log nor picked up here")
    eq(panel and panel.tab.text:GetText(), "Missing quest", "583 itself: you can pick it up now")
    local waiting = _G.AllExtensionsRXPUnavailable
    eq(waiting and waiting:IsShown() and waiting.tab.text:GetText(), "Unavailable quests (2)", "both follow-ups wait for 583")

    -- One switch turns both panels on and off.
    AE:Open("rxp")
    local page = window().pages.rxp
    check(not hasRow(page, "Missing quests") and not hasRow(page, "Unavailable quests"), "no switch per panel")
    local row = rowByLabel(page, "Missing and unavailable quests")
    row.switch:Click()
    check(not panel:IsShown() and not waiting:IsShown(), "switch off: both panels hidden")
    row.switch:Click()
    check(panel:IsShown() and waiting:IsShown(), "switch on: both panels back")
    eq(waiting.tab.text:GetText(), "Unavailable quests (2)", "with their rows")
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
    has(text, "Needs level 37", "and the level it needs")
    check(not text:find("Pick up", 1, true), "and no action: there is nothing to do until then")

    --@do-not-package@
    -- The demo shows the same row (the guide has no 3-quest chain for its other row).
    SlashCmdList.ALLEXTENSIONS("rxp demo on")
    eq(panel.tab.text:GetText(), "Unavailable quest - demo", "/ae rxp demo shows the level row")
    has(panel.rows[1].text:GetText() or "", "Needs level 37", "with the level it needs")
    check(not missing:IsShown(), "and nothing in Missing quests")
    SlashCmdList.ALLEXTENSIONS("rxp demo off")
    eq(panel.tab.text:GetText(), "Unavailable quest", "demo off: the real row again")
    --@end-do-not-package@

    -- One switch for this panel and Missing quests: off hides the panel and doesn't move the
    -- row to Missing quests.
    AE:Open("rxp")
    local page = window().pages.rxp
    local row = rowByLabel(page, "Missing and unavailable quests")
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
    has(text, "Needs level 38", "with the level it needs")
    SlashCmdList.ALLEXTENSIONS("rxp demo off")
    noErrors("demo level row from the next guide")
end
--@end-do-not-package@

-- A shown row of a guide panel whose text has `part`, and that text.
local function panelRow(panel, part)
    for _, row in ipairs(panel.rows) do
        local text = row.entry and row.text:GetText() or ""
        if text:find(part, 1, true) then return row, text end
    end
    error("no panel row with " .. part, 2)
end

-- Unavailable quests: quests you can't pick up yet for another reason than your own level. An
-- earlier chain quest comes first (the row names it and where to pick it up), that chain quest
-- needs a level, or another quest locked the quest out. The quest IDs are made up.
function Scenarios.rxp_unavailable_chain()
    fakeRXP()
    fakeQuestie({
        [9301] = { name = "First Link", startedBy = { { 234 } }, xp = 10 },
        [9302] = { name = "Second Link", preQuestSingle = { 9301 }, startedBy = { { 234 } }, xp = 20 },
        [9303] = { name = "Third Link", preQuestSingle = { 9302 } },
        [9304] = { name = "Last Link", preQuestSingle = { 9303 }, xp = 40 },
        [9309] = { name = "Before Either Way", xp = 15 },
        [9310] = { name = "Either Way", preQuestSingle = { 9309 }, exclusiveTo = { 9311 }, xp = 25 },
        [9311] = { name = "The Other Way" },
        [9321] = { name = "Too Early", requiredLevel = 40 },
        [9322] = { name = "After Too Early", preQuestSingle = { 9321 } },
        [9330] = { name = "Right Here", startedBy = { { 234 } } },
    }, { [234] = { name = "Gryan Stoutmantle", friendlyToFaction = "AH", spawns = { [40] = { { 56.3, 47.5 } } } } })
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 9301 or id == 9309 or id == 9311 end
    RXP.RXPFrame.activeSteps = { { elements = {
        { tag = "turnin", questId = 9304 }, { tag = "turnin", questId = 9310 }, { tag = "turnin", questId = 9322 },
    } } }
    RXP.currentGuide.steps = RXP.RXPFrame.activeSteps
    S.level = 36
    start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local missing, panel = _G.AllExtensionsRXPMissing, _G.AllExtensionsRXPUnavailable
    check(not (missing and missing:IsShown()), "nothing in Missing quests: none of them can be picked up now")
    eq(panel and panel:IsShown() and panel.tab.text:GetText(), "Unavailable quests (3)", "all three are unavailable")

    local row, text = panelRow(panel, "Last Link")
    has(text, "2 quests behind", "a chain row says how many quests come first")
    has(text, "\nPick up: Second Link - ", "and the line under it names the chain quest to pick up")
    has(text, "Gryan Stoutmantle", "and where")
    local tip = hover(row)
    has(tip, "Last Link | 40 XP", "its tooltip starts with the quest and its XP")
    has(tip, "\nLast quest in the chain\n", "says that the chain ends with it")
    has(tip, "\nChain: 10 / 70+ XP | 60+ XP available\n", "and sums the chain's XP: done, all, still to do;"
        .. " a plus where a quest has no XP")
    has(tip, "\nClick: route to it\nRight-click: open quest details", "its mouse hints")
    check(not tip:find("Circle", 1, true), "which leave the circle to the circle's own tooltip")
    check(not tip:find("Lose", 1, true), "and nothing counts a loss")

    row, text = panelRow(panel, "After Too Early")
    has(text, "1 quest behind", "a chain whose first quest needs a level")
    has(text, "Needs level 40|r for Too Early", "names the level and that quest")
    has(hover(row), "\nChain:\n", "a chain without any XP has a plain title")

    row, text = panelRow(panel, "Either Way")
    has(text, "can't pick up", "a quest another quest locked out is unavailable too")
    has(text, "The Other Way", "and its row names that quest")
    tip = hover(row)
    has(tip, "\nChain: 15 / 15 XP | 0 XP available\n", "its XP is not counted as available")
    has(tip, "can't pick up|r | \n", "and its line in the chain shows none")

    --@do-not-package@
    -- The demo has a row for each panel: a quest with nothing before it, and a chain.
    RXP.currentGuide.steps = { { elements = {
        { tag = "accept", questId = 9330 }, { tag = "turnin", questId = 9304 },
    } } }
    SlashCmdList.ALLEXTENSIONS("rxp demo on")
    eq(missing.tab.text:GetText(), "Missing quest - demo", "/ae rxp demo shows a missing row")
    row, text = panelRow(missing, "Right Here")
    has(text, "\nPick up: ", "with where to pick it up")
    eq(panel.tab.text:GetText(), "Unavailable quest - demo", "and a chain row in Unavailable quests")
    has(select(2, panelRow(panel, "Last Link")), "3 quests behind", "as if the chain was never started")
    SlashCmdList.ALLEXTENSIONS("rxp demo off")
    eq(panel.tab.text:GetText(), "Unavailable quests (3)", "demo off: the real rows again")
    --@end-do-not-package@
    noErrors("unavailable quests, chain")
end

-- Missing quests: the note under the title of a row's tooltip, for a quest no later step needs.
-- It says where the quest stands in its chain: in none, at its end, or before quests the
-- guide leaves out. A quest a later step builds on has a section instead of a note. Without
-- quest data there is no note: a later step's quest may come after this one unseen.
-- The quest IDs are made up.
function Scenarios.rxp_missing_tooltip_note()
    fakeRXP()
    local step = { elements = {
        { tag = "turnin", questId = 9340 }, { tag = "turnin", questId = 9341 }, { tag = "turnin", questId = 9343 },
        { tag = "turnin", questId = 9346 },
    } }
    RXP.RXPFrame.activeSteps = { step }
    RXP.currentGuide.steps = { step, { elements = { { tag = "accept", questId = 9344 } } } }
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 9345 end
    start({ RXPGuides = "v4.11.40" })
    S.Advance(8)
    local panel = _G.AllExtensionsRXPMissing
    eq(panel and panel:IsShown() and panel.tab.text:GetText(), "Missing quests (4)", "four quests to pick up")
    local function tipOf(id)
        for _, row in ipairs(panel.rows) do
            if row.entry and row.entry.id == id then return hover(row) end
        end
        error("no panel row for quest " .. id, 2)
    end
    local NONE, LAST, OPEN = "\nNot part of a chain\n", "\nLast quest in the chain\n", "\nNo later steps continue the chain\n"
    local function noNote(tip)
        return not (tip:find(NONE, 1, true) or tip:find(LAST, 1, true) or tip:find(OPEN, 1, true))
    end
    check(noNote(tipOf(9343)), "without quest data: no note, a later step's quest may come after this one")

    fakeQuestie({
        [9340] = { name = "On Its Own", startedBy = { { 234 } } },
        [9341] = { name = "Has More", startedBy = { { 234 } } },
        [9342] = { name = "The Rest", preQuestSingle = { 9341 } },
        [9343] = { name = "Goes On", startedBy = { { 234 } } },
        [9344] = { name = "Next Part", preQuestSingle = { 9343 } },
        [9345] = { name = "Done Before" },
        [9346] = { name = "Tail End", preQuestSingle = { 9345 }, startedBy = { { 234 } } },
    }, { [234] = { name = "Gryan Stoutmantle", friendlyToFaction = "AH", spawns = { [40] = { { 56.3, 47.5 } } } } })
    -- The quest data is there, the quests after each quest are not read yet.
    check(noNote(tipOf(9340)), "nothing known before or after the quest yet: no note")
    has(tipOf(9346), "Tail End | " .. OPEN, "a quest before it is known: the guide goes no further with the chain")

    S.Advance(30) -- the quests after each quest are read
    local tip = tipOf(9340)
    has(tip, "On Its Own | " .. NONE, "a quest with nothing before or after it is in no chain")
    check(not tip:find("Chain:", 1, true), "and its tooltip has no chain section")

    tip = tipOf(9346)
    has(tip, "Tail End | " .. LAST, "a quest with quests before it and none after it ends its chain")
    has(tip, "\nChain:\n", "and the chain section follows")

    has(tipOf(9341), "Has More | " .. OPEN, "a quest with a quest after it that no step uses")

    tip = tipOf(9343)
    has(tip, "\nNeeded later:\n", "a quest a later step builds on has a section for it")
    has(tip, "Next Part", "with the later quest")
    has(tip, "Steps: 2", "and its step")
    check(noNote(tip), "and no note")
    noErrors("missing quests, tooltip note")
end

-- Quests not needed: the row's tooltip shows the quest's chain with its XP and the mouse hints.
function Scenarios.rxp_unneeded_tooltip()
    fakeRXP()
    RXP.currentGuide.steps = { { elements = {} }, { elements = { { tag = "accept", questId = 60 } } } }
    RXP.guides, RXP.FetchGuide, RXP.IsGuideActive = {}, function() end, function() return true end
    fakeQuestie({
        [9399] = { name = "Old Errand", xp = 500 },
        [9400] = { name = "Older Errand", preQuestSingle = { 9399 }, xp = 600 },
        [9401] = { name = "Oldest Errand", preQuestSingle = { 9400 }, xp = 700 },
    })
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 9399 end
    S.quests = { { questID = 9400, title = "Older Errand" } }
    start({ RXPGuides = "v4.11.40" })
    S.Advance(60) -- the guides ahead are read, and the quests after each quest
    local panel = _G.AllExtensionsRXPUnneeded
    eq(panel and panel:IsShown() and panel.tab.text:GetText(), "Quest not needed", "a quest no step needs is listed")
    local tip = hover(panel.rows[1])
    has(tip, "Older Errand | 600 XP\nNot in this guide\n", "its tooltip starts with the quest and why it is listed")
    has(tip, "\nChain: 500 / 1,800 XP | 1,300 XP available\n", "and sums the chain's XP: done, all, still to do")
    has(tip, "Oldest Errand | 700 XP", "the chain lists the quest after it")
    has(tip, "\nClick: abandon (asks first)\nRight-click: open quest details", "its mouse hints")
    check(not tip:find("Circle", 1, true), "which leave the circle to the circle's own tooltip")
    check(not tip:find("Lose", 1, true), "and nothing counts a loss")
    noErrors("quests not needed, tooltip")
end

-- Quests not needed: the note under the title of a row's tooltip, for a quest with nothing
-- left to do after it in its chain. It says where the quest stands in its chain: in none, at
-- its end, or before quests you completed or have in your quest log. A quest with a later
-- quest to do has no note: the chain section lists that quest. The quest IDs are made up.
function Scenarios.rxp_unneeded_tooltip_note()
    fakeRXP()
    RXP.currentGuide.steps = { { elements = {} }, { elements = { { tag = "accept", questId = 60 } } } }
    RXP.guides, RXP.FetchGuide, RXP.IsGuideActive = {}, function() end, function() return true end
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 9411 or id == 9414 end
    S.quests = {
        { questID = 9410, title = "On Its Own" }, { questID = 9412, title = "Tail End" },
        { questID = 9413, title = "Has More" }, { questID = 9415, title = "Goes On" },
    }
    start({ RXPGuides = "v4.11.40" })
    S.Advance(30)
    local panel = _G.AllExtensionsRXPUnneeded
    eq(panel and panel:IsShown() and panel.tab.text:GetText(), "Quests not needed (4)", "four quests no step needs")
    local function tipOf(id)
        for _, row in ipairs(panel.rows) do
            if row.entry and row.entry.id == id then return hover(row) end
        end
        error("no panel row for quest " .. id, 2)
    end
    has(tipOf(9412), "Tail End | \nNot in this guide\nThe rest of the chain is still loading. Hover again in a moment.\n",
        "without quest data the quests after it are not known yet")

    fakeQuestie({
        [9410] = { name = "On Its Own" },
        [9411] = { name = "Done Before" },
        [9412] = { name = "Tail End", preQuestSingle = { 9411 } },
        [9413] = { name = "Has More" },
        [9414] = { name = "Done After", preQuestSingle = { 9413 } },
        [9415] = { name = "Goes On" },
        [9416] = { name = "Next Part", preQuestSingle = { 9415 } },
    })
    S.Advance(30) -- the quests after each quest are read
    local NONE, LAST = "\nNot part of a chain\n", "\nLast quest in the chain\n"
    local REST = "\nRest of the chain is completed or in your quest log\n"
    local tip = tipOf(9410)
    has(tip, "On Its Own | \nNot in this guide" .. NONE, "a quest with nothing before or after it is in no chain")
    check(not tip:find("Chain:", 1, true), "and its tooltip has no chain section")

    tip = tipOf(9412)
    has(tip, "Tail End | \nNot in this guide" .. LAST, "a quest with quests before it and none after it ends its chain")
    has(tip, "\nChain:\n", "and the chain section follows")

    has(tipOf(9413), "Has More | \nNot in this guide" .. REST, "a quest whose later quest you completed")

    tip = tipOf(9415)
    check(not (tip:find(NONE, 1, true) or tip:find(LAST, 1, true) or tip:find(REST, 1, true)),
        "a quest with a later quest to do has no note")
    has(tip, "Next Part", "the chain section lists that quest")
    noErrors("quests not needed, tooltip note")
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
    local text = panel.rows[1].text:GetText() or ""
    eq(text:match("^[^\n]*"), "Far Away", "the row's first line is the quest alone")
    has(text, "\nPick up: ", "the line under it is the action")
    has(text, "Gryan Stoutmantle", "and says where to pick it up")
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
    rowByLabel(page, "Mark minimap icons").switch:Click()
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
    eq(shared.Chain.hint, "Middle-click: open in Almanac", "with the mouse hint for the rows' tooltips")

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
    rowByLabel(page, "Mark quests needed later", "almanac").switch:Click()
    check(not row.rxpAheadBadge:IsShown(), "marks off: the mark goes")
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Needed quest")
    GameTooltip:Show()
    check(not GameTooltip:Lines():find("step 2", 1, true), "and the tooltip line")
    rowByLabel(page, "Open quest chains").switch:Click()
    eq(shared.Chain, nil, "chains off: the module has nobody to open them")
    noErrors("rxp for Almanac")
end

-- Opening a chain from a Questie icon needs "Open quest chains" of the Almanac integration.
function Scenarios.rxp_questie_chains()
    fakeRXP()
    RXP.currentGuide.steps = { { elements = {} }, { elements = { { tag = "accept", questId = 60 } } } }
    RXP.guides, RXP.FetchGuide, RXP.IsGuideActive = {}, function() end, function() return true end
    local modules = fakeQuestie({ [60] = { name = "Needed quest", questLevel = 5 } })
    modules.QuestieTracker = { IsTrackedByQuestie = function() return false end, UntrackQuestId = function() end }
    modules.QuestieFramePool = { GetFrame = function() end }
    modules.HBDPins = { AddWorldMapIconMap = function() end, AddMinimapIconMap = function() end, activeMinimapPins = {} }
    modules.MapIconTooltip = { ShowOnTooltip = function() end }
    Questie = {}
    S.level = 30
    local AE = start({ RXPGuides = "v4.11.40", Questie = "12.12.0", Almanac = "1.0.1" })
    local rxp = AE.modules.rxp
    eq(rxp.integrationById.questie.state, "active", "the integration runs with Questie")
    eq(rxp.integrationById.almanac.state, "active", "and the one for Almanac with Almanac")
    S.Advance(60)
    local click = rxp.integrationById.questie.featureById["chain-click"]
    eq(click.running, true, "with both on, opening chains from icons runs")

    AE:Open("rxp")
    local page = window().pages.rxp
    local row = rowByLabel(page, "Open quest chains from quest icons")
    local tip = hover(row)
    eq(tip, "Open quest chains from quest icons\nIf Almanac has no chain for the quest, it searches by quest name.\n \nNeeds | \"Open quest chains\" in Almanac",
        "its tooltip has the need on a line of its own")
    eq(row.spec.desc(), "Opens a quest's chain in Almanac when you middle-click its icon.", "the line under it says what it does")

    rowByLabel(page, "Open quest chains").switch:Click()
    eq(click.running, false, "chains off: opening them from icons stops")
    row:Refresh()
    check(not row.switch:IsEnabled(), "its switch is greyed out")
    eq(row.spec.desc(), "Needs \"Open quest chains\" in Almanac.", "its line says what it needs")
    rowByLabel(page, "Open quest chains").switch:Click()
    eq(click.running, true, "chains on again: it runs again")
    noErrors("rxp chains from icons")
end

---------------------------------------------------------------------------------------------
-- The examples for authors (AllExtensions_Template): what the contract document points at has to work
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
    eq(hover(rowByLabel(page, "Show a note when you gain a level")),
        "Show a note when you gain a level\n|TInterface\\AddOns\\AllExtensions_Example\\Art\\level-note.tga:128:256|t",
        "the feature's row shows its image")
    eq(hover(rowByLabel(page, "Level note")), "Level note\nCommand | /ae example note", "the action's row shows its command")
    rowByLabel(page, "Wording").spec.set("short")
    rowByLabel(page, "Level note").button:Click()
    eq(messages[#messages], "Level 31. Guide: 20-22 Test Zone", "a setting changes the wording; the action shows it")
    rowByLabel(page, "Show guide name in the level note").switch:Click()
    eq(AE:Command("example note"), true, "the module's command")
    eq(messages[#messages], "Level 31", "the integration's feature off: its line is gone")
    rowByLabel(page, "Show a note when you gain a level").switch:Click()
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
    local planRow = rowByLabel(page, "Turn-in route")
    has(hover(planRow), "\n \nCommand | /ae qol turnins", "the row shows the command after its tip")
    has(hover(planRow.button), "\n \nCommand | /ae qol turnins", "and so does its button")
    planRow.button:Click()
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
    check(not hasRow(window().pages.qol, "Turn-in route"), "no button without it")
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
    rowByLabel(window().pages.qol, "Turn-in route").button:Click()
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

---------------------------------------------------------------------------------------------
-- No text is cut off. Every text is measured half again as wide as in the game: each one
-- has to wrap, and what holds it has to grow, so a text with a fixed width on one line fails.
---------------------------------------------------------------------------------------------

local WIDER = 1.5

local function edges(region)
    local left, bottom, w, h = S.Rect(region)
    return left, bottom, left + w, bottom + h
end

local function overlap(a, b)
    local al, ab, ar, at = edges(a)
    local bl, bb, br, bt = edges(b)
    return math.min(ar, br) - math.max(al, bl) > 0.5 and math.min(at, bt) - math.max(ab, bb) > 0.5
end

local function within(inner, outer)
    local il, ib, ir, it = edges(inner)
    local ol, ob, oright, ot = edges(outer)
    return il >= ol - 0.5 and ir <= oright + 0.5 and ib >= ob - 0.5 and it <= ot + 0.5
end

-- A button or a text box the player sees.
local function isControl(f)
    local kind = f:GetObjectType()
    if (kind ~= "Button" and kind ~= "EditBox") or f:GetAlpha() == 0 then return false end
    for _, region in ipairs({ f:GetRegions() }) do
        if region:IsShown() and region:GetDrawLayer() ~= "HIGHLIGHT" then return true end
    end
    return false
end

-- A frame that only draws a background: no text and no frames in it (the box of a section).
local function isDecoration(f)
    if f:GetObjectType() ~= "Frame" or #{ f:GetChildren() } > 0 then return false end
    for _, region in ipairs({ f:GetRegions() }) do
        if region:GetObjectType() == "FontString" then return false end
    end
    return true
end

-- What is wrong with the texts shown in frame and in the frames in it: a text cut off, out of
-- the frame that holds it, over another text or a control; a row over the next one in a
-- scroll area or a stack. skip: texts checked elsewhere.
local function textProblems(frame, skip)
    local problems, seen = {}, {}
    local function add(problem)
        if not seen[problem] then
            seen[problem] = true
            problems[#problems + 1] = problem
        end
    end
    local function name(region)
        if region:GetObjectType() == "FontString" then return ("%q"):format(region:GetText()) end
        local texts = {}
        for _, r in ipairs({ region:GetRegions() }) do
            if r:GetObjectType() == "FontString" and r:GetText() then texts[#texts + 1] = r:GetText() end
        end
        return "a " .. region:GetObjectType() .. (texts[1] and (" with " .. ("%q"):format(texts[1])) or "")
    end
    local function stacked(list, what)
        for i = 2, #list do
            local _, bottom = edges(list[i - 1])
            local _, _, _, top = edges(list[i])
            if top > bottom + 0.5 then add(name(list[i]) .. " runs into " .. name(list[i - 1]) .. " " .. what) end
        end
    end
    local function walk(f)
        local texts, controls, frames = {}, {}, {}
        for _, region in ipairs({ f:GetRegions() }) do
            if region:GetObjectType() == "FontString" and region:IsShown() and (region:GetText() or "") ~= "" and not skip[region] then
                texts[#texts + 1] = region
            end
        end
        for _, child in ipairs({ f:GetChildren() }) do
            if child:IsShown() and not isDecoration(child) then
                frames[#frames + 1] = child
                if isControl(child) then controls[#controls + 1] = child end
            end
        end
        for i, fs in ipairs(texts) do
            if fs:IsTruncated() then add(name(fs) .. " is cut off") end
            if not within(fs, f) then add(name(fs) .. " runs out of " .. name(f)) end
            for j = i + 1, #texts do
                if overlap(fs, texts[j]) then add(name(fs) .. " runs into " .. name(texts[j])) end
            end
            for _, c in ipairs(controls) do
                if overlap(fs, c) then add(name(fs) .. " runs into " .. name(c)) end
            end
        end
        local parent = f:GetParent()
        if parent and parent:GetObjectType() == "ScrollFrame" and parent:GetScrollChild() == f then
            table.sort(frames, function(a, b) return a:GetTop() > b:GetTop() end)
            stacked(frames, "in a scroll area")
            for _, child in ipairs(frames) do
                if not within(child, f) then add(name(child) .. " runs out of its scroll area") end
            end
        end
        if f.items then
            local list = {}
            for _, item in ipairs(f.items) do
                if item.region:IsShown() then list[#list + 1] = item.region end
            end
            stacked(list, "in a stack")
        end
        for _, child in ipairs(frames) do walk(child) end
    end
    if frame and frame:IsShown() then walk(frame) end
    return problems
end

-- The open dropdown menu, if one is open.
local function openMenu()
    for _, f in ipairs(S.frames) do
        if f:GetFrameStrata() == "FULLSCREEN_DIALOG" and f:GetFrameLevel() == 20 and f:IsShown() then return f end
    end
end

-- Checks both windows and an open menu as they are now.
local function textsFit(what)
    local skip, problems = {}, {}
    if browse().search then skip[browse().search.hint] = true end -- checked on its own
    for _, frame in pairs({ window().frame, browse().frame, openMenu() }) do
        for _, problem in ipairs(textProblems(frame, skip)) do problems[#problems + 1] = problem end
    end
    local side = core().UI.Sidebar.Peek()
    if side.fixed then
        local function inside(inner, outer)
            return inner:GetLeft() >= outer:GetLeft() and inner:GetRight() <= outer:GetRight()
                and inner:GetTop() <= outer:GetTop() and inner:GetBottom() >= outer:GetBottom()
        end
        if not inside(side.browse, side.fixed) then problems[#problems + 1] = "Browse modules leaves its panel" end
        if not inside(window().entries.settings, side.fixed) then problems[#problems + 1] = "Settings leaves its panel" end
        if side.bar:GetBottom() < side.fixed:GetTop() then problems[#problems + 1] = "the sidebar panels overlap" end
        if not inside(side.scroll, side.bar) then problems[#problems + 1] = "the module list leaves its panel" end
    end
    check(#problems == 0, what .. ": " .. table.concat(problems, "; ", 1, math.min(#problems, 6)))
end

-- Every module running that the tests can run, with forks, integrations, and every kind of row.
local function textsLogin()
    S.Measure = function(text, size) return S.GameWidth(text, size) * WIDER end
    for _, folder in ipairs({ "AllExtensions_TestKit", "AllExtensions_TestKit_Fork", "AllExtensions_TestKit_Other",
        "AllExtensions_TestKit_Other_Fork", "AllExtensions_TestSecond" }) do
        S.Install(folder)
    end
    TestKit = function(M)
        M:Setting({ id = "mode", kind = "choice", label = "Mode", desc = "How it works.", default = "a",
            options = { { key = "a", label = "First" }, { key = "b", label = "AllExtensions_TestKit_With_A_Long_Folder_Name" } } })
        M:Action({ label = "Press me", desc = "Runs the action.", button = "Go", run = function() end })
        M:Note("A paragraph without a control, long enough to need more than one line in the row it stands in.")
        M:Feature({
            id = "parent", label = "Parent", desc = "Has things under it.",
            settings = { { id = "amount", kind = "number", label = "Amount", min = 0, max = 1, step = 0.25, default = 0.5 } },
        })
        M:Feature({ id = "child", label = "Child", desc = "Stands under its parent.", needs = "parent" })
        M:Command({ name = "ping", summary = "Say hello", run = function() end })
    end
    fakeRXP()
    QuestieLoader = { ImportModule = function() return nil end }
    SlashCmdList.SHORTESTPATHFOREVER = function() end
    local AE = start({ RXPGuides = "v4.11.38", Almanac = "1.0.1", ShortestPathForever = "1.43.14", Questie = "12.12.0", Other = "2.0" })
    S.Advance(30)
    AE.Units.SetSource(AE.modules.kit, "AllExtensions_TestKit_Fork") -- the reload bar
    return AE
end

-- Every row of Browse modules and its details.
local function textsFitBrowse(what)
    for _, key in ipairs(browse().listed) do
        browse().rows[key]:Click()
        textsFit(what .. ", details of " .. key)
    end
end

function Scenarios.texts_fit()
    local AE = textsLogin()
    AE:Open()
    check(window().reloadBar:IsShown(), "the reload bar is shown")
    for _, mod in ipairs(AE.order) do
        local page = openPage(mod.id)
        textsFit("page " .. mod.id)
        if page.commands then
            page.commands.hit:Click()
            textsFit("page " .. mod.id .. ", with its commands")
            page.commands.hit:Click()
        end
    end
    openPage("settings")
    textsFit("page settings")

    -- sections and masters folded, then unfolded again
    local function foldAll(page)
        for _, f in ipairs({ page.scroll.child:GetChildren() }) do
            if f.hit and f.chevron:GetRotation() == 0 then f.hit:Click() end
        end
        for _, r in ipairs(page.rows) do
            if r.foldButton and r:IsShown() then r.foldButton:Click() end
        end
    end
    for _, mod in ipairs(AE.order) do
        local page = openPage(mod.id)
        if page.scroll then foldAll(page) end
        textsFit("page " .. mod.id .. ", folded")
        AllExtensionsDB.ui.folded = nil
        AE:RefreshUI()
    end

    AE.UI.Browse.Open()
    textsFit("Browse modules")
    textsFitBrowse("Browse modules")
    search("zzz")
    textsFit("Browse modules, no match")
    browse().search.clear:Click()
    AE.Catalog = testCatalog()
    AE:RefreshUI()
    textsFitBrowse("with the catalog")
    browse().statusDrop:Click()
    textsFit("with the Status dropdown open")
    browse().statusDrop:Click()
    local kit = rowByLabel(window().pages.kit, "Mode")
    kit.spec.set("b")
    AE:RefreshUI()
    textsFit("a dropdown showing a long folder name")
    kit.drop:Click()
    textsFit("and its menu")
    kit.drop:Click()

    -- the one text that cannot wrap fits the game's font with room to spare
    S.Measure = function(text, size) return S.GameWidth(text, size) * 1.1 end
    local hint = browse().search.hint
    for _, catalog in ipairs({ testCatalog(), false }) do
        AE.Catalog = catalog or nil
        AE:RefreshUI()
        check(not hint:IsTruncated(), "the search box's hint fits a tenth wider than the game's font, "
            .. (catalog and "with" or "without") .. " the Status dropdown")
    end
    -- no text of a row names the command the window shows for it
    local commands = 0
    local function Value(v)
        if type(v) == "function" then return v() end
        return v
    end
    local function pages()
        local list = { window().pages.settings }
        for _, mod in ipairs(AE.order) do list[#list + 1] = window().pages[mod.id] end
        return list
    end
    for _, page in ipairs(pages()) do
        for _, row in ipairs(page.rows) do
            local spec = row.spec
            if spec.command then
                commands = commands + 1
                local named
                for _, key in ipairs({ "label", "desc", "tip" }) do
                    local text = Value(spec[key])
                    if type(text) == "string" and text:find(spec.command, 1, true) then named = text end
                end
                check(named == nil, ("row %q: its texts do not name its own command %s"):format(spec.label, spec.command))
            end
        end
    end
    check(commands >= 5, "the guard saw rows with a command (" .. commands .. ")")
    noErrors("texts fit")
end

--@do-not-package@
function Scenarios.texts_fit_demo()
    local AE = textsLogin()
    SlashCmdList.ALLEXTENSIONS("sidebar demo on")
    textsFit("the sidebar demo")
    SlashCmdList.ALLEXTENSIONS("browse demo")
    textsFit("the Browse demo")
    textsFitBrowse("the Browse demo")
    noErrors("texts fit, demo")
end
--@end-do-not-package@
