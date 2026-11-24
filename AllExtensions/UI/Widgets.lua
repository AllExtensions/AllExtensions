-- Building blocks of the window: rounded plates, buttons, switches, drop-downs, a scroll
-- area. Plain frames and our own textures only (no Blizzard templates), so nothing here
-- is protected and the window opens and closes in combat too.

local _, AE = ...
local T = AE.Theme
local C, Tex = T.color, T.Tex
local unpack = unpack or table.unpack

local W = {}
AE.Widgets = W

---------------------------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------------------------

-- A font string from a game font (so every language keeps its own typeface), at our size.
function W.Text(parent, template, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", template or "GameFontHighlight")
    if size then
        local font, _, flags = fs:GetFont()
        if font then fs:SetFont(font, size, flags) end
    end
    if color then fs:SetTextColor(color[1], color[2], color[3], color[4] or 1) end
    fs:SetJustifyH("LEFT")
    return fs
end

local function Sound(name)
    local kit = _G.SOUNDKIT
    if _G.PlaySound and type(kit) == "table" and kit[name] then pcall(_G.PlaySound, kit[name]) end
end
W.Sound = Sound

---------------------------------------------------------------------------------------------
-- Rounded shapes: nine pieces of a 32x32 texture whose corners are 8 px
---------------------------------------------------------------------------------------------

local A, B = 0.25, 0.75

local Shape = {}
Shape.__index = Shape

function Shape:SetColor(r, g, b, a)
    for _, t in ipairs(self.pieces) do t:SetVertexColor(r, g, b, a or 1) end
end

function Shape:SetShown(on)
    for _, t in ipairs(self.pieces) do t:SetShown(on and true or false) end
end

function Shape:SetBlendMode(mode)
    for _, t in ipairs(self.pieces) do t:SetBlendMode(mode) end
end

-- o.layer, o.sub: draw layer; o.corner: drawn corner size (8); o.inset: pulled in on all sides;
-- o.hollow: no middle piece (outlines); o.open: no bottom edge, the sides run down to the
-- anchor's bottom (tabs); o.color = { r, g, b, a }
function W.Shape(owner, anchor, file, o)
    o = o or {}
    anchor = anchor or owner
    local layer, sub, c, inset = o.layer or "BACKGROUND", o.sub or 0, o.corner or 8, o.inset or 0
    local shape = setmetatable({ pieces = {} }, Shape)
    local function add(l, r, t, b)
        local x = owner:CreateTexture(nil, layer, nil, sub)
        x:SetTexture(file)
        x:SetTexCoord(l, r, t, b)
        shape.pieces[#shape.pieces + 1] = x
        return x
    end
    local tl = add(0, A, 0, A)
    tl:SetSize(c, c)
    tl:SetPoint("TOPLEFT", anchor, "TOPLEFT", inset, -inset)
    local tr = add(B, 1, 0, A)
    tr:SetSize(c, c)
    tr:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -inset, -inset)
    local top = add(A, B, 0, A)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    local left, right = add(0, A, A, B), add(B, 1, A, B)
    local br
    if o.open then
        left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
        left:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", inset + c, 0)
        right:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT")
        right:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", -inset - c, 0)
    else
        local bl = add(0, A, B, 1)
        bl:SetSize(c, c)
        bl:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", inset, inset)
        br = add(B, 1, B, 1)
        br:SetSize(c, c)
        br:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -inset, inset)
        local bottom = add(A, B, B, 1)
        bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
        bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
        left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
        left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
        right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT")
        right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    end
    if not o.hollow then
        local mid = add(A, B, A, B)
        mid:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT")
        if o.open then
            mid:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -inset - c, 0)
        else
            mid:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
        end
    end
    if o.color then shape:SetColor(unpack(o.color)) end
    return shape
end

-- A plate: rounded fill with a 1 px line around it. Returns { fill =, ring = }.
function W.Panel(frame, fill, line, sub)
    local panel = {}
    panel.fill = W.Shape(frame, frame, Tex("fill4"), { layer = "BACKGROUND", sub = sub or 0, color = fill })
    if line then
        panel.ring = W.Shape(frame, frame, Tex("ring4"), { layer = "BORDER", sub = sub or 0, hollow = true, color = line })
    end
    return panel
end

---------------------------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------------------------

