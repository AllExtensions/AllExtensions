-- The sidebar: a column at the left of the window with an entry for each module and, fixed at
-- the bottom, in a panel of their own, Browse modules and Settings. An entry opens its page
-- (UI\MainFrame.lua); Browse modules opens a window of its own (UI\Browse.lua). The module
-- entries scroll when they do not fit.

local _, AE = ...
local T, W, Pages = AE.Theme, AE.Widgets, AE.Pages
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack
local UI = AE.UI

local Sidebar = {}
UI.Sidebar = Sidebar

local ENTRY_H, ENTRY_GAP = 30, 2
local ENTRY_W = S.sidebarW - 22 -- 6 on each side, 10 for the scroll bar

local BROWSE = "Browse modules"
local BROWSE_TIP = "Open a separate window to search your installed modules and the catalog. Select a module to see its details."

local win -- the window's parts, from Build in MainFrame.lua
local bar, fixed, scroll, browse
local entries = {} -- key -> entry: the module ids and "settings"

--@do-not-package@
-- "/ae sidebar demo" adds entries that stand for more modules, to test the scrolling (until
-- the next reload).
local DEMO = {
    "Auction Notes", "Bag Sorter", "Combat Timer", "Dungeon Log", "Fishing Helper", "Guild Roster",
    "Herb Routes", "Inventory Count", "Mail Sender", "Ore Routes", "Pet Care",
    "Profession Cooldown and Reagent Tracker", "Raid Notes",
    "Talent Sets", "Trade Skills", "Vendor Prices", "World Bosses",
}
local DEMO_ICONS = {
    "INV_Misc_Note_01", "INV_Misc_Bag_08", "INV_Misc_Book_09", "INV_Misc_Coin_01",
    "INV_Misc_Map_01", "INV_Letter_15", "INV_Misc_Gear_01", "INV_Misc_QuestionMark",
}
local demoEntries, demoOn, demoKey, overlay = {}, false, nil, nil
--@end-do-not-package@

local function Usable(mod)
    return mod.state ~= "missing" and mod.state ~= "inactive"
end
Sidebar.Usable = Usable

-- "Hide modules for unloaded addons" leaves out the modules whose addon is not there.
local function Listed(mod)
    return not AE.db.ui.onlyUsable or Usable(mod)
end
Sidebar.Listed = Listed

-- tinted: one of our own one-color textures (the gear), colored like the label. A label too
-- long for one line wraps and the entry grows.
local function NewEntry(parent, text, iconPath, tinted, width)
    local b = CreateFrame("Button", nil, parent)
    width = width or ENTRY_W
    local on = W.Shape(b, b, Tex("fill4"), { layer = "BACKGROUND", color = C.chosen })
    local mark = b:CreateTexture(nil, "ARTWORK")
    mark:SetColorTexture(unpack(C.accent))
    mark:SetWidth(2)
    mark:SetPoint("TOPLEFT", 1, -6)
    mark:SetPoint("BOTTOMLEFT", 1, 6)
    local hover = W.Shape(b, b, Tex("fill4"), { layer = "HIGHLIGHT", color = { 1, 0.80, 0.45, 0.07 } })
    hover:SetBlendMode("ADD")

    local icon = b:CreateTexture(nil, "OVERLAY")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", 10, 0)
    if tinted then
        icon:SetTexture(iconPath)
    else
        W.SetIcon(icon, iconPath)
    end
    local label = W.Text(b, "GameFontNormal", 13, C.sideText)
    label:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    label:SetWidth(width - 56)
    label:SetText(text)
    b:SetSize(width, ENTRY_H + W.Extra(label))
    local dot = W.Dot(b, 7)
    dot:SetPoint("RIGHT", -9, 0)

    local isOn, dim = false, false
    local function paint()
        on:SetShown(isOn)
        mark:SetShown(isOn)
        local c = isOn and C.chosenText or (dim and C.textDim or C.sideText)
        label:SetTextColor(c[1], c[2], c[3])
        if tinted then
            local g = isOn and C.accent or { 0.80, 0.62, 0.36 }
            icon:SetVertexColor(g[1], g[2], g[3])
        else
            icon:SetDesaturated(dim and not isOn)
            icon:SetAlpha((dim and not isOn) and 0.5 or 1)
        end
    end
    function b:SetActive(state)
        isOn = state and true or false
        paint()
    end
    -- dim: the module's addon is not there; light: the color of the status dot, nil for none
    function b:SetState(state, light)
        dim = state and true or false
        dot:SetShown(light ~= nil)
        if light then dot:SetColor(light) end
        paint()
    end
    b:SetState(false, nil)
    return b
end

