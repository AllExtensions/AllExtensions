-- Building blocks of the window: rounded plates, buttons, switches, drop-downs, a text box, a
-- scroll area. Plain frames and our own textures only (no Blizzard templates), so nothing here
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

-- A font string from a game font (so every language keeps its own typeface), at our size. Given
-- a width (SetWidth), its text wraps, a word longer than a line too: no text is cut off.
function W.Text(parent, template, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", template or "GameFontHighlight")
    if size then
        local font, _, flags = fs:GetFont()
        if font then fs:SetFont(font, size, flags) end
    end
    if color then fs:SetTextColor(color[1], color[2], color[3], color[4] or 1) end
    fs:SetJustifyH("LEFT")
    fs:SetNonSpaceWrap(true)
    return fs
end

-- The height of one line of text in fs.
function W.LineHeight(fs)
    local text = fs:GetText()
    fs:SetText("X")
    local one = fs:GetStringHeight() or 0
    fs:SetText(text)
    return one
end

-- How much taller than one line the text of fs is: 0 while it fits on one line. The wrapped
-- height is known at once only for a font string with a width of its own (SetWidth), not for
-- one that takes its width from two anchors.
function W.Extra(fs)
    local one = W.LineHeight(fs)
    return math.max(0, math.floor((fs:GetStringHeight() or 0) - one + 0.5))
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
-- o.hollow: no middle piece (outlines); o.color = { r, g, b, a }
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
    local bl = add(0, A, B, 1)
    bl:SetSize(c, c)
    bl:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", inset, inset)
    local br = add(B, 1, B, 1)
    br:SetSize(c, c)
    br:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -inset, inset)
    local bottom = add(A, B, B, 1)
    bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
    left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT")
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    if not o.hollow then
        local mid = add(A, B, A, B)
        mid:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT")
        mid:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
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
-- anchor it; the default is right of the widget. extra: { image = { path, width, height,
-- caption } or a function that returns one, needs = list of texts or a function that returns
-- one, command = typed command }. The image follows the text, under its caption if it has one;
-- the needs and the command are one block at the end, a line for each. Returns a function
-- that builds the tooltip again if it is open on the widget.
function W.Tip(widget, title, text, place, extra)
    local function show(self)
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
        local typed, image = extra and extra.command, extra and extra.image
        if type(image) == "function" then image = image() end
        local started = false
        local function gap()
            if started then GameTooltip:AddLine(" ") end
            started = true
        end
        if body and body ~= "" then
            gap()
            GameTooltip:AddLine(body, 1, 1, 1, true)
        end
        if image then
            gap()
            if image.caption then GameTooltip:AddLine(image.caption, C.textDim[1], C.textDim[2], C.textDim[3]) end
            GameTooltip:AddLine(("|T%s:%d:%d|t"):format(image.path, image.height, image.width))
        end
        local needs = extra and extra.needs
        if type(needs) == "function" then needs = needs() end
        if typed or (needs and #needs > 0) then
            gap()
            for _, need in ipairs(needs or {}) do
                GameTooltip:AddDoubleLine("Needs", need, C.textDim[1], C.textDim[2], C.textDim[3], C.text[1], C.text[2], C.text[3])
            end
            if typed then
                GameTooltip:AddDoubleLine("Command", typed, C.textDim[1], C.textDim[2], C.textDim[3], C.goldSoft[1], C.goldSoft[2], C.goldSoft[3])
            end
        end
        GameTooltip:Show()
        return true
    end
    widget:HookScript("OnEnter", show)
    widget:HookScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    return function()
        if GameTooltip:IsOwned(widget) and not show(widget) then GameTooltip:Hide() end
    end
end

---------------------------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------------------------

-- Text button. w = nil: as wide as its text. b:SetLabel(text), b:SetLook(enabled). size: the
-- size of its text, for a small button inside a list; 12 if nil.
function W.Button(parent, text, w, h, size)
    local b = CreateFrame("Button", nil, parent)
    h = h or 22
    local fill = W.Shape(b, b, Tex("fill4"), { layer = "BACKGROUND", color = C.button })
    local ring = W.Shape(b, b, Tex("ring4"), { layer = "BORDER", hollow = true, color = C.lineSoft })
    local hover = W.Shape(b, b, Tex("fill4"), { layer = "HIGHLIGHT", color = { 1, 0.80, 0.45, 0.10 } })
    hover:SetBlendMode("ADD")
    local label = W.Text(b, "GameFontNormal", size or 12, C.goldSoft)
    label:SetJustifyH("CENTER")
    label:SetPoint("CENTER", 0, 0)
    b.label = label

    local fixed = w
    function b:SetLabel(str)
        label:SetText(str or "")
        local need = math.ceil((label:GetStringWidth() or 0) + (size and 14 or 22))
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
    local y = 3
    for i, option in ipairs(options) do
        local row = MenuRow(i)
        row.key = option.key
        row.text:SetWidth(width - 26)
        row.text:SetText(option.label)
        local c = option.key == current and C.chosenText or C.text
        row.text:SetTextColor(c[1], c[2], c[3])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 3, -y)
        row:SetPoint("RIGHT", -3, 0)
        row:SetHeight(22 + W.Extra(row.text))
        row:Show()
        y = y + row:GetHeight()
    end
    for i = #options + 1, #menu.rows do menu.rows[i]:Hide() end
    menu:SetSize(width, y + 3)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