-- title and text may be functions (read when the tooltip opens). place(tooltip, widget) may
-- anchor it; the default is right of the widget.
function W.Tip(widget, title, text, place)
    widget:HookScript("OnEnter", function(self)
        local head, body = title, text
        if type(head) == "function" then head = head() end
        if type(body) == "function" then body = body() end
        if not head then return end
        if place then
            place(GameTooltip, self)
        else
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        end
        GameTooltip:SetText(head, C.gold[1], C.gold[2], C.gold[3])
        if body and body ~= "" then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
end

---------------------------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------------------------

-- Text button. w = nil: as wide as its text. b:SetLabel(text), b:SetLook(enabled).
function W.Button(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent)
    h = h or 22
    local fill = W.Shape(b, b, Tex("fill4"), { layer = "BACKGROUND", color = C.button })
    local ring = W.Shape(b, b, Tex("ring4"), { layer = "BORDER", hollow = true, color = C.lineSoft })
    local hover = W.Shape(b, b, Tex("fill4"), { layer = "HIGHLIGHT", color = { 1, 0.80, 0.45, 0.10 } })
    hover:SetBlendMode("ADD")
    local label = W.Text(b, "GameFontNormal", 12, C.goldSoft)
    label:SetJustifyH("CENTER")
    label:SetPoint("CENTER", 0, 0)
    b.label = label

    local fixed = w
    function b:SetLabel(str)
        label:SetText(str or "")
        local need = math.ceil((label:GetStringWidth() or 0) + 22)
        self:SetSize(fixed and math.max(fixed, need) or need, h)
    end
    function b:SetLook(enabled)
        self:SetEnabled(enabled and true or false)
        local c = enabled and C.goldSoft or C.textDim
        label:SetTextColor(c[1], c[2], c[3])
        ring:SetColor(C.lineSoft[1], C.lineSoft[2], C.lineSoft[3], enabled and C.lineSoft[4] or 0.4)
        hover:SetShown(enabled)
    end
    b:SetScript("OnMouseDown", function(self)
        if not self:IsEnabled() then return end
        fill:SetColor(unpack(C.buttonDown))
        label:SetPoint("CENTER", 1, -1)
    end)
    b:SetScript("OnMouseUp", function()
        fill:SetColor(unpack(C.button))
        label:SetPoint("CENTER", 0, 0)
    end)
    b:SetLabel(text)
    return b
end

-- Square button with one of our glyphs (close, gear).
function W.IconButton(parent, glyph, size, glyphSize)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    W.Shape(b, b, Tex("fill4"), { layer = "BACKGROUND", color = C.button })
    W.Shape(b, b, Tex("ring4"), { layer = "BORDER", hollow = true, color = C.lineSoft })
    local hover = W.Shape(b, b, Tex("fill4"), { layer = "HIGHLIGHT", color = { 1, 0.80, 0.45, 0.12 } })
    hover:SetBlendMode("ADD")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(glyphSize or 12, glyphSize or 12)
    icon:SetPoint("CENTER")
    icon:SetTexture(Tex(glyph))
    icon:SetVertexColor(C.accent[1], C.accent[2], C.accent[3])
    b.icon = icon
    return b
end

---------------------------------------------------------------------------------------------
-- Switch (on / off)
---------------------------------------------------------------------------------------------

-- s:SetChecked(on), s:GetChecked(), s:SetLook(enabled); onChange(on) runs on a click only.
function W.Switch(parent, onChange)
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(42, 24)
    local pill = CreateFrame("Frame", nil, s)
    pill:SetSize(34, 18)
    pill:SetPoint("CENTER")
    local track = W.Shape(s, pill, Tex("fill8"), { layer = "ARTWORK", corner = 9, color = C.trackOff })
    local hover = W.Shape(s, pill, Tex("fill8"), { layer = "HIGHLIGHT", corner = 9, color = { 1, 1, 1, 0.07 } })
    hover:SetBlendMode("ADD")
    local knob = s:CreateTexture(nil, "OVERLAY")
    knob:SetSize(16, 16)
    knob:SetTexture(Tex("knob"))

    local checked, enabled = false, true
    local function paint()
        track:SetColor(unpack(checked and C.trackOn or C.trackOff))
        local k = checked and C.knobOn or C.knobOff
        knob:SetVertexColor(k[1], k[2], k[3])
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", pill, checked and "RIGHT" or "LEFT", checked and -9 or 9, 0)
        s:SetAlpha(enabled and 1 or 0.4)
        hover:SetShown(enabled)
    end
    function s:SetChecked(on)
        checked = on and true or false
        paint()
    end
    function s:GetChecked() return checked end
    function s:SetLook(on)
        enabled = on and true or false
        self:SetEnabled(enabled)
        paint()
    end
    s:SetMotionScriptsWhileDisabled(true) -- a greyed-out switch still shows its tooltip
    s:SetScript("OnClick", function()
        if not enabled then return end
        checked = not checked
        paint()
        Sound(checked and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
        if onChange then onChange(checked) end
    end)
    paint()
    return s
end

---------------------------------------------------------------------------------------------
-- Drop-down: one shared menu, drawn with our own frames
---------------------------------------------------------------------------------------------

local menu, catcher

local function CloseMenu()
    if menu then menu:Hide() end
end
W.CloseMenu = CloseMenu

local function MenuRow(i)
    local row = menu.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, menu)
    row:SetHeight(22)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(C.hover[1], C.hover[2], C.hover[3], 0.16)
    row.text = W.Text(row, "GameFontHighlight", 12, C.text)
    row.text:SetPoint("LEFT", 10, 0)
    row:SetScript("OnClick", function(self)
        local pick, key = menu.onPick, self.key
        CloseMenu()
        Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        if pick then pick(key) end
    end)
    menu.rows[i] = row
    return row
end

-- options = { { key =, label = }, ... }; current: the chosen key; onPick(key)
function W.OpenMenu(owner, options, current, onPick, width)
    if not menu then
        -- a click anywhere else closes the menu
        catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        catcher:SetFrameLevel(1)
        catcher:SetAllPoints(UIParent)
        catcher:RegisterForClicks("AnyUp")
        catcher:SetScript("OnClick", CloseMenu)
        catcher:Hide()
        menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetFrameLevel(20)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu:Hide()
        W.Panel(menu, { C.card[1], C.card[2], C.card[3], 1 }, C.line)
        menu.rows = {}
        menu:SetScript("OnShow", function() catcher:Show() end)
        menu:SetScript("OnHide", function() catcher:Hide() end)
    end
    if menu:IsShown() and menu.owner == owner then return CloseMenu() end
    menu.owner, menu.onPick = owner, onPick
    width = width or owner:GetWidth()
    for i, option in ipairs(options) do
        local row = MenuRow(i)
        row.key = option.key
        row.text:SetText(option.label)
        local c = option.key == current and C.tabTextOn or C.text
        row.text:SetTextColor(c[1], c[2], c[3])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 3, -3 - (i - 1) * 22)
        row:SetPoint("RIGHT", -3, 0)
        row:Show()
    end
    for i = #options + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(width, #options * 22 + 6)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