function Sidebar.Build(window)
    win = window
    entries = {}
    --@do-not-package@
    demoEntries, demoKey = {}, nil
    --@end-do-not-package@

    -- the panel of the fixed entries, under the modules panel: Browse modules, then Settings
    fixed = CreateFrame("Frame", nil, win.frame)
    fixed:SetWidth(S.sidebarW)
    fixed:SetPoint("BOTTOMLEFT", S.inset, S.contentBottom)
    W.Panel(fixed, C.sunken, C.lineSoft)
    browse = NewEntry(fixed, BROWSE, Tex("search"), true, S.sidebarW - 12)
    local settings = NewEntry(fixed, "Settings", Tex("gear"), true, S.sidebarW - 12)
    local fixedH = browse:GetHeight() + settings:GetHeight() + ENTRY_GAP + 12
    fixed:SetHeight(fixedH)

    bar = CreateFrame("Frame", nil, win.frame)
    bar:SetWidth(S.sidebarW)
    bar:SetPoint("TOPLEFT", S.inset, -S.contentTop)
    bar:SetPoint("BOTTOMLEFT", S.inset, S.contentBottom + fixedH + S.sidebarGap)
    W.Panel(bar, C.sunken, C.lineSoft)
    local caption = W.Caption(bar, "MODULES")
    caption:SetPoint("TOPLEFT", 16, -12)
    scroll = W.Scroll(bar)
    scroll:SetPoint("TOPLEFT", 6, -30)
    scroll:SetPoint("BOTTOMRIGHT", -16, 8)
    scroll.child:SetWidth(ENTRY_W)

    local function open(key)
        return function()
            if key ~= win.active() then W.Sound("IG_CHARACTER_INFO_TAB") end
            win.select(key)
        end
    end
    for _, mod in ipairs(AE.order) do
        local entry = NewEntry(scroll.child, mod.label, AE.ModuleIcon(mod))
        entry:SetScript("OnClick", open(mod.id))
        W.Tip(entry, mod.label, function()
            if Usable(mod) then return select(2, Pages.StateOf(mod)) end
            return (mod.addonTitle or mod.label) .. (mod.state == "missing" and " is not installed." or " is not loaded.")
        end)
        entries[mod.id] = entry
    end

    browse:SetPoint("BOTTOMLEFT", 6, 6 + settings:GetHeight() + ENTRY_GAP)
    browse:SetScript("OnClick", function() UI.Browse.Open() end)
    W.Tip(browse, BROWSE, BROWSE_TIP)
    settings:SetPoint("BOTTOMLEFT", 6, 6)
    settings:SetScript("OnClick", open("settings"))
    entries.settings = settings

    --@do-not-package@
    for i, name in ipairs(DEMO) do
        local entry = NewEntry(scroll.child, name, "Interface\\Icons\\" .. DEMO_ICONS[(i - 1) % #DEMO_ICONS + 1])
        entry:SetScript("OnClick", function()
            if demoKey ~= i then W.Sound("IG_CHARACTER_INFO_TAB") end
            demoKey = i
            Sidebar.Refresh()
        end)
        entry:SetState(false, C.good)
        demoEntries[i] = entry
    end
    for _, entry in pairs(entries) do
        entry:SetScript("PreClick", function() demoKey = nil end)
    end
    -- the page of a demo entry: covers the page of the module that is open under it
    overlay = CreateFrame("Frame", nil, win.content)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(win.content:GetFrameLevel() + 40)
    overlay:EnableMouse(true)
    W.Panel(overlay, { C.window[1], C.window[2], C.window[3], 1 }, C.lineSoft)
    overlay.title = W.Text(overlay, "GameFontNormalLarge", 16, C.gold)
    overlay.title:SetPoint("CENTER", 0, 12)
    local note = W.Text(overlay, "GameFontHighlightSmall", 11, C.textDim)
    note:SetPoint("TOP", overlay.title, "BOTTOM", 0, -8)
    note:SetText("A demo entry. It stands for one more module.")
    overlay:Hide()
    --@end-do-not-package@
end

-- Places the entries of the listed modules, top down in the order of AE.order.
function Sidebar.Layout()
    if not bar then return end
    local y = 0
    local function place(entry, shown)
        entry:ClearAllPoints()
        entry:SetShown(shown)
        if shown then
            entry:SetPoint("TOPLEFT", 0, -y)
            y = y + entry:GetHeight() + ENTRY_GAP
        end
    end
    for _, mod in ipairs(AE.order) do place(entries[mod.id], Listed(mod)) end
    --@do-not-package@
    for _, entry in ipairs(demoEntries) do place(entry, demoOn) end
    if not demoOn then demoKey = nil end
    --@end-do-not-package@
    scroll:SetContentHeight(math.max(0, y - ENTRY_GAP))
end

-- Whether key (a module id or "settings") has an entry in the sidebar now.
function Sidebar.Shows(key)
    return entries[key] ~= nil and entries[key]:IsShown()
end

-- The chosen entry, and the status light of each module. UI.Refresh calls it.
function Sidebar.Refresh()
    if not bar then return end
    local active = win.active()
    for _, mod in ipairs(AE.order) do
        entries[mod.id]:SetState(not Usable(mod), (Pages.StateOf(mod)))
    end
    for key, entry in pairs(entries) do entry:SetActive(key == active) end
    --@do-not-package@
    for i, entry in ipairs(demoEntries) do entry:SetActive(demoKey == i) end
    if demoKey then
        for _, entry in pairs(entries) do entry:SetActive(false) end
        overlay.title:SetText(DEMO[demoKey])
    end
    overlay:SetShown(demoKey ~= nil)
    --@end-do-not-package@
end

-- For the offline tests (tests\scenarios.lua).
function Sidebar.Peek()
    local parts = { bar = bar, fixed = fixed, scroll = scroll, entries = entries, browse = browse }
    --@do-not-package@
    parts.demo, parts.overlay = demoEntries, overlay
    --@end-do-not-package@
    return parts
end

--@do-not-package@
AE:AddCommand({
    name = "sidebar demo",
    get = function() return demoOn end,
    set = function(on)
        demoOn = on and true or false
        UI.LayoutSidebar()
        AE:Open()
    end,
})
--@end-do-not-package@
