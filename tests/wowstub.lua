-- A stand-in for the game client, enough to load AllExtensions outside the game and walk
-- through its window. It is strict on purpose: calling a widget method that the game does not
-- have, or passing nil where the game wants a number, is an error here too. So a typo fails
-- the tests instead of showing up in the game.
--
-- What it cannot tell: how things look, and whether another addon's internals still match.

local stub = {
    loaded = {},      -- addon name -> true (loaded)
    installed = {},   -- addon name -> true (another addon in the AddOns folder; the game loads it at login)
    disabled = {},    -- addon name -> true (turned off in the game's AddOns list)
    folders = {},     -- addon name -> a real folder of this repository (the runner fills it in)
    private = {},     -- addon name -> the private table its files share
    meta = {},        -- addon name -> { Version = "...", IconTexture = "..." }; wins over a folder's TOC
    cvars = {},
    money = 0,
    now = 1000,       -- GetTime()
    clock = 1700000000, -- time()
    keys = {},        -- ALT / CTRL / SHIFT -> true while "held"
    errors = {},      -- what reached the error handler
    reloads = 0,
    sounds = 0,
    undefined = {},   -- globals read that do not exist here (reviewed by the runner)
    frames = {},
    timers = {},
    slash = {},       -- commands sent to another addon's slash handler
    class = "MAGE",
    level = 30,
    npcNames = {},
}
_G.WowStub = stub

local unpack = unpack

---------------------------------------------------------------------------------------------
-- The contract: a module's hooks, timers and events go through its feature's handle, so the
-- core can cut them when the feature is off. The game cannot refuse a direct call; this
-- stand-in writes it down (stub.bypassed), and the runner fails on it.
---------------------------------------------------------------------------------------------

stub.bypassed = {} -- "<addon folder>: <what it called>" -> true

-- level: how far up the caller of the stand-in's function is (2: the code that called it).
local function direct(what, level)
    local info = debug.getinfo((level or 2) + 1, "S")
    local addon = info and tostring(info.source):match("^@([^\\/]+)[\\/]")
    if addon and addon ~= "AllExtensions" then stub.bypassed[addon .. ": " .. what] = true end
end

---------------------------------------------------------------------------------------------
-- Argument checks
---------------------------------------------------------------------------------------------

local function num(v, what)
    if type(v) ~= "number" then error(what .. ": number expected, got " .. type(v), 3) end
end

local function numOrNil(v, what)
    if v ~= nil and type(v) ~= "number" then error(what .. ": number expected, got " .. type(v), 3) end
end

local POINTS = { TOPLEFT = 1, TOP = 1, TOPRIGHT = 1, LEFT = 1, CENTER = 1, RIGHT = 1, BOTTOMLEFT = 1, BOTTOM = 1, BOTTOMRIGHT = 1 }
local LAYERS = { BACKGROUND = 1, BORDER = 1, ARTWORK = 1, OVERLAY = 1, HIGHLIGHT = 1 }
local STRATA = { BACKGROUND = 1, LOW = 1, MEDIUM = 1, HIGH = 1, DIALOG = 1, FULLSCREEN = 1, FULLSCREEN_DIALOG = 1, TOOLTIP = 1 }
local SCRIPTS = {}
for name in ("OnShow OnHide OnEvent OnUpdate OnClick OnEnter OnLeave OnMouseDown OnMouseUp OnMouseWheel OnDragStart "
    .. "OnDragStop OnSizeChanged OnValueChanged OnTextChanged OnEscapePressed OnEnterPressed PostClick PreClick "
    .. "OnDoubleClick OnVerticalScroll OnScrollRangeChanged OnTooltipCleared OnKeyDown OnKeyUp OnReceiveDrag "
    .. "OnHyperlinkClick OnHyperlinkEnter OnHyperlinkLeave OnEditFocusLost OnEditFocusGained OnChar OnLoad"):gmatch("%S+") do
    SCRIPTS[name] = true
end

---------------------------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------------------------

local function class(parent)
    local c = {}
    c.__index = c
    if parent then setmetatable(c, { __index = parent }) end
    return c
end

local Region = class()
local function isRegion(v) return type(v) == "table" and v._isRegion end

-- Layout. Where a region sits follows from its anchors, as in the game: stub.Rect(region)
-- returns left, bottom, width, height with the origin at the screen's bottom-left corner.
-- Results are kept until anything that can move things changes (touch()).
local layoutGen = 0
local function touch() layoutGen = layoutGen + 1 end

local function pointXY(region, point)
    local left, bottom, w, h = stub.Rect(region)
    local x = point:find("LEFT") and left or point:find("RIGHT") and left + w or left + w / 2
    local y = point:find("TOP") and bottom + h or point:find("BOTTOM") and bottom or bottom + h / 2
    return x, y
end

function stub.Rect(r)
    local known = r._rect
    if known and known[1] == layoutGen then return known[2], known[3], known[4], known[5] end
    r._rect = { layoutGen, 0, 0, r._w or 0, r._h or 0 } -- so a loop of anchors ends
    local left, bottom, w, h
    local parent = r._parent
    if parent and parent._type == "ScrollFrame" and parent._scrollChild == r then
        local pl, pb, _, ph = stub.Rect(parent)
        w, h = r._w or 0, r._h or 0
        left, bottom = pl, pb + ph - h + (parent._scroll or 0)
    else
        w, h = r._w, r._h
        local xs, ys = {}, {}
        for point, p in pairs(r._points) do
            local ax, ay = pointXY(p[1] or UIParent, p[2])
            local hx = point:find("LEFT") and "LEFT" or point:find("RIGHT") and "RIGHT" or "CENTER"
            local vy = point:find("TOP") and "TOP" or point:find("BOTTOM") and "BOTTOM" or "MIDDLE"
            xs[hx], ys[vy] = ax + p[3], ay + p[4]
        end
        if xs.LEFT and xs.RIGHT then w = xs.RIGHT - xs.LEFT end
        if ys.TOP and ys.BOTTOM then h = ys.TOP - ys.BOTTOM end
        if r._type == "FontString" then
            if not w or w <= 0 then w = r:GetUnboundedStringWidth() end
            if not h or h <= 0 then h = r:_linesFor(w) * r:GetLineHeight() end
        end
        w, h = w or 0, h or 0
        left = xs.LEFT or (xs.RIGHT and xs.RIGHT - w) or (xs.CENTER and xs.CENTER - w / 2) or 0
        bottom = ys.BOTTOM or (ys.TOP and ys.TOP - h) or (ys.MIDDLE and ys.MIDDLE - h / 2) or 0
    end
    r._rect = { layoutGen, left, bottom, w, h }
    return left, bottom, w, h
end

function Region:SetPoint(point, a, b, c, d)
    if not POINTS[point] then error("SetPoint: bad point " .. tostring(point), 2) end
    -- (point), (point, x, y), (point, relativeTo), (point, relativeTo, relPoint), (.., x, y)
    local rel, relPoint, x, y
    if type(a) == "number" then
        x, y = a, b
        num(b, "SetPoint y")
    else
        rel, relPoint = a, b
        if rel ~= nil and not isRegion(rel) then error("SetPoint: relativeTo is not a region (" .. type(rel) .. ")", 2) end
        if type(relPoint) == "number" then
            x, y, relPoint = relPoint, c, nil
            num(y, "SetPoint y")
        else
            if relPoint ~= nil and not POINTS[relPoint] then error("SetPoint: bad relative point " .. tostring(relPoint), 2) end
            x, y = c, d
            numOrNil(x, "SetPoint x")
            numOrNil(y, "SetPoint y")
        end
    end
    self._points[point] = { rel or self._parent, relPoint or point, x or 0, y or 0 }
    touch()
end
function Region:ClearAllPoints() self._points = {} touch() end
function Region:SetAllPoints(other)
    if other ~= nil and not isRegion(other) then error("SetAllPoints: not a region", 2) end
    self._points = { TOPLEFT = { other or self._parent, "TOPLEFT", 0, 0 }, BOTTOMRIGHT = { other or self._parent, "BOTTOMRIGHT", 0, 0 } }
    touch()
end
function Region:GetPoint()
    for point, p in pairs(self._points) do return point, p[1], p[2], p[3], p[4] end
end
function Region:GetNumPoints() local n = 0 for _ in pairs(self._points) do n = n + 1 end return n end
function Region:SetSize(w, h) num(w, "SetSize width") num(h, "SetSize height") self._w, self._h = w, h touch() self:_sized() end
function Region:SetWidth(w) num(w, "SetWidth") self._w = w touch() self:_sized() end
function Region:SetHeight(h) num(h, "SetHeight") self._h = h touch() self:_sized() end
function Region:_sized() end
function Region:GetWidth() local _, _, w = stub.Rect(self) return w end
function Region:GetHeight() local _, _, _, h = stub.Rect(self) return h end
function Region:GetSize() local _, _, w, h = stub.Rect(self) return w, h end
-- positions are in the frame's own scale, as in the game
function Region:GetLeft() local l = stub.Rect(self) return l / self:GetEffectiveScale() end
function Region:GetRight() local l, _, w = stub.Rect(self) return (l + w) / self:GetEffectiveScale() end
function Region:GetTop() local _, b, _, h = stub.Rect(self) return (b + h) / self:GetEffectiveScale() end
function Region:GetBottom() local _, b = stub.Rect(self) return b / self:GetEffectiveScale() end
function Region:GetCenter()
    local l, b, w, h = stub.Rect(self)
    local s = self:GetEffectiveScale()
    return (l + w / 2) / s, (b + h / 2) / s
end
function Region:GetParent() return self._parent end
function Region:GetName() return self._name end
function Region:GetObjectType() return self._type end
function Region:IsObjectType(t) return self._type == t end
function Region:SetAlpha(a) num(a, "SetAlpha") self._alpha = a end
function Region:GetAlpha() return self._alpha or 1 end
function Region:GetScale() return self._scale or 1 end
function Region:GetEffectiveScale() return (self._scale or 1) * (self._parent and self._parent:GetEffectiveScale() or 1) end
function Region:IsMouseOver() return self._mouseOver or false end
function Region:IsShown() return self._shown end
function Region:IsVisible()
    local f = self
    while f do
        if not f._shown then return false end
        f = f._parent
    end
    return true
end
function Region:Show() self:SetShown(true) end
function Region:Hide() self:SetShown(false) end
function Region:SetShown(shown)
    if type(shown) ~= "boolean" and shown ~= nil then error("SetShown: boolean expected, got " .. type(shown), 2) end
    shown = shown and true or false
    if self._shown == shown then return end
    local wasVisible = self:IsVisible()
    self._shown = shown
    local isVisible = self:IsVisible()
    if wasVisible ~= isVisible then self:_visibility(isVisible) end
end
function Region:_visibility() end
function Region:SetDrawLayer(layer, sub) if not LAYERS[layer] then error("bad draw layer " .. tostring(layer), 2) end numOrNil(sub, "sublevel") end
function Region:GetDrawLayer() return self._layer or "ARTWORK", 0 end
function Region:SetParent(p) self._parent = p touch() end
function Region:SetIgnoreParentAlpha() end
function Region:SetIgnoreParentScale() end

-- Textures ---------------------------------------------------------------------------------
local Texture = class(Region)
function Texture:SetTexture(path, ...)
    if path ~= nil and type(path) ~= "string" and type(path) ~= "number" then error("SetTexture: path expected, got " .. type(path), 2) end
    self._texture = path
end
function Texture:GetTexture() return self._texture end
function Texture:SetAtlas(atlas) self._texture = atlas end
function Texture:SetColorTexture(r, g, b, a)
    num(r, "SetColorTexture r") num(g, "SetColorTexture g") num(b, "SetColorTexture b") numOrNil(a, "SetColorTexture a")
    self._texture, self._colorTex = "color", { r, g, b, a or 1 }
end
function Texture:SetVertexColor(r, g, b, a) num(r, "SetVertexColor r") num(g, "SetVertexColor g") num(b, "SetVertexColor b") numOrNil(a, "SetVertexColor a") self._vc = { r, g, b, a or 1 } end
function Texture:GetVertexColor() local c = self._vc or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end
function Texture:SetTexCoord(...)
    local n = select("#", ...)
    if n ~= 4 and n ~= 8 then error("SetTexCoord: 4 or 8 numbers, got " .. n, 2) end
    for i = 1, n do num((select(i, ...)), "SetTexCoord") end
    self._coords = { ... }
end
function Texture:GetTexCoord() return unpack(self._coords or { 0, 1, 0, 1 }) end
function Texture:SetBlendMode(mode)
    if mode ~= "ADD" and mode ~= "BLEND" and mode ~= "DISABLE" and mode ~= "ALPHAKEY" and mode ~= "MOD" then error("bad blend mode " .. tostring(mode), 2) end
    self._blend = mode
end
function Texture:SetDesaturated(on) self._desat = on and true or false end
function Texture:IsDesaturated() return self._desat or false end
function Texture:SetRotation(r) num(r, "SetRotation") self._rot = r end
function Texture:GetRotation() return self._rot or 0 end
function Texture:AddMaskTexture() end
function Texture:SetHorizTile() end
function Texture:SetVertTile() end
function Texture:SetSnapToPixelGrid() end
function Texture:SetTexelSnappingBias() end

-- Font strings -----------------------------------------------------------------------------
local FontString = class(Region)
function FontString:SetText(text)
    if text ~= nil and type(text) ~= "string" and type(text) ~= "number" then error("SetText: string expected, got " .. type(text), 2) end
    self._text = text ~= nil and tostring(text) or nil
    touch()
end
function FontString:SetFormattedText(fmt, ...) self._text = fmt:format(...) touch() end
function FontString:GetText() return self._text end
function FontString:SetFont(font, size, flags)
    if type(font) ~= "string" then error("SetFont: font path expected, got " .. type(font), 2) end
    num(size, "SetFont size")
    self._font, self._fontSize, self._fontFlags = font, size, flags
    touch()
    return true
end
function FontString:GetFont() return self._font or "Fonts\\FRIZQT__.TTF", self._fontSize or 12, self._fontFlags or "" end
function FontString:SetFontObject() end
function FontString:GetFontObject() return _G.GameFontNormal end
function FontString:SetTextColor(r, g, b, a) num(r, "SetTextColor r") num(g, "SetTextColor g") num(b, "SetTextColor b") numOrNil(a, "SetTextColor a") self._color = { r, g, b, a or 1 } end
function FontString:GetTextColor() local c = self._color or { 1, 1, 1, 1 } return c[1], c[2], c[3], c[4] end
function FontString:SetJustifyH(j)
    if j ~= "LEFT" and j ~= "CENTER" and j ~= "RIGHT" then error("bad JustifyH " .. tostring(j), 2) end
    self._justifyH = j
end
function FontString:SetJustifyV(j) if j ~= "TOP" and j ~= "MIDDLE" and j ~= "BOTTOM" then error("bad JustifyV " .. tostring(j), 2) end end
function FontString:SetWordWrap(on) self._wrap = on and true or false touch() end
function FontString:CanWordWrap() return self._wrap ~= false end
function FontString:SetNonSpaceWrap(on) self._nonSpace = on and true or false touch() end
function FontString:CanNonSpaceWrap() return self._nonSpace or false end
function FontString:SetIndentedWordWrap() end
function FontString:SetSpacing(s) num(s, "SetSpacing") end
function FontString:SetMaxLines(n) num(n, "SetMaxLines") self._maxLines = n touch() end
function FontString:GetMaxLines() return self._maxLines or 0 end
function FontString:SetShadowColor() end
function FontString:SetShadowOffset() end
-- The text as it is drawn: without the game's codes, and || as one |.
local function plain(text)
    return (tostring(text or ""):gsub("||", "\1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("\1", "|"))
end
-- Text widths, per character and per unit of font size: Georgia's, from " " to "~" and a few
-- more. FONT_FACTOR widens them to the game's font. It was measured in a screenshot of the
-- game: texts of sizes 10 to 22 were 0.93 to 1.16 times as wide as in Georgia.
stub.FONT_FACTOR = 1.18
local WIDTHS = {}
do
    local ascii = {
        0.241, 0.331, 0.412, 0.643, 0.61, 0.817, 0.71, 0.215, 0.375, 0.375, 0.472, 0.643, 0.27, 0.374, 0.27, 0.469,
        0.614, 0.43, 0.559, 0.552, 0.565, 0.528, 0.566, 0.502, 0.596, 0.566, 0.313, 0.313, 0.643, 0.643, 0.643, 0.479,
        0.929, 0.671, 0.654, 0.642, 0.749, 0.653, 0.599, 0.725, 0.815, 0.39, 0.518, 0.694, 0.604, 0.927, 0.767, 0.744,
        0.61, 0.744, 0.702, 0.561, 0.619, 0.756, 0.667, 0.976, 0.71, 0.615, 0.602, 0.375, 0.469, 0.375, 0.643, 0.643,
        0.5, 0.504, 0.56, 0.454, 0.574, 0.483, 0.325, 0.509, 0.582, 0.293, 0.292, 0.536, 0.286, 0.881, 0.591, 0.539,
        0.571, 0.56, 0.41, 0.432, 0.345, 0.575, 0.497, 0.737, 0.505, 0.492, 0.444, 0.43, 0.375, 0.43, 0.643,
    }
    for i, w in ipairs(ascii) do WIDTHS[string.char(31 + i)] = w end
    WIDTHS["·"], WIDTHS["–"], WIDTHS["—"], WIDTHS["…"] = 0.279, 0.643, 0.857, 0.807
end
local CHAR = "[%z\1-\127\194-\244][\128-\191]*" -- one UTF-8 character

-- The width of text in the game's font, as near as this stand-in knows it.
function stub.GameWidth(text, size)
    local w = 0
    for ch in text:gmatch(CHAR) do w = w + (WIDTHS[ch] or 0.6) end
    return w * size * stub.FONT_FACTOR
end
local function measure(text, size)
    -- stub.Measure: other metrics, set by tests\render.py (the real font) and by the tests
    if stub.Measure then return stub.Measure(text, size) end
    return stub.GameWidth(text, size)
end
function FontString:GetUnboundedStringWidth()
    return measure(plain(self._text), self._fontSize or 12)
end
function FontString:GetStringWidth()
    local w = self:GetUnboundedStringWidth()
    if self._w and self._w > 0 and w > self._w then return self._w end
    return w
end
function FontString:GetWrappedWidth() return self:GetStringWidth() end
-- Lines as the game breaks them: at a space, before a word that does not fit. A word wider
-- than a line is broken between letters with SetNonSpaceWrap(true), otherwise cut off.
-- Returns the number of lines and whether a word was cut off.
function FontString:_layout(width)
    local size, lines, cut = self._fontSize or 12, 0, false
    if width and width > 0 then width = width + 0.01 end -- a text measured as a whole fits its own width
    for part in (plain(self._text) .. "\n"):gmatch("(.-)\n") do
        if self._wrap == false or not width or width <= 0 then
            lines = lines + 1
        else
            local n, used, space = 1, 0, measure(" ", size)
            for word in part:gmatch("%S+") do
                local w = measure(word, size)
                if used > 0 and used + space + w > width then n, used = n + 1, 0 end
                if used == 0 and w > width then
                    if self._nonSpace then
                        local piece = ""
                        for ch in word:gmatch(CHAR) do
                            if piece ~= "" and measure(piece .. ch, size) > width then
                                n, piece = n + 1, ch
                            else
                                piece = piece .. ch
                            end
                        end
                        used = measure(piece, size)
                    else
                        cut, used = true, width
                    end
                else
                    used = used + (used > 0 and space or 0) + w
                end
            end
            lines = lines + n
        end
    end
    return math.max(1, lines), cut
end
function FontString:_linesFor(width)
    local lines = self:_layout(width)
    if self._maxLines and self._maxLines > 0 then lines = math.min(lines, self._maxLines) end
    return lines
end
function FontString:GetNumLines() return self:_linesFor(self._w) end
function FontString:GetStringHeight() return self:GetNumLines() * ((self._fontSize or 12) + 2) end
function FontString:GetLineHeight() return (self._fontSize or 12) + 2 end
-- Cut off: one line wider than its width, a word wider than a line, more lines than allowed or
-- than its height holds.
function FontString:IsTruncated()
    local _, _, w = stub.Rect(self)
    if self._wrap == false then return w > 0 and self:GetUnboundedStringWidth() > w + 0.01 end
    local lines, cut = self:_layout(w)
    if cut or (self._maxLines and self._maxLines > 0 and lines > self._maxLines) then return true end
    return self._h ~= nil and self._h > 0 and lines * self:GetLineHeight() > self._h + 0.5
end

-- Frames -----------------------------------------------------------------------------------
local Frame = class(Region)
function Frame:_visibility(visible)
    local script = self._scripts[visible and "OnShow" or "OnHide"]
    if script then script(self) end
    for _, child in ipairs(self._children) do
        if child._shown then child:_visibility(visible) end
    end
end
function Frame:_sized()
    local script = self._scripts.OnSizeChanged
    -- The laid-out size, as in the game: a frame sized by two anchors has no _w of its own.
    if script then script(self, self:GetWidth(), self:GetHeight()) end
end
function Frame:SetScript(name, fn)
    if not SCRIPTS[name] then error("SetScript: unknown script " .. tostring(name), 2) end
    if fn ~= nil and type(fn) ~= "function" then error("SetScript: function expected, got " .. type(fn), 2) end
    self._scripts[name] = fn
end
function Frame:GetScript(name) return self._scripts[name] end
function Frame:HasScript(name) return SCRIPTS[name] or false end
function Frame:HookScript(name, fn)
    direct("HookScript")
    if not SCRIPTS[name] then error("HookScript: unknown script " .. tostring(name), 2) end
    if type(fn) ~= "function" then error("HookScript: function expected", 2) end
    local old = self._scripts[name]
    self._scripts[name] = old and function(...) old(...) fn(...) end or fn
end
function Frame:RegisterEvent(event)
    direct("RegisterEvent")
    if type(event) ~= "string" then error("RegisterEvent: string expected", 2) end
    self._events[event] = true
end
function Frame:RegisterUnitEvent(event) direct("RegisterUnitEvent") self._events[event] = true end
function Frame:UnregisterEvent(event) self._events[event] = nil end
function Frame:UnregisterAllEvents() self._events = {} end
function Frame:IsEventRegistered(event) return self._events[event] or false end
function Frame:CreateTexture(name, layer, template, sub)
    if layer ~= nil and not LAYERS[layer] then error("CreateTexture: bad layer " .. tostring(layer), 2) end
    numOrNil(sub, "CreateTexture sublevel")
    if sub and (sub < -8 or sub > 7) then error("CreateTexture: sublevel out of range " .. sub, 2) end
    local t = stub.NewRegion(Texture, "Texture", name, self, layer)
    t._sub = sub or 0
    return t
end
function Frame:CreateMaskTexture() return stub.NewRegion(Texture, "MaskTexture", nil, self) end
function Frame:CreateFontString(name, layer, template)
    if layer ~= nil and not LAYERS[layer] then error("CreateFontString: bad layer " .. tostring(layer), 2) end
    if template ~= nil and not _G[template] then error("CreateFontString: unknown font " .. tostring(template), 2) end
    return stub.NewRegion(FontString, "FontString", name, self, layer)
end
function Frame:SetFrameStrata(s) if not STRATA[s] then error("bad strata " .. tostring(s), 2) end self._strata = s end
function Frame:GetFrameStrata() return self._strata or "MEDIUM" end
function Frame:SetFrameLevel(l) num(l, "SetFrameLevel") self._level = l end
function Frame:GetFrameLevel() return self._level or 1 end
function Frame:SetToplevel() end
function Frame:SetFixedFrameStrata() end
function Frame:SetFixedFrameLevel() end
function Frame:Raise() end
function Frame:Lower() end
function Frame:EnableMouse(on) self._mouse = on and true or false end
function Frame:IsMouseEnabled() return self._mouse or false end
function Frame:SetMouseClickEnabled() end
function Frame:SetMouseMotionEnabled() end
function Frame:EnableMouseWheel() end
function Frame:EnableKeyboard() end
function Frame:SetPropagateKeyboardInput() end
function Frame:SetMovable() end
function Frame:SetResizable() end
function Frame:SetUserPlaced() end
function Frame:RegisterForDrag() end
function Frame:StartMoving() end
function Frame:StopMovingOrSizing() end
function Frame:SetClampedToScreen() end
function Frame:SetClipsChildren() end
function Frame:SetHitRectInsets() end
function Frame:SetID(id) self._id = id end
function Frame:GetID() return self._id or 0 end
function Frame:SetScale(s) num(s, "SetScale") if s <= 0 then error("SetScale: must be above 0", 2) end self._scale = s touch() end
function Frame:GetChildren() return unpack(self._children) end
function Frame:GetNumChildren() return #self._children end
function Frame:GetRegions() return unpack(self._regions) end
function Frame:SetAttribute(k, v) self._attributes[k] = v end
function Frame:GetAttribute(k) return self._attributes[k] end
function Frame:SetBackdrop(b) if b ~= nil and type(b) ~= "table" then error("SetBackdrop: table expected", 2) end end
function Frame:ClearBackdrop() end
function Frame:SetBackdropColor(r, g, b, a) num(r, "SetBackdropColor r") num(g, "SetBackdropColor g") num(b, "SetBackdropColor b") numOrNil(a, "SetBackdropColor a") end
function Frame:SetBackdropBorderColor(r, g, b, a) num(r, "SetBackdropBorderColor r") num(g, "SetBackdropBorderColor g") num(b, "SetBackdropBorderColor b") numOrNil(a, "SetBackdropBorderColor a") end

local Button = class(Frame)
function Button:SetText(t) self._text = t end
function Button:GetText() return self._text end
function Button:SetFontString(fs) self._fontString = fs end
function Button:GetFontString() return self._fontString end
function Button:SetNormalFontObject() end
function Button:SetHighlightFontObject() end
function Button:SetDisabledFontObject() end
local function texSlot(key)
    return function(self, tex, mode)
        if type(tex) == "table" then self[key] = tex return end
        local t = self[key] or stub.NewRegion(Texture, "Texture", nil, self)
        t:SetTexture(tex)
        self[key] = t
    end, function(self) return self[key] end
end
Button.SetNormalTexture, Button.GetNormalTexture = texSlot("_normalTex")
Button.SetPushedTexture, Button.GetPushedTexture = texSlot("_pushedTex")
Button.SetHighlightTexture, Button.GetHighlightTexture = texSlot("_highlightTex")
Button.SetDisabledTexture, Button.GetDisabledTexture = texSlot("_disabledTex")
function Button:RegisterForClicks() end
function Button:SetPushedTextOffset() end
function Button:SetMotionScriptsWhileDisabled() end
function Button:LockHighlight() end
function Button:UnlockHighlight() end
function Button:SetButtonState() end
function Button:GetButtonState() return "NORMAL" end
function Button:Enable() self._disabled = false end
function Button:Disable() self._disabled = true end
function Button:SetEnabled(on)
    if type(on) ~= "boolean" then error("SetEnabled: boolean expected, got " .. type(on), 2) end
    self._disabled = not on
end
function Button:IsEnabled() return not self._disabled end
function Button:Click(button)
    if self._disabled then return end
    local pre, on, post = self._scripts.PreClick, self._scripts.OnClick, self._scripts.PostClick
    if pre then pre(self, button or "LeftButton", false) end
    if on then on(self, button or "LeftButton", false) end
    if post then post(self, button or "LeftButton", false) end
end

local CheckButton = class(Button)
function CheckButton:SetChecked(on) self._checked = on and true or false end
function CheckButton:GetChecked() return self._checked or false end
CheckButton.SetCheckedTexture, CheckButton.GetCheckedTexture = texSlot("_checkedTex")
CheckButton.SetDisabledCheckedTexture, CheckButton.GetDisabledCheckedTexture = texSlot("_disabledCheckedTex")

local ScrollFrame = class(Frame)
function ScrollFrame:SetScrollChild(child) if not isRegion(child) then error("SetScrollChild: frame expected", 2) end self._scrollChild = child touch() end
function ScrollFrame:GetScrollChild() return self._scrollChild end
function ScrollFrame:SetVerticalScroll(v) num(v, "SetVerticalScroll") self._scroll = v touch() end
function ScrollFrame:GetVerticalScroll() return self._scroll or 0 end
function ScrollFrame:GetVerticalScrollRange()
    return math.max(0, (self._scrollChild and self._scrollChild:GetHeight() or 0) - self:GetHeight())
end
function ScrollFrame:SetHorizontalScroll() end
function ScrollFrame:UpdateScrollChildRect() end

-- Text boxes. One box at a time has the keyboard (stub.focus). As in the game, a box takes it
-- when it is shown while its auto focus is on, which is the default.
local EditBox = class(Frame)
function EditBox:SetText(t)
    if t ~= nil and type(t) ~= "string" and type(t) ~= "number" then error("SetText: string expected, got " .. type(t), 2) end
    t = tostring(t or "")
    if t == (self._text or "") then return end
    self._text, self._selection = t, nil
    if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end
end
function EditBox:GetText() return self._text or "" end
function EditBox:SetAutoFocus(on) self._autoFocus = on and true or false end
function EditBox:IsAutoFocus() return self._autoFocus ~= false end
function EditBox:SetFocus()
    if stub.focus == self then return end
    local old = stub.focus
    stub.focus = self
    if old and old._scripts.OnEditFocusLost then old._scripts.OnEditFocusLost(old) end
    if self._scripts.OnEditFocusGained then self._scripts.OnEditFocusGained(self) end
end
function EditBox:ClearFocus()
    if stub.focus ~= self then return end
    stub.focus = nil
    if self._scripts.OnEditFocusLost then self._scripts.OnEditFocusLost(self) end
end
function EditBox:HasFocus() return stub.focus == self end
function EditBox:_visibility(visible)
    Frame._visibility(self, visible)
    if visible and self:IsAutoFocus() then self:SetFocus() end
end
-- HighlightText() selects all, HighlightText(0, 0) nothing; stub.Selected(box) reads it.
function EditBox:HighlightText(start, stop)
    numOrNil(start, "HighlightText start") numOrNil(stop, "HighlightText stop")
    self._selection = { start or 0, stop or -1 }
end
function stub.Selected(box)
    local from, to = unpack(box._selection or { 0, 0 })
    local text = box:GetText()
    return text:sub(from + 1, to < 0 and #text or to)
end
function EditBox:SetFontObject(font)
    if type(font) ~= "table" and type(font) ~= "string" then error("SetFontObject: font expected, got " .. type(font), 2) end
    self._fontObject = font
end
EditBox.SetFont = FontString.SetFont
function EditBox:GetFont()
    if self._font then return self._font, self._fontSize, self._fontFlags end
    local object = type(self._fontObject) == "string" and _G[self._fontObject] or self._fontObject
    if object then return object:GetFont() end
    return nil
end
EditBox.SetTextColor, EditBox.GetTextColor, EditBox.SetJustifyH = FontString.SetTextColor, FontString.GetTextColor, FontString.SetJustifyH
function EditBox:SetMultiLine() end
function EditBox:SetMaxLetters(n) num(n, "SetMaxLetters") self._maxLetters = n end
function EditBox:SetTextInsets(l, r, t, b)
    num(l, "SetTextInsets left") num(r, "SetTextInsets right") num(t, "SetTextInsets top") num(b, "SetTextInsets bottom")
    self._insets = { l, r, t, b }
end
function EditBox:SetCursorPosition() end

-- The player types into the box that has the keyboard: its text becomes text.
function stub.Type(box, text)
    if stub.focus ~= box then error("Type: this box does not have the keyboard", 2) end
    if box._maxLetters and box._maxLetters > 0 then text = text:sub(1, box._maxLetters) end
    if text == box:GetText() then return end
    box._text = text
    if box._scripts.OnTextChanged then box._scripts.OnTextChanged(box, true) end
end

-- The Escape key: the box that has the keyboard gets it; otherwise every open window in
-- UISpecialFrames closes, as the game's CloseSpecialWindows does.
function stub.Escape()
    local box = stub.focus
    if box then
        if box._scripts.OnEscapePressed then box._scripts.OnEscapePressed(box) end
        return
    end
    for _, name in ipairs(UISpecialFrames) do
        local frame = rawget(_G, name)
        if frame and frame:IsShown() then frame:Hide() end
    end
end

-- The shared tooltip: lines are real font strings named <Name>TextLeft<n> / TextRight<n>.
local Tooltip = class(Frame)
local function tipLine(self, n)
    local name = self._name
    local left = rawget(_G, name .. "TextLeft" .. n)
    if not left then
        left = stub.NewRegion(FontString, "FontString", name .. "TextLeft" .. n, self)
        stub.NewRegion(FontString, "FontString", name .. "TextRight" .. n, self)
    end
    return left, rawget(_G, name .. "TextRight" .. n)
end
function Tooltip:SetOwner(owner, anchor)
    if not isRegion(owner) then error("SetOwner: frame expected, got " .. type(owner), 2) end
    if type(anchor) ~= "string" or not anchor:find("^ANCHOR_") then error("SetOwner: bad anchor " .. tostring(anchor), 2) end
    self._owner = owner
    self:ClearLines()
    self._shown = false
end
function Tooltip:GetOwner() return self._owner end
function Tooltip:IsOwned(frame) return self._owner == frame end
function Tooltip:ClearLines()
    for i = 1, self._lines or 0 do
        local l, r = tipLine(self, i)
        l:SetText(nil) l._shown = false
        r:SetText(nil) r._shown = false
    end
    self._lines = 0
end
function Tooltip:NumLines() return self._lines or 0 end
function Tooltip:AddLine(text, r, g, b, wrap)
    if type(text) ~= "string" then error("AddLine: string expected, got " .. type(text), 2) end
    numOrNil(r, "AddLine r") numOrNil(g, "AddLine g") numOrNil(b, "AddLine b")
    self._lines = (self._lines or 0) + 1
    local l, right = tipLine(self, self._lines)
    l:SetText(text) l._shown = true
    right:SetText(nil) right._shown = false
end
function Tooltip:AddDoubleLine(left, right, r, g, b, r2, g2, b2)
    if type(left) ~= "string" then error("AddDoubleLine: left string expected, got " .. type(left), 2) end
    if type(right) ~= "string" then error("AddDoubleLine: right string expected, got " .. type(right), 2) end
    numOrNil(r, "AddDoubleLine r") numOrNil(r2, "AddDoubleLine r2")
    self._lines = (self._lines or 0) + 1
    local l, rr = tipLine(self, self._lines)
    l:SetText(left) l._shown = true
    rr:SetText(right) rr._shown = true
end
function Tooltip:SetText(text, r, g, b, a, wrap)
    if type(text) ~= "string" then error("tooltip SetText: string expected, got " .. type(text), 2) end
    numOrNil(r, "tooltip SetText r")
    self:ClearLines()
    self:AddLine(text)
end
function Tooltip:SetHyperlink(link)
    self:ClearLines()
    local id = tonumber(tostring(link):match("Creature%-0%-0%-0%-0%-(%d+)"))
    if id and stub.npcNames[id] then self:AddLine(stub.npcNames[id]) end
end
function Tooltip:AddTexture() end
function Tooltip:SetMinimumWidth() end
function Tooltip:SetPadding() end
function Tooltip:Text(n) -- test helper: left text of line n
    local l = rawget(_G, self._name .. "TextLeft" .. n)
    return l and l:GetText()
end
function Tooltip:Lines() -- test helper: all lines as one string
    local out = {}
    for i = 1, self._lines or 0 do
        local l, r = tipLine(self, i)
        out[#out + 1] = (l:GetText() or "") .. (r._shown and (" | " .. (r:GetText() or "")) or "")
    end
    return table.concat(out, "\n")
end

local TYPES = { Frame = Frame, Button = Button, CheckButton = CheckButton, ScrollFrame = ScrollFrame, EditBox = EditBox, GameTooltip = Tooltip }

function stub.NewRegion(cls, typeName, name, parent, layer)
    local r = setmetatable({
        _isRegion = true, _type = typeName, _name = name, _parent = parent, _points = {},
        _shown = true, _layer = layer,
        _scripts = {}, _events = {}, _children = {}, _regions = {}, _attributes = {},
    }, cls)
    if parent then
        if cls == Texture or cls == FontString then
            parent._regions[#parent._regions + 1] = r
        else
            parent._children[#parent._children + 1] = r
        end
    end
    if name then _G[name] = r end
    if cls ~= Texture and cls ~= FontString then stub.frames[#stub.frames + 1] = r end
    return r
end

local TEMPLATES = { BackdropTemplate = 1, TooltipBackdropTemplate = 1, GameTooltipTemplate = 1, UIPanelButtonTemplate = 1, SecureActionButtonTemplate = 1 }

function _G.CreateFrame(typeName, name, parent, template)
    local cls = TYPES[typeName]
    if not cls then error("CreateFrame: unknown frame type " .. tostring(typeName), 2) end
    if name ~= nil and type(name) ~= "string" then error("CreateFrame: name must be a string", 2) end
    if parent ~= nil and not isRegion(parent) then error("CreateFrame: parent is not a frame", 2) end
    if template ~= nil then
        for t in tostring(template):gmatch("[^, ]+") do
            if not TEMPLATES[t] then error("CreateFrame: unknown template " .. t, 2) end
        end
    end
    local f = stub.NewRegion(cls, typeName, name, parent)
    if typeName == "GameTooltip" then f._shown = false end
    return f
end

---------------------------------------------------------------------------------------------
-- The game's own frames and fonts
---------------------------------------------------------------------------------------------

for _, font in ipairs({ "GameFontNormal", "GameFontNormalSmall", "GameFontNormalLarge", "GameFontNormalHuge", "GameFontHighlight",
    "GameFontHighlightSmall", "GameFontHighlightLarge", "GameFontDisable", "GameFontDisableSmall" }) do
    _G[font] = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end }
end

UIParent = CreateFrame("Frame", "UIParent")
UIParent:SetSize(1920, 1080)
WorldFrame = CreateFrame("Frame", "WorldFrame")
Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140)
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent, "GameTooltipTemplate")
UIErrorsFrame = CreateFrame("Frame", "UIErrorsFrame", UIParent)
UIErrorsFrame.messages = {}
function UIErrorsFrame:AddMessage(text) self.messages[#self.messages + 1] = text end
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
function StaticPopup_Show(which, ...) stub.popup = { which, ... } end
BackdropTemplateMixin = {}
SOUNDKIT = { IG_MAINMENU_OPTION_CHECKBOX_ON = 856, IG_MAINMENU_OPTION_CHECKBOX_OFF = 857, IG_CHARACTER_INFO_TAB = 841 }
function PlaySound(id) num(id, "PlaySound") stub.sounds = stub.sounds + 1 end
CLOSE, CANCEL, ABANDON_QUEST_ABBREV = "Close", "Cancel", "Abandon"
RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" } }
LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage", PRIEST = "Priest", WARLOCK = "Warlock", WARRIOR = "Warrior", PALADIN = "Paladin",
    HUNTER = "Hunter", SHAMAN = "Shaman", ROGUE = "Rogue", DRUID = "Druid" }

---------------------------------------------------------------------------------------------
-- API functions
---------------------------------------------------------------------------------------------

strmatch, strfind, strsub, strlower, strupper, format, gsub = string.match, string.find, string.sub, string.lower, string.upper, string.format, string.gsub
tinsert, tremove, tconcat = table.insert, table.remove, table.concat
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function tContains(t, value)
    for _, v in ipairs(t) do
        if v == value then return true end
    end
    return false
end
-- the game's bit library, as far as the addons use it (whole numbers that are not negative)
bit = {}
function bit.lshift(n, by) return n * 2 ^ by end
function bit.band(a, b)
    local out, place = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then out = out + place end
        a, b, place = math.floor(a / 2), math.floor(b / 2), place * 2
    end
    return out
end
function securecallfunction(fn, ...) return fn(...) end
function geterrorhandler() return function(err) stub.errors[#stub.errors + 1] = tostring(err) end end
function hooksecurefunc(a, b, c)
    direct("hooksecurefunc")
    local tbl, name, fn = a, b, c
    if type(a) == "string" then tbl, name, fn = _G, a, b end
    local old = tbl[name]
    if type(old) ~= "function" then error("hooksecurefunc: " .. tostring(name) .. " is not a function", 2) end
    if type(fn) ~= "function" then error("hooksecurefunc: hook is not a function", 2) end
    tbl[name] = function(...)
        local r = { old(...) }
        fn(...)
        return unpack(r)
    end
end
function GetTime() return stub.now end
function time() return stub.clock end
function GetMoney() return stub.money end
-- As the game's: a whole number below 1000 comes back as the number itself, not as a string.
function BreakUpLargeNumbers(value)
    num(value, "BreakUpLargeNumbers")
    if value < 1000 then return value end
    local text = tostring(math.floor(value))
    while true do
        local grouped, found = text:gsub("^(%d+)(%d%d%d)", "%1,%2")
        text = grouped
        if found == 0 then return text end
    end
end
function GetCursorPosition() return stub.cursorX or 500, stub.cursorY or 400 end
function InCombatLockdown() return stub.combat or false end

-- Macros. The account's list is 1 to MAX_ACCOUNT_MACROS and the character's starts past it.
-- As the game does, each list is kept in name order, so making a macro may move the others.
-- stub.cursor: the macro on the cursor.
Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 30 } }
stub.macros = { account = {}, character = {} }
local function macroAt(index)
    num(index, "macro index")
    local first = Constants.MacroConsts.MAX_ACCOUNT_MACROS
    if index > first then return stub.macros.character[index - first] end
    return stub.macros.account[index]
end
function GetNumMacros() return #stub.macros.account, #stub.macros.character end
function GetMacroInfo(index)
    local macro = macroAt(index)
    if macro then return macro.name, macro.icon, macro.body end
end
function CreateMacro(name, icon, body, perCharacter)
    if stub.combat then error("CreateMacro: blocked in combat", 2) end
    if type(name) ~= "string" or #name > 16 then error("CreateMacro: a name of at most 16 letters expected", 2) end
    local list = perCharacter and stub.macros.character or stub.macros.account
    local max = Constants.MacroConsts[perCharacter and "MAX_CHARACTER_MACROS" or "MAX_ACCOUNT_MACROS"]
    if #list >= max then error("CreateMacro: the list is full", 2) end
    stub.made = (stub.made or 0) + 1
    list[#list + 1] = { name = name, icon = icon, body = body or "", made = stub.made }
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.made < b.made
    end)
    stub.Fire("UPDATE_MACROS")
end
function PickupMacro(index)
    if stub.combat then error("PickupMacro: blocked in combat", 2) end
    stub.cursor = macroAt(index)
end
function ClearCursor() stub.cursor = nil end
function IsAltKeyDown() return stub.keys.ALT or false end
function IsControlKeyDown() return stub.keys.CTRL or false end
function IsShiftKeyDown() return stub.keys.SHIFT or false end
function UnitClass() return LOCALIZED_CLASS_NAMES_MALE[stub.class], stub.class end
function UnitRace() return "Orc", "Orc", 2 end
function UnitFactionGroup() return "Horde", "Horde" end
function UnitLevel() return stub.level end
function UnitXP() return 0 end
function UnitXPMax() return 1000 end
function IsInGroup() return false end
function GetRealZoneText() return stub.zone or "Westfall" end
function GetMinimapShape() return "ROUND" end
function ReloadUI() stub.reloads = stub.reloads + 1 end
function GetCVar(name) return stub.cvars[name] end
function SetCVar(name, value) stub.cvars[name] = tostring(value) end
C_CVar = { GetCVar = GetCVar, SetCVar = SetCVar }

-- Addons. Three kinds are in the "AddOns folder": the real folders of this repository
-- (stub.folders, loaded from their own files), other addons a test pretends are there
-- (stub.installed: the game loads them at login; stub.loaded: they run already), and none.
--
-- stub.folders[name] = { meta = { TOC field = value }, deps = { names }, lod = bool,
--                        installed = bool } and stub.loader(name) runs the folder's files:
-- both come from the runner (run_tests.py).

local function there(name)
    local folder = stub.folders[name]
    return stub.loaded[name] or stub.installed[name] or (folder and folder.installed) or false
end

-- The game's addon list: alphabetical.
function stub.AddonList()
    local seen, list = {}, {}
    local function add(name)
        if not seen[name] and there(name) then
            seen[name] = true
            list[#list + 1] = name
        end
    end
    for name in pairs(stub.folders) do add(name) end
    for name in pairs(stub.installed) do add(name) end
    for name in pairs(stub.loaded) do add(name) end
    table.sort(list)
    return list
end

-- Puts one of the extra folders (the template's examples, test addons) into the AddOns folder.
function stub.Install(name)
    if not stub.folders[name] then error("no such folder: " .. tostring(name), 2) end
    stub.folders[name].installed = true
end

C_AddOns = {}
function C_AddOns.GetNumAddOns() return #stub.AddonList() end
function C_AddOns.IsAddOnLoaded(name) local on = stub.loaded[name] and true or false return on, on end
function C_AddOns.GetAddOnMetadata(name, field)
    local own = stub.meta[name] and stub.meta[name][field]
    if own ~= nil then return own end
    local folder = stub.folders[name]
    return folder and folder.installed and folder.meta[field] or nil
end
function C_AddOns.IsAddOnLoadOnDemand(name)
    local folder = stub.folders[name]
    return folder and folder.lod or false
end
function C_AddOns.GetAddOnInfo(which)
    local name = which
    if type(which) == "number" then name = stub.AddonList()[which] end
    if name == nil then return nil end
    if not there(name) then return name, nil, nil, false, "MISSING" end
    local folder = stub.folders[name]
    local title = C_AddOns.GetAddOnMetadata(name, "Title") or name
    local notes = C_AddOns.GetAddOnMetadata(name, "Notes") or ""
    if stub.disabled[name] then return name, title, notes, false, "DISABLED" end
    for _, dep in ipairs(folder and folder.deps or {}) do
        if not there(dep) then return name, title, notes, false, "DEP_MISSING" end
        if stub.disabled[dep] then return name, title, notes, false, "DEP_DISABLED" end
    end
    if folder and folder.lod and not stub.loaded[name] then return name, title, notes, true, "DEMAND_LOADED" end
    return name, title, notes, true, nil
end
-- Loads one of the repository's folders: its dependencies first, then its files, then its
-- ADDON_LOADED. Other addons have no files here: a test marks them loaded.
function C_AddOns.LoadAddOn(name)
    if stub.loaded[name] then return true end
    local folder = stub.folders[name]
    if not (folder and folder.installed) then return false, "MISSING" end
    if stub.disabled[name] then return false, "DISABLED" end
    for _, dep in ipairs(folder.deps) do
        if not stub.loaded[dep] then
            if not there(dep) then return false, "DEP_MISSING" end
            if stub.disabled[dep] then return false, "DEP_DISABLED" end
            if stub.folders[dep] then
                C_AddOns.LoadAddOn(dep)
            else
                stub.loaded[dep] = true
                stub.Fire("ADDON_LOADED", dep)
            end
        end
    end
    stub.loaded[name] = true
    stub.loader(name)
    stub.Fire("ADDON_LOADED", name)
    return true
end

-- What the game does before PLAYER_LOGIN: every enabled addon that is not load on demand is
-- loaded, in the list's order.
function stub.LoadAddons()
    for _, name in ipairs(stub.AddonList()) do
        local folder = stub.folders[name]
        if not stub.loaded[name] and not stub.disabled[name] and not (folder and folder.lod) then
            if folder then
                C_AddOns.LoadAddOn(name)
            else
                stub.loaded[name] = true
                stub.Fire("ADDON_LOADED", name)
            end
        end
    end
end

-- A whole login.
function stub.Login()
    stub.LoadAddons()
    stub.Fire("VARIABLES_LOADED")
    stub.Fire("PLAYER_LOGIN")
    stub.Fire("PLAYER_ENTERING_WORLD", true, false)
end

C_Timer = {}
function C_Timer.After(delay, fn)
    direct("C_Timer.After")
    num(delay, "C_Timer.After delay")
    if type(fn) ~= "function" then error("C_Timer.After: function expected", 2) end
    stub.timers[#stub.timers + 1] = { at = stub.now + delay, fn = fn }
end
function C_Timer.NewTicker(period, fn)
    direct("C_Timer.NewTicker")
    num(period, "C_Timer.NewTicker period")
    local ticker = { at = stub.now + period, fn = fn, period = period }
    function ticker:Cancel() self.cancelled = true end
    stub.timers[#stub.timers + 1] = ticker
    return ticker
end

-- Lets the clock run: timers due in that time fire, in order.
function stub.Advance(seconds)
    local target = stub.now + seconds
    while true do
        local best
        for i, t in ipairs(stub.timers) do
            if not t.cancelled and t.at <= target and (not best or t.at < stub.timers[best].at) then best = i end
        end
        if not best then break end
        local t = stub.timers[best]
        stub.clock = stub.clock + (t.at - stub.now)
        stub.now = t.at
        if t.period then t.at = t.at + t.period else table.remove(stub.timers, best) end
        t.fn(t)
    end
    stub.clock = stub.clock + (target - stub.now)
    stub.now = target
end

function stub.Fire(event, ...)
    -- frames made during the event do not get it, as in the game
    local list = {}
    for i, f in ipairs(stub.frames) do list[i] = f end
    for _, f in ipairs(list) do
        if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
    end
end

-- OnUpdate of every visible frame, once.
function stub.Update(elapsed)
    local list = {}
    for i, f in ipairs(stub.frames) do list[i] = f end
    for _, f in ipairs(list) do
        if f._scripts.OnUpdate and f:IsVisible() then f._scripts.OnUpdate(f, elapsed) end
    end
end

-- Quest log: empty unless a test fills stub.quests = { { questID =, title =, isComplete = } }
stub.quests, stub.watched = {}, {}
C_QuestLog = {}
function C_QuestLog.GetNumQuestLogEntries() return #stub.quests end
function C_QuestLog.GetInfo(i) return stub.quests[i] end
function C_QuestLog.AddQuestWatch(id) stub.watched[id] = true end
function C_QuestLog.RemoveQuestWatch(id) stub.watched[id] = nil end
function C_QuestLog.GetQuestWatchType(id) return stub.watched[id] and 1 or nil end
function C_QuestLog.IsQuestFlaggedCompleted() return false end
function C_QuestLog.GetLogIndexForQuestID(id)
    for i, q in ipairs(stub.quests) do if q.questID == id then return i end end
end
function C_QuestLog.IsComplete(id)
    for _, q in ipairs(stub.quests) do if q.questID == id then return q.isComplete or false end end
    return false
end
function C_QuestLog.GetTitleForQuestID(id)
    for _, q in ipairs(stub.quests) do if q.questID == id then return q.title end end
end
function C_QuestLog.GetQuestsOnMap(map) return stub.questsOnMap and stub.questsOnMap[map] or {} end
C_Map = {}
function C_Map.GetBestMapForUnit() return stub.map or 1436 end
-- Your spot on that map: stub.pos = { x, y } (0-1), or nil for none
function C_Map.GetPlayerMapPosition()
    local p = stub.pos
    if not p then return nil end
    return { GetXY = function() return p[1], p[2] end }
end
function debugprofilestop() return stub.now * 1000 end
function C_Map.GetMapInfo(map) return { mapID = map, name = stub.mapNames and stub.mapNames[map] or "Westfall" } end

-- Group Finder: stub.listings[resultID] = { numMembers =, hasSelf =, isDelisted =, members = { { classFilename, level, name, assignedRole, lfgRoles } } }
stub.listings = {}
C_LFGList = {}
function C_LFGList.GetSearchResultInfo(id)
    local l = stub.listings[id]
    return l and { numMembers = l.numMembers or #l.members, hasSelf = l.hasSelf, isDelisted = l.isDelisted } or nil
end
function C_LFGList.GetSearchResultPlayerInfo(id, i)
    local l = stub.listings[id]
    return l and l.members[i] or nil
end

---------------------------------------------------------------------------------------------
-- Loading addon files, and noticing globals that do not exist
---------------------------------------------------------------------------------------------

-- Runs one file of an addon, the way the game does: with the addon's name and the table its
-- files share. An error in a file goes to the error handler and the next file still loads.
function stub.LoadFile(addon, label, source)
    stub.private[addon] = stub.private[addon] or {}
    local chunk, problem = loadstring(source, "@" .. addon .. "\\" .. label)
    if not chunk then error(problem, 0) end
    local ok, err = pcall(chunk, addon, stub.private[addon])
    if not ok then geterrorhandler()(err) end
end

-- From here on, reading a global that is not defined is written down (not an error: addons
-- test for optional API that way). The runner prints the list, to be read once by a person.
setmetatable(_G, { __index = function(_, key)
    stub.undefined[key] = true
    return nil
end })
