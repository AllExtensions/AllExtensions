-- The window: header with logo and name, a row of tabs standing on a line, the page of the
-- chosen tab, a footer. Built the first time it is opened; each page the first time its tab is.

local _, AE = ...
local T, W, Pages = AE.Theme, AE.Widgets, AE.Pages
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack
local UI = AE.UI

local frame, content, reloadBar
local tabs, pages = {}, {} -- key -> tab button / page
local active

---------------------------------------------------------------------------------------------
-- Position and size (saved for the account)
---------------------------------------------------------------------------------------------

local MIN_SCALE, MAX_SCALE = 0.7, 1.3

local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if left and top then
        AE.db.window.left, AE.db.window.top = left, top
    end
end

-- Keeps the top-left corner where it is while the size changes.
function UI.SetScale(scale)
    scale = math.max(MIN_SCALE, math.min(MAX_SCALE, tonumber(scale) or 1))
    AE.db.window.scale = scale
    if not frame then return end
    local old = frame:GetScale() or 1
    local left, top = frame:GetLeft(), frame:GetTop()
    frame:SetScale(scale)
    if left and top then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
        SavePosition()
    end
end

function UI.ResetWindow()
    local db = AE.db.window
    db.scale, db.left, db.top = nil, nil, nil
    if not frame then return end
    frame:SetScale(1)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER")
    UI.Refresh()
end

---------------------------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------------------------

local function TabUsable(mod)
    return mod.state ~= "missing" and mod.state ~= "inactive"
end

local function TabShown(mod)
    return not AE.db.ui.onlyUsable or TabUsable(mod)
end

-- A tab like a browser's: edges left, top and right, open at the bottom. The chosen one is
-- warmer, has a gold edge, and reaches down over the line the others stand on.
local function NewTab(text, iconPath, iconOnly)
    local b = CreateFrame("Button", nil, frame)
    b:SetHeight(S.tabH + 1)
    local short = CreateFrame("Frame", nil, b) -- the tab without its last pixel row
    short:SetPoint("TOPLEFT")
    short:SetPoint("BOTTOMRIGHT", 0, 1)
    local off = W.Shape(b, short, Tex("fill4"), { layer = "BACKGROUND", open = true, color = C.tabOff })
    local offEdge = W.Shape(b, short, Tex("ring4"), { layer = "BORDER", open = true, hollow = true, color = C.tabOffEdge })
    local on = W.Shape(b, b, Tex("fill4"), { layer = "BACKGROUND", sub = 1, open = true, color = C.tabOn })
    local onEdge = W.Shape(b, b, Tex("ring4"), { layer = "BORDER", sub = 1, open = true, hollow = true, color = C.accent })
    local sheen = b:CreateTexture(nil, "BACKGROUND", nil, 2) -- gold light from the top edge
    sheen:SetTexture(Tex("fade"))
    sheen:SetTexCoord(0, 0, 1, 0, 0, 1, 1, 1) -- the left-to-right fade turned: strong at the top
    sheen:SetPoint("TOPLEFT", 2, -2)
    sheen:SetPoint("BOTTOMRIGHT", -2, 0)
    sheen:SetVertexColor(1, 0.78, 0.35, 0.26)
    local glow = b:CreateTexture(nil, "ARTWORK")
    glow:SetTexture(Tex("glow"))
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, 0.78, 0.35, 0.9)
    glow:SetHeight(10)
    glow:SetPoint("LEFT", b, "BOTTOMLEFT", 0, 1)
    glow:SetPoint("RIGHT", b, "BOTTOMRIGHT", 0, 1)
    local hover = W.Shape(b, short, Tex("fill4"), { layer = "HIGHLIGHT", open = true, color = { 1, 0.80, 0.45, 0.07 } })
    hover:SetBlendMode("ADD")

    local icon = b:CreateTexture(nil, "OVERLAY")
    icon:SetSize(16, 16)
    if iconOnly then
        icon:SetTexture(iconPath)
        icon:SetPoint("CENTER", 0, 0)
    else
        W.SetIcon(icon, iconPath)
    end
    local label = W.Text(b, "GameFontNormal", 13, C.tabText)
    label:SetText(iconOnly and "" or text)
    if not iconOnly then
        -- icon and name together sit in the middle
        local width = 16 + 7 + (label:GetStringWidth() or 0)
        icon:SetPoint("LEFT", b, "CENTER", -width / 2, 0)
        label:SetPoint("LEFT", icon, "RIGHT", 7, 0)
    end

    local isOn, dim = false, false
    local function paint()
        off:SetShown(not isOn)
        offEdge:SetShown(not isOn)
        on:SetShown(isOn)
        onEdge:SetShown(isOn)
        sheen:SetShown(isOn)
        glow:SetShown(isOn)
        local c = isOn and C.tabTextOn or (dim and C.textDim or C.tabText)
        label:SetTextColor(c[1], c[2], c[3])
        if iconOnly then
            local g = isOn and C.accent or { 0.80, 0.62, 0.36 }
            icon:SetVertexColor(g[1], g[2], g[3])
        else
            icon:SetDesaturated(dim and not isOn)
            icon:SetAlpha((dim and not isOn) and 0.5 or 1)
        end
    end
    function b:ContentWidth()
        return iconOnly and 16 or (23 + math.ceil(label:GetStringWidth() or 60))
    end
    function b:SetActive(state)
        isOn = state and true or false
        paint()
    end
    -- dim: the tab's addon is not there
    function b:SetDim(state)
        dim = state and true or false
        paint()
    end
    paint()
    return b