-- d:SetValue(key) shows that option's label; onPick(key) runs when the player chooses one.
-- options may be a function that returns them, read each time they are needed. w = nil: as
-- wide as its longest label. A label too long for the width wraps and the dropdown grows.
function W.Dropdown(parent, w, options, onPick)
    local given = options
    local function list() return type(given) == "function" and given() or given end
    local d = W.Button(parent, "", w, 22)
    d.label:ClearAllPoints()
    d.label:SetPoint("LEFT", 10, 0)
    d.label:SetJustifyH("LEFT")
    if not w then
        w = 60
        for _, option in ipairs(list()) do
            d.label:SetText(option.label)
            w = math.max(w, math.ceil(d.label:GetStringWidth() or 0) + 36)
        end
        d.label:SetText("")
    end
    d.label:SetWidth(w - 36)
    d:SetSize(w, 22)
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
        local options = list()
        local text = options[1] and options[1].label or ""
        for _, option in ipairs(options) do
            if option.key == key then text = option.label end
        end
        self.label:SetText(text)
        self:SetSize(w, 22 + W.Extra(self.label))
    end
    d:SetScript("OnClick", function(self)
        W.OpenMenu(self, list(), value, function(key)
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
-- Window: plate, edge and close button; the player drags it, Escape closes it
---------------------------------------------------------------------------------------------

-- Built hidden. onMoved() runs after the player dragged it. f.close is the close button.
function W.Window(name, w, h, strata, onMoved)
    local f = CreateFrame("Frame", name, UIParent)
    f:Hide()
    f:SetSize(w, h)
    f:SetFrameStrata(strata)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        onMoved()
    end)
    tinsert(UISpecialFrames, name) -- Escape closes it

    W.Shape(f, f, Tex("fill4"), { layer = "BACKGROUND", sub = -8, color = C.window })
    W.Shape(f, f, Tex("ring4"), { layer = "BORDER", sub = 7, hollow = true, color = C.line })
    local close = W.IconButton(f, "close", 26, 12)
    close:SetPoint("TOPRIGHT", -12, -12)
    close:SetScript("OnClick", function() f:Hide() end)
    W.Tip(close, _G.CLOSE or "Close", nil, function(tooltip, self) tooltip:SetOwner(self, "ANCHOR_TOP") end)
    f.close = close
    return f
end

---------------------------------------------------------------------------------------------
-- Text boxes: one line
---------------------------------------------------------------------------------------------

-- A box on a sunken plate. It takes the keyboard only when clicked and gives it back on
-- Escape, Enter and when hidden (a hidden box that has the keyboard keeps the keys from the
-- game). Returns the box and its ring.
local function Box(parent, w)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(w, T.size.inputH)
    box:SetAutoFocus(false)
    box:SetFontObject(_G.GameFontHighlight)
    local font, _, flags = box:GetFont()
    if font then box:SetFont(font, 12, flags) end
    box:SetTextColor(C.text[1], C.text[2], C.text[3])
    W.Shape(box, box, Tex("fill4"), { layer = "BACKGROUND", color = C.sunken })
    local ring = W.Shape(box, box, Tex("ring4"), { layer = "BORDER", hollow = true, color = C.lineSoft })
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnHide", box.ClearFocus)
    return box, ring
end

local function Ring(box, ring)
    local c = box:HasFocus() and C.line or C.lineSoft
    ring:SetColor(c[1], c[2], c[3], c[4])
end

-- For a search. hint: grey text while it is empty; onChange(text) runs on every change.
function W.Input(parent, w, hint, onChange)
    local box, ring = Box(parent, w)
    box:SetTextInsets(28, 26, 0, 0)
    box:SetMaxLetters(60)
    local glyph = box:CreateTexture(nil, "ARTWORK")
    glyph:SetSize(14, 14)
    glyph:SetPoint("LEFT", 9, 0)
    glyph:SetTexture(Tex("search"))
    -- one line, the only text that cannot wrap: the offline tests check that it fits
    local grey = W.Text(box, "GameFontHighlight", 12, C.textDim)
    grey:SetPoint("LEFT", 28, 0)
    grey:SetWidth(w - 54)
    grey:SetWordWrap(false)
    grey:SetText(hint)
    box.hint = grey

    local clear = CreateFrame("Button", nil, box)
    clear:SetSize(22, 22)
    clear:SetPoint("RIGHT", -2, 0)
    local cross = clear:CreateTexture(nil, "ARTWORK")
    cross:SetSize(10, 10)
    cross:SetPoint("CENTER")
    cross:SetTexture(Tex("close"))
    cross:SetVertexColor(C.textDim[1], C.textDim[2], C.textDim[3])
    clear:SetScript("OnEnter", function() cross:SetVertexColor(C.accent[1], C.accent[2], C.accent[3]) end)
    clear:SetScript("OnLeave", function() cross:SetVertexColor(C.textDim[1], C.textDim[2], C.textDim[3]) end)
    clear:SetScript("OnClick", function()
        box:ClearFocus()
        box:SetText("")
    end)
    box.clear = clear

    local function paint()
        local focused, empty = box:HasFocus() and true or false, box:GetText() == ""
        grey:SetShown(empty and not focused)
        clear:SetShown(not empty)
        Ring(box, ring)
        local g = focused and C.accent or C.textDim
        glyph:SetVertexColor(g[1], g[2], g[3])
    end
    box:SetScript("OnEditFocusGained", paint)
    box:SetScript("OnEditFocusLost", paint)
    box:SetScript("OnTextChanged", function(self)
        paint()
        if onChange then onChange(self:GetText()) end
    end)
    paint()
    return box
end

-- For a text to copy, such as a link. It is shown whole: it wraps, inside a word too, and the
-- plate grows. The player cannot change it, and a click selects all of it so that Ctrl+C
-- copies it. copy:SetValue(text); copy.box is the edit box that holds the text.
function W.CopyBox(parent, w)
    local copy = CreateFrame("Frame", nil, parent)
    copy:SetSize(w, T.size.inputH)
    W.Shape(copy, copy, Tex("fill4"), { layer = "BACKGROUND", color = C.sunken })
    local ring = W.Shape(copy, copy, Tex("ring4"), { layer = "BORDER", hollow = true, color = C.lineSoft })
    local text = W.Text(copy, "GameFontHighlight", 12, C.text)
    text:SetPoint("LEFT", 9, 0)
    text:SetWidth(w - 18)
    local selection = copy:CreateTexture(nil, "ARTWORK")
    selection:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.25)
    selection:SetPoint("TOPLEFT", text, "TOPLEFT", -2, 1)
    selection:SetPoint("BOTTOMLEFT", text, "BOTTOMLEFT", -2, -1)

    -- An edit box shows one line: the player sees the text above, this box holds the selection.
    local box = CreateFrame("EditBox", nil, copy)
    box:SetAllPoints()
    box:SetAutoFocus(false)
    box:SetFontObject(_G.GameFontHighlight)
    box:SetAlpha(0)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnHide", box.ClearFocus)
    local value = ""
    local function paint()
        selection:SetShown(box:HasFocus() and value ~= "")
        Ring(box, ring)
    end
    function copy:SetValue(str)
        value = str or ""
        text:SetText(value)
        box:SetText(value)
        box:SetCursorPosition(0)
        if box:HasFocus() then box:HighlightText() end
        selection:SetWidth(math.ceil(math.min(text:GetUnboundedStringWidth() or 0, w - 18)) + 4)
        self:SetHeight(T.size.inputH + W.Extra(text))
        paint()
    end
    box:SetScript("OnTextChanged", function(self, typed)
        if typed and self:GetText() ~= value then
            self:SetText(value)
            self:HighlightText()
        end
    end)
    box:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
        paint()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        self:HighlightText(0, 0)
        self:SetCursorPosition(0)
        paint()
    end)
    -- the click that gave it the keyboard also placed the cursor
    box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
    copy.box, copy.text = box, text
    paint()
    return copy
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

