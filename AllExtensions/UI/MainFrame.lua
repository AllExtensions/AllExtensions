-- The window: header with logo and name, the sidebar (UI\Sidebar.lua), the page chosen there,
-- a footer. Built the first time it is opened; each page the first time it is chosen.

local _, AE = ...
local T, W, Pages = AE.Theme, AE.Widgets, AE.Pages
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack
local UI = AE.UI
local Sidebar, Browse = UI.Sidebar, UI.Browse

local frame, content, reloadBar
local pages = {} -- key -> page
local active

---------------------------------------------------------------------------------------------
-- Position and size (saved for the account)
---------------------------------------------------------------------------------------------

-- The Size setting, in percent. It sets the scale of this window and of the Browse modules
-- window (UI\Browse.lua).
local MIN_SIZE, MAX_SIZE, SIZE_STEP = 70, 130, 10

local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if left and top then
        AE.db.window.left, AE.db.window.top = left, top
    end
end

-- The largest size, in whole percent, at which both windows fit the screen.
local function Largest()
    local w, h = UIParent:GetWidth() or 0, UIParent:GetHeight() or 0
    if w <= 0 or h <= 0 then return MAX_SIZE end
    return math.floor(100 * math.min(w / S.width, h / S.height, w / S.browseW, h / S.browseH) + 1e-6)
end

-- The scale the windows use: the saved Size, made smaller where the windows would not fit the
-- screen. The saved value stays, for a larger screen.
function UI.Scale()
    local saved = math.max(MIN_SIZE / 100, math.min(MAX_SIZE / 100, tonumber(AE.db.window.scale) or 1))
    return math.min(saved, Largest() / 100)
end