end

local function FirstTab()
    local last = AE.db.ui.lastTab
    if last and tabs[last] and tabs[last]:IsShown() then return last end
    for _, mod in ipairs(AE.order) do
        if TabShown(mod) and mod.state == "active" then return mod.id end
    end
    for _, mod in ipairs(AE.order) do
        if TabShown(mod) then return mod.id end
    end
    return "settings"
end

-- A module's page is drawn from what the module declared and where it stands. When that
-- changes (it was turned on, an integration loaded), the page is built again; frames cannot be
-- deleted, so the old one stays hidden.
local function EnsurePage(key)
    local page, module = pages[key], AE.modules[key]
    local scrolled
    if page and module and page.version ~= module.version then
        scrolled = page.scroll and page.scroll:GetVerticalScroll()
        page:Hide()
        pages[key], page = nil, nil
    end
    if page then return page end
    if key == "settings" then
        page = Pages.Settings(content)
    elseif module then
        page = Pages.Module(content, module)
        page.version = module.version
        if scrolled and page.scroll then page.scroll:ScrollTo(scrolled) end
    end
    if page then
        page:Hide()
        pages[key] = page
    end
    return page
end

local function Select(key)
    if not (key and tabs[key] and tabs[key]:IsShown()) then key = FirstTab() end
    if not EnsurePage(key) then return end
    active = key
    if key ~= "settings" then AE.db.ui.lastTab = key end
    for k, page in pairs(pages) do page:SetShown(k == key) end
    for k, tab in pairs(tabs) do tab:SetActive(k == key) end
    UI.Refresh()
end

-- Module tabs from the left in registry order; the gear stays at the right edge.
function UI.LayoutTabs()
    if not frame then return end
    local x = S.inset
    for _, mod in ipairs(AE.order) do
        local tab = tabs[mod.id]
        tab:ClearAllPoints()
        if TabShown(mod) then
            local width = tab:ContentWidth() + 30
            tab:SetPoint("TOPLEFT", x, -S.tabTop)
            tab:SetWidth(width)
            tab:Show()
            x = x + width + S.tabGap
        else
            tab:Hide()
        end
        tab:SetDim(not TabUsable(mod))
    end
    local gear = tabs.settings
    gear:ClearAllPoints()
    gear:SetPoint("TOPRIGHT", -S.inset, -S.tabTop)
    gear:SetWidth(40)
    if active and not tabs[active]:IsShown() then Select(FirstTab()) end
end

---------------------------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------------------------

local function Reload()
    local reload = (_G.C_UI and _G.C_UI.Reload) or _G.ReloadUI
    if reload then reload() end
end

