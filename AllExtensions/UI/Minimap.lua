-- Minimap button, and a launcher for broker displays (Titan Panel, ChocolateBar, ...).
-- Left-click opens the window. Right-click runs the "quick action" of a running module, if one
-- offers it (mod.quick = { hint = "...", run = function() end }); otherwise it opens the window.
-- None does right now (RestedXP's skip ahead is in `git stash`).

local _, AE = ...
local T = AE.Theme

local M = {}
AE.Minimap = M

local button

local function QuickAction()
    for _, mod in ipairs(AE.order) do
        if mod.state == "active" and mod.quick then return mod.quick end
    end
end

local function OnClick(_, mouseButton)
    GameTooltip:Hide()
    local quick = mouseButton == "RightButton" and QuickAction()
    if quick then
        AE.Try("quick action", quick.run)
    else
        AE:Toggle()
    end
end

local function FillTooltip(tooltip)
    tooltip:AddLine("AllExtensions", 1, 1, 1)
    for _, mod in ipairs(AE.order) do
        local color, words = AE.Pages.StateOf(mod)
        tooltip:AddDoubleLine(mod.tab, words, 0.9, 0.9, 0.9, color[1], color[2], color[3])
    end
    tooltip:AddLine(" ")
    tooltip:AddLine("Click: open or close the window", 0.6, 0.6, 0.6)
    local quick = QuickAction()
    if quick then tooltip:AddLine("Right-click: " .. quick.hint, 0.6, 0.6, 0.6) end
end

local function Place(angle)
    local x, y = math.cos(math.rad(angle)), math.sin(math.rad(angle))
    local w, h = Minimap:GetWidth() / 2 + 5, Minimap:GetHeight() / 2 + 5
    local shape = _G.GetMinimapShape and _G.GetMinimapShape() or "ROUND"
    if shape ~= "ROUND" then -- square-ish minimaps: out along the diagonal, held to the edge
        x = math.max(-w, math.min(x * (math.sqrt(2 * w * w) - 10), w))
        y = math.max(-h, math.min(y * (math.sqrt(2 * h * h) - 10), h))
    else
        x, y = x * w, y * h
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function Create()
    if button or not _G.Minimap then return end
    local db = AE.db.minimap
    local b = CreateFrame("Button", "AllExtensionsMinimapButton", Minimap)
    button = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("AnyUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("CENTER")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture(T.Tex("logo"))
    icon:SetPoint("CENTER")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        FillTooltip(GameTooltip)
        GameTooltip:AddLine("Drag: move the minimap button", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    b:SetScript("OnClick", OnClick)
    -- Dragging moves it around the edge, unless a minimap addon has gathered it elsewhere.
    b:SetScript("OnDragStart", function(self)
        if self:GetParent() ~= Minimap then return end
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local px, py = GetCursorPosition()
            db.angle = math.deg(math.atan2(py / scale - my, px / scale - mx)) % 360
            Place(db.angle)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    Place(db.angle or 205)
    b:SetShown(not db.hide)
end

function M.SetShown(shown)
    AE.db.minimap.hide = (not shown) or nil
    Create()
    if button then button:SetShown(shown and true or false) end
end

AE:OnLogin(function()
    Create()
    local LDB = _G.LibStub and _G.LibStub("LibDataBroker-1.1", true)
    if LDB then
        LDB:NewDataObject("AllExtensions", {
            type = "launcher",
            label = "AllExtensions",
            icon = T.Tex("logo"),
            OnClick = OnClick,
            OnTooltipShow = FillTooltip,
        })
    end
end)