-- d:SetValue(key) shows that option's label; onPick(key) runs when the player chooses one.
function W.Dropdown(parent, w, options, onPick)
    local d = W.Button(parent, "", w, 22)
    d.label:ClearAllPoints()
    d.label:SetPoint("LEFT", 10, 0)
    d.label:SetJustifyH("LEFT")
    d:SetScript("OnMouseDown", nil)
    d:SetScript("OnMouseUp", nil)
    local arrow = d:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", -7, 0)
    arrow:SetTexture(Tex("chevron"))
    arrow:SetVertexColor(C.accent[1], C.accent[2], C.accent[3])
    local value
    function d:SetValue(key)
        value = key
        local text = options[1] and options[1].label or ""
        for _, option in ipairs(options) do
            if option.key == key then text = option.label end
        end
        self.label:SetText(text)
        self:SetSize(w, 22)
    end
    d:SetScript("OnClick", function(self)
        W.OpenMenu(self, options, value, function(key)
            self:SetValue(key)
            if onPick then onPick(key) end
        end, w)
    end)
    d:HookScript("OnHide", CloseMenu)
    local look = d.SetLook
    function d:SetLook(enabled)
        look(self, enabled)
        arrow:SetAlpha(enabled and 1 or 0.35)
    end
    return d
end

---------------------------------------------------------------------------------------------
-- Stepper: a number with a minus and a plus button
---------------------------------------------------------------------------------------------

-- s:SetValue(number), s:SetLook(enabled); onChange(number) runs on a click only.
function W.Stepper(parent, min, max, step, onChange)
    local s = CreateFrame("Frame", nil, parent)
    s:SetSize(110, 22)
    local minus, plus = W.Button(s, "-", 26, 22), W.Button(s, "+", 26, 22)
    minus:SetPoint("LEFT", 0, 0)
    plus:SetPoint("RIGHT", 0, 0)
    local text = W.Text(s, "GameFontHighlight", 12, C.text)
    text:SetJustifyH("CENTER")
    text:SetPoint("CENTER", 0, 0)

    local value, enabled = min, true
    local function paint()
        text:SetText(tostring(tonumber(("%.4f"):format(value))))
        text:SetAlpha(enabled and 1 or 0.45)
        minus:SetLook(enabled and value > min)
        plus:SetLook(enabled and value < max)
    end
    local function move(by)
        -- counted in steps from min, so 0.1 added ten times is 1 and not 0.9999
        local steps = math.floor((value - min) / step + 0.5) + by
        local to = math.max(min, math.min(max, min + steps * step))
        if to == value then return end
        value = to
        paint()
        Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        if onChange then onChange(value) end
    end
    minus:SetScript("OnClick", function() move(-1) end)
    plus:SetScript("OnClick", function() move(1) end)
    function s:SetValue(number)
        value = tonumber(number) or min
        paint()
    end
    function s:SetLook(on)
        enabled = on and true or false
        paint()
    end
    s.minus, s.plus = minus, plus
    paint()
    return s