local function Build()
    frame = CreateFrame("Frame", "AllExtensionsFrame", UIParent)
    frame:Hide()
    frame:SetSize(S.width, S.height)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    local db = AE.db.window
    frame:SetScale(math.max(MIN_SCALE, math.min(MAX_SCALE, tonumber(db.scale) or 1)))
    if db.left and db.top then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.left, db.top)
    else
        frame:SetPoint("CENTER")
    end
    tinsert(UISpecialFrames, "AllExtensionsFrame") -- Escape closes it

    W.Shape(frame, frame, Tex("fill4"), { layer = "BACKGROUND", sub = -8, color = C.window })
    W.Shape(frame, frame, Tex("ring4"), { layer = "BORDER", sub = 7, hollow = true, color = C.line })

    -- header: the banner fades in towards the right, logo and name stand on its clear left side
    local banner = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    banner:SetTexture(Tex("banner"))
    banner:SetPoint("TOPLEFT", 3, -3)
    banner:SetPoint("TOPRIGHT", -3, -3)
    banner:SetHeight(S.header - 4)
    local logo = frame:CreateTexture(nil, "ARTWORK")
    logo:SetSize(46, 46)
    logo:SetPoint("TOPLEFT", 16, -14)
    logo:SetTexture(Tex("logo"))
    local name = W.Text(frame, "GameFontNormalHuge", 22, C.cream)
    name:SetPoint("TOPLEFT", 72, -17)
    name:SetText("AllExtensions")
    local sub = W.Text(frame, "GameFontNormalSmall", 10, C.brass)
    sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 1, -5)
    sub:SetText("EXTENSIONS FOR YOUR ADDONS")

    local close = W.IconButton(frame, "close", 26, 12)
    close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() frame:Hide() end)
    W.Tip(close, _G.CLOSE or "Close", nil, function(tooltip, self) tooltip:SetOwner(self, "ANCHOR_TOP") end)

    -- tabs and the line they stand on
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(C.line))
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 12, -(S.tabTop + S.tabH))
    line:SetPoint("TOPRIGHT", -12, -(S.tabTop + S.tabH))
    local function addTab(key, tab)
        tab:SetScript("OnClick", function()
            if key ~= active then W.Sound("IG_CHARACTER_INFO_TAB") end
            Select(key)
        end)
        tabs[key] = tab
    end
    for _, mod in ipairs(AE.order) do
        local tab = NewTab(mod.label, AE.ModuleIcon(mod))
        W.Tip(tab, function()
            if TabUsable(mod) then return nil end
            return mod.label
        end, function()
            return (mod.addonTitle or mod.label) .. (mod.state == "missing" and " is not installed." or " is not loaded.")
        end,
            function(tooltip, self) tooltip:SetOwner(self, "ANCHOR_TOP") end)
        addTab(mod.id, tab)
    end
    local gear = NewTab("Settings", Tex("gear"), true)
    W.Tip(gear, "Settings", nil, function(tooltip, self) tooltip:SetOwner(self, "ANCHOR_TOP") end)
    addTab("settings", gear)

    content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", S.inset, -S.contentTop)
    content:SetPoint("BOTTOMRIGHT", -S.inset, S.contentBottom)
    content.contentWidth = S.width - 2 * S.inset

    -- footer
    local credit = W.Text(frame, "GameFontDisableSmall", 10, C.textDim)
    credit:SetPoint("BOTTOMLEFT", 18, 8)
    credit:SetText("by " .. (AE.Meta(AE.name, "Author") or "Oldkisik"))
    local version = W.Text(frame, "GameFontDisableSmall", 10, C.textDim)
    version:SetPoint("BOTTOMRIGHT", -18, 8)
    version:SetText("Version " .. AE.version)

    -- shown while a module runs from another folder than the one chosen: code is only
    -- swapped at the next load
    reloadBar = CreateFrame("Frame", nil, frame)
    reloadBar:SetSize(420, 22)
    reloadBar:SetPoint("BOTTOM", 0, 3)
    local reloadButton = W.Button(reloadBar, "Reload now", nil, 20)
    reloadButton:SetPoint("RIGHT", 0, 0)
    reloadButton:SetScript("OnClick", Reload)
    local reloadText = W.Text(reloadBar, "GameFontHighlightSmall", 11, C.warn)
    reloadText:SetPoint("RIGHT", reloadButton, "LEFT", -10, 0)
    reloadText:SetText("Apply module changes with Reload now or /reload.")
    reloadBar:Hide()

    frame:SetScript("OnShow", function() UI.Refresh() end)
    frame:SetScript("OnHide", function() W.CloseMenu() end)
    UI.LayoutTabs()
end

---------------------------------------------------------------------------------------------
-- Opening, closing, redrawing
---------------------------------------------------------------------------------------------

-- Redraws what is on screen. Cheap, and does nothing while the window is closed.
function UI.Refresh()
    if not (frame and frame:IsShown()) then return end
    reloadBar:SetShown(AE:NeedsReload())
    local page = active and EnsurePage(active)
    if page then
        page:Show()
        page:Refresh()
    end
end

function UI.Open(key)
    if not AE.db then return end -- before the saved settings are in
    if not frame then
        local ok, err = pcall(Build)
        if not ok then
            -- half built: drop it, so the next try starts clean
            if frame then frame:Hide() end
            frame, tabs, pages, active = nil, {}, {}, nil
            error(err, 0)
        end
    end
    Select(key or active)
    frame:Show()
end

function UI.Toggle(key)
    if frame and frame:IsShown() and (not key or key == active) then
        frame:Hide()
    else
        UI.Open(key)
    end
end

function UI.IsShown()
    return frame ~= nil and frame:IsShown()
end

-- For the offline tests (tests\scenarios.lua): the window's parts.
function UI.Peek()
    return { frame = frame, tabs = tabs, pages = pages, active = active, reloadBar = reloadBar }
end