-- The Size dropdown's options: none that the screen cuts down to the size of another one.
function UI.SizeChoices()
    local largest, list = Largest(), {}
    for percent = MIN_SIZE, MAX_SIZE, SIZE_STEP do
        if percent <= largest then list[#list + 1] = { key = percent, label = percent .. " %" } end
    end
    if largest < MAX_SIZE and (not list[1] or list[#list].key < largest) then
        list[#list + 1] = { key = largest, label = largest .. " %" }
    end
    return list
end

-- Gives a window the scale of UI.Scale() and keeps its top-left corner where it is. save():
-- keeps the new position.
function UI.FitWindow(f, save)
    local old, scale = f:GetScale() or 1, UI.Scale()
    if math.abs(old - scale) < 0.001 then return end
    local left, top = f:GetLeft(), f:GetTop()
    f:SetScale(scale)
    if left and top then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
        save()
    end
end

local function FitWindows()
    if frame then UI.FitWindow(frame, SavePosition) end
    Browse.Fit()
end

function UI.SetScale(scale)
    AE.db.window.scale = math.max(MIN_SIZE / 100, math.min(MAX_SIZE / 100, tonumber(scale) or 1))
    FitWindows()
end

function UI.ResetWindow()
    local db = AE.db.window
    db.scale, db.left, db.top = nil, nil, nil
    Browse.Reset()
    if not frame then return end
    frame:SetScale(UI.Scale())
    frame:ClearAllPoints()
    frame:SetPoint("CENTER")
    UI.Refresh()
end

-- A new resolution or UI scale: the windows may no longer fit.
local screen = CreateFrame("Frame")
for _, event in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do pcall(screen.RegisterEvent, screen, event) end
screen:SetScript("OnEvent", function()
    AE.Try("window", FitWindows)
    AE:RefreshUI()
end)

-- A macro made, changed or deleted, here or in the game's Macros window: the buttons beside
-- the commands on a card follow.
local macros = CreateFrame("Frame")
pcall(macros.RegisterEvent, macros, "UPDATE_MACROS")
macros:SetScript("OnEvent", function() AE:RefreshUI() end)

---------------------------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------------------------

local function FirstPage()
    local last = AE.db.ui.lastTab
    if last and Sidebar.Shows(last) then return last end
    for _, mod in ipairs(AE.order) do
        if Sidebar.Shows(mod.id) and mod.state == "active" then return mod.id end
    end
    for _, mod in ipairs(AE.order) do
        if Sidebar.Shows(mod.id) then return mod.id end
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
    if not Sidebar.Shows(key) then key = FirstPage() end
    if not EnsurePage(key) then return end
    active = key
    if key ~= "settings" then AE.db.ui.lastTab = key end
    for k, page in pairs(pages) do page:SetShown(k == key) end
    UI.Refresh()
end

-- Lays the sidebar out again after modules were hidden or shown, and leaves a page whose entry
-- is gone.
function UI.LayoutSidebar()
    if not frame then return end
    Sidebar.Layout()
    if active and not Sidebar.Shows(active) then Select(FirstPage()) end
end

---------------------------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------------------------

local function Reload()
    local reload = (_G.C_UI and _G.C_UI.Reload) or _G.ReloadUI
    if reload then reload() end
end

local function Build()
    frame = W.Window("AllExtensionsFrame", S.width, S.height, "HIGH", SavePosition)
    local db = AE.db.window
    frame:SetScale(UI.Scale())
    if db.left and db.top then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.left, db.top)
    else
        frame:SetPoint("CENTER")
    end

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

    -- the line under the header
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(C.line))
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 12, -S.headerLine)
    line:SetPoint("TOPRIGHT", -12, -S.headerLine)

    -- the sidebar on the left, the chosen page right of it
    local left = S.inset + S.sidebarW + S.sidebarGap
    content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", left, -S.contentTop)
    content:SetPoint("BOTTOMRIGHT", -S.inset, S.contentBottom)
    content.contentWidth = S.width - left - S.inset
    Sidebar.Build({ frame = frame, content = content, select = Select, active = function() return active end })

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
    reloadBar:SetPoint("BOTTOM", 0, 3)
    local reloadButton = W.Button(reloadBar, "Reload now", nil, 20)
    reloadButton:SetPoint("RIGHT", 0, 0)
    reloadButton:SetScript("OnClick", Reload)
    local reloadText = W.Text(reloadBar, "GameFontHighlightSmall", 11, C.warn)
    reloadText:SetPoint("RIGHT", reloadButton, "LEFT", -10, 0)
    reloadText:SetText("Reload to use the selected source.")
    reloadBar:SetSize(math.ceil(reloadText:GetStringWidth() or 0) + 10 + reloadButton:GetWidth(), 22)
    reloadBar:Hide()

    frame:SetScript("OnShow", function() UI.Refresh() end)
    frame:SetScript("OnHide", function() W.CloseMenu() end)
    UI.LayoutSidebar()
end

---------------------------------------------------------------------------------------------
-- Opening, closing, redrawing
---------------------------------------------------------------------------------------------

-- Redraws what is on screen. Cheap, and does nothing while the windows are closed.
function UI.Refresh()
    Browse.Refresh()
    if not (frame and frame:IsShown()) then return end
    reloadBar:SetShown(AE:NeedsReload())
    Sidebar.Refresh()
    local page = active and EnsurePage(active)
    if page then
        page:Show()
        page:Refresh()
    end
end

-- commands: also shows the useful commands on the card of the module's page.
function UI.Open(key, commands)
    if not AE.db then return end -- before the saved settings are in
    if not frame then
        local ok, err = pcall(Build)
        if not ok then
            -- half built: drop it, so the next try starts clean
            if frame then frame:Hide() end
            frame, pages, active = nil, {}, nil
            error(err, 0)
        end
    end
    Select(key or active)
    local page = commands and key == active and pages[key]
    if page and page.ShowCommands then page:ShowCommands() end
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
    return { frame = frame, entries = Sidebar.Peek().entries, pages = pages, active = active, reloadBar = reloadBar }
end