-- A chevron right of title, for a heading that folds what stands under it, and a button over
-- both: a click calls onClick. The button reaches from the top left of frame to 6 right of the
-- chevron, and pad above and below. chevron:SetFolded(on) turns it from down (shown) to right
-- (hidden). size: 12 if nil.
function W.FoldChevron(frame, title, onClick, size, pad)
    local chevron = frame:CreateTexture(nil, "OVERLAY")
    chevron:SetSize(size or 12, size or 12)
    chevron:SetTexture(Tex("chevron"))
    chevron:SetPoint("LEFT", title, "RIGHT", 6, 0)
    local hit = CreateFrame("Button", nil, frame)
    hit:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, pad or 0)
    hit:SetPoint("BOTTOMRIGHT", chevron, "BOTTOMRIGHT", 6, -(pad or 0))
    local function paint(bright)
        local c = bright and C.chosenText or C.accent
        chevron:SetVertexColor(c[1], c[2], c[3])
    end
    paint(false)
    hit:SetScript("OnEnter", function() paint(true) end)
    hit:SetScript("OnLeave", function() paint(false) end)
    hit:SetScript("OnClick", onClick)
    function chevron:SetFolded(on) self:SetRotation(on and math.pi / 2 or 0) end
    return chevron, hit
end

-- Heading of a block of rows: gold title. f:Fit(width, right) sets its width and keeps right
-- free at its right end. A title too long for one line there wraps and the heading grows.
function W.Section(parent, text)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(26)
    local title = W.Text(f, "GameFontNormal", 13, C.gold)
    title:SetPoint("BOTTOMLEFT", 8, 6)
    title:SetText(text)
    f.title = title

    -- A chevron right of the title; a click on it or on the title calls onClick. Call it
    -- before Fit.
    function f:MakeFoldable(onClick)
        self.foldable = true
        self.chevron, self.hit = W.FoldChevron(self, title, onClick)
    end
    function f:SetFolded(on)
        if self.chevron then self.chevron:SetFolded(on) end
    end
    function f:Fit(width, right)
        self:SetWidth(width)
        local room = width - 16 - (right or 0) - (self.foldable and 24 or 0)
        if (title:GetStringWidth() or 0) <= room then return end
        title:SetWidth(room)
        self:SetHeight(26 + W.Extra(title))
    end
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