end

---------------------------------------------------------------------------------------------
-- Scroll area with a slim bar
---------------------------------------------------------------------------------------------

-- sf.child holds the content; call sf:SetContentHeight(h) after laying it out.
function W.Scroll(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(10, 10)
    sf:SetScrollChild(child)
    sf.child = child
    sf:EnableMouseWheel(true)

    local bar = CreateFrame("Frame", nil, parent)
    bar:SetWidth(4)
    bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 8, -2)
    bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 8, 2)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(C.sunken[1], C.sunken[2], C.sunken[3], 1)
    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(10) -- wider than it looks, easier to grab
    local thumbTex = thumb:CreateTexture(nil, "ARTWORK")
    thumbTex:SetPoint("TOP")
    thumbTex:SetPoint("BOTTOM")
    thumbTex:SetWidth(4)
    thumbTex:SetColorTexture(0.43, 0.33, 0.20, 1)
    local thumbHover = thumb:CreateTexture(nil, "HIGHLIGHT")
    thumbHover:SetAllPoints(thumbTex)
    thumbHover:SetColorTexture(1, 0.8, 0.45, 0.25)

    local content = 0
    local function range()
        return math.max(0, content - (sf:GetHeight() or 0))
    end
    local function update()
        local r, view, barH = range(), sf:GetHeight() or 0, bar:GetHeight() or 0
        local v = math.max(0, math.min(r, sf:GetVerticalScroll() or 0))
        if v ~= (sf:GetVerticalScroll() or 0) then sf:SetVerticalScroll(v) end
        if r <= 0.5 or barH <= 0 or content <= 0 then
            bar:Hide()
            return
        end
        bar:Show()
        local thumbH = math.max(24, barH * view / content)
        thumb:SetHeight(thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -(barH - thumbH) * (v / r))
    end
    function sf:SetContentHeight(h)
        content = h
        child:SetHeight(math.max(1, h))
        update()
    end
    function sf:ScrollTo(v)
        self:SetVerticalScroll(math.max(0, math.min(range(), v)))
        update()
    end
    sf:SetScript("OnMouseWheel", function(self, delta)
        self:ScrollTo((self:GetVerticalScroll() or 0) - delta * 44)
    end)
    sf:SetScript("OnSizeChanged", function(_, width)
        if width and width > 0 then child:SetWidth(width) end
        update()
    end)
    sf:HookScript("OnShow", update)

    -- dragging the thumb
    thumb:SetScript("OnMouseDown", function(self)
        local _, startY = GetCursorPosition()
        local startV = sf:GetVerticalScroll() or 0
        self:SetScript("OnUpdate", function()
            local _, y = GetCursorPosition()
            local travel = (bar:GetHeight() or 0) - (thumb:GetHeight() or 0)
            if travel > 0 then
                local moved = (startY - y) / (bar:GetEffectiveScale() or 1)
                sf:ScrollTo(startV + moved / travel * range())
            end
        end)
    end)
    local function stop(self) self:SetScript("OnUpdate", nil) end
    thumb:SetScript("OnMouseUp", stop)
    thumb:SetScript("OnHide", stop)
    return sf
end

---------------------------------------------------------------------------------------------
-- Small pieces
---------------------------------------------------------------------------------------------

-- Heading of a block of rows: gold title, a line fading out to the right.
function W.Section(parent, text)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(26)
    local title = W.Text(f, "GameFontNormal", 13, C.gold)
    title:SetPoint("BOTTOMLEFT", 8, 6)
    title:SetText(text)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetTexture(Tex("fade"))
    line:SetVertexColor(C.line[1], C.line[2], C.line[3], 0.8)
    line:SetHeight(1)
    line:SetPoint("LEFT", title, "RIGHT", 10, -1)
    line:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    f.title, f.line = title, line
    return f
end

-- Small round status light; dot:SetColor({ r, g, b }).
function W.Dot(parent, size)
    local dot = parent:CreateTexture(nil, "ARTWORK")
    dot:SetSize(size or 8, size or 8)
    dot:SetTexture(Tex("knob"))
    function dot:SetColor(c) self:SetVertexColor(c[1], c[2], c[3]) end
    return dot
end

-- Small capitals label ("WORKS WITH").
function W.Caption(parent, text)
    local fs = W.Text(parent, "GameFontNormalSmall", 10, C.brass)
    fs:SetText(text)
    return fs
end

-- An icon from the game or from an addon. Game icons have a border that is cut off.
function W.SetIcon(tex, path)
    tex:SetTexture(path)
    if type(path) == "string" and path:lower():find("interface[\\/]icons[\\/]") then
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    else
        tex:SetTexCoord(0, 1, 0, 1)
    end
end
