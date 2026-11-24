-- The pages behind the tabs. A module page has an "about" card on the left (what the module
-- is, whether its addon was found, the on/off switch) and its options on the right. The
-- options come from the module itself as rows (mod:AddGroup):
--
--   { kind = "toggle", label, desc, tip, get = function() -> bool, set = function(on) }
--   { kind = "choice", label, desc, tip, options = { { key, label }, ... }, get, set = function(key) }
--   { kind = "action", label, desc, tip, button = "Open", run = function() }
--   { kind = "info",   label, desc, value = function() -> text }      (redrawn every second)
--   { kind = "note",   text }                                         (a paragraph, no control)
--
-- Any row may have indent = true (a sub-option) and enabled = function() -> bool (greyed out
-- while false). tip is the longer text of the tooltip; without it a cut-off desc is shown.

local _, AE = ...
local T, W = AE.Theme, AE.Widgets
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack

local Pages = {}
AE.Pages = Pages

local LABEL_X = 58  -- where a row's text starts; the switch sits left of it
local BODY_GAP = 14 -- between the card and the options

---------------------------------------------------------------------------------------------
-- Option rows
---------------------------------------------------------------------------------------------

local function PlaceRowTip(tooltip, row)
    tooltip:SetOwner(row, "ANCHOR_NONE")
    tooltip:ClearAllPoints()
    tooltip:SetPoint("TOPLEFT", row, "BOTTOMLEFT", LABEL_X, -2)
end

local function NewNote(parent, spec, width)
    local row = CreateFrame("Frame", nil, parent)
    row.spec = spec
    local text = W.Text(row, "GameFontHighlightSmall", 11, C.textDim)
    text:SetPoint("TOPLEFT", LABEL_X + (spec.indent and 24 or 0), -4)
    text:SetWidth(width - LABEL_X - 20)
    text:SetWordWrap(true)
    text:SetText(spec.text)
    row:SetSize(width, math.max(20, math.ceil(text:GetStringHeight() or 12) + 10))
    function row:Refresh() end
    return row
end

-- changed(): the page redraws all rows, because one option often greys out another.
local function NewRow(parent, spec, width, changed)
    if spec.kind == "note" then return NewNote(parent, spec, width) end
    local kind = spec.kind or "toggle"
    local indent = spec.indent and 24 or 0
    local row = CreateFrame("Button", nil, parent)
    row.spec = spec
    row:SetSize(width, S.rowH)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(unpack(C.hover))
    local label = W.Text(row, "GameFontHighlight", 12, C.text)
    label:SetPoint("TOPLEFT", LABEL_X + indent, -6)
    label:SetText(spec.label)
    local desc = W.Text(row, "GameFontDisableSmall", 11, C.textDim)
    desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
    desc:SetWordWrap(false)
    desc:SetText(spec.desc or "")

    local function usable()
        if not spec.enabled then return true end
        return spec.enabled() and true or false
    end

    -- controls line up on the right edge, right to left
    local rightW = 12
    local function place(widget, gap)
        widget:ClearAllPoints()
        widget:SetPoint("RIGHT", row, "RIGHT", -rightW, 0)
        rightW = rightW + (widget:GetWidth() or 0) + (gap or 8)
    end

    local draw -- shows the option's current value
    if kind == "toggle" then
        local switch = W.Switch(row, function(on)
            spec.set(on)
            changed()
        end)
        switch:SetPoint("LEFT", 8 + indent, 0)
        row:SetScript("OnClick", function() switch:Click() end)
        draw = function(on)
            switch:SetChecked(spec.get())
            switch:SetLook(on)
        end
        row.switch = switch
    elseif kind == "choice" then
        local drop = W.Dropdown(row, spec.width or 150, spec.options, function(key)
            spec.set(key)
            changed()
        end)
        place(drop)
        draw = function(on)
            drop:SetValue(spec.get())
            drop:SetLook(on)
        end
        row.drop = drop
    elseif kind == "action" then
        local button = W.Button(row, spec.button or "Open", nil, 22)
        place(button)
        button:SetScript("OnClick", function()
            W.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            spec.run()
            changed()
        end)
        draw = function(on) button:SetLook(on) end
        row.button = button
    elseif kind == "info" then
        local value = W.Text(row, "GameFontHighlight", 12, C.text)
        value:SetJustifyH("RIGHT")
        value:SetPoint("RIGHT", -14, 0)
        draw = function() value:SetText(spec.value() or "") end
        row.live = true
        rightW = 190
    end
    desc:SetWidth(math.max(60, width - LABEL_X - indent - rightW - 8))

    function row:Refresh()
        local on = usable()
        label:SetAlpha(on and 1 or 0.45)
        desc:SetAlpha(on and 1 or 0.45)
        if draw then draw(on) end
    end

    local function tipTitle()
        if spec.tip then return spec.label end
        if desc.IsTruncated and desc:IsTruncated() then return spec.label end
        return nil
    end
    local function tipText() return spec.tip or spec.desc end
    W.Tip(row, tipTitle, tipText, PlaceRowTip)
    if row.switch then
        W.Tip(row.switch, tipTitle, tipText, function(tooltip) PlaceRowTip(tooltip, row) end)
    end
    return row
end

-- Lays the groups out in the scroll area; returns the rows.
local function FillRows(scroll, groups, width, changed)
    local child = scroll.child
    child:SetWidth(width)
    local rows, y = {}, 0
    for i, group in ipairs(groups) do
        if group.title then
            if i > 1 then y = y + 12 end
            local head = W.Section(child, group.title)
            head:SetWidth(width)
            head:SetPoint("TOPLEFT", 0, -y)
            y = y + 28
        end
        for _, spec in ipairs(group.rows) do
            local row = NewRow(child, spec, width, changed)
            row:SetPoint("TOPLEFT", 0, -y)
            y = y + row:GetHeight()
            rows[#rows + 1] = row
        end
    end
    scroll:SetContentHeight(y + 10)
    return rows
end

---------------------------------------------------------------------------------------------
-- The card: things stacked top to bottom
---------------------------------------------------------------------------------------------

local PAD = 14

local function NewCard(page)
    local card = CreateFrame("Frame", nil, page)
    card:SetPoint("TOPLEFT", 0, 0)
    card:SetPoint("BOTTOMLEFT", 0, 0)
    card:SetWidth(S.cardW)
    W.Panel(card, C.card, C.lineSoft)
    card.y = PAD
    local inner = S.cardW - 2 * PAD

    -- puts a region under what is there; h: its height when it cannot be measured
    function card:Add(region, gap, h, x)
        self.y = self.y + (gap or 0)
        region:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + (x or 0), -self.y)
        self.y = self.y + (h or region:GetHeight() or 0)
    end
    function card:Paragraph(str, color, gap, size)
        local fs = W.Text(self, "GameFontHighlightSmall", size or 11, color or C.textSoft)
        fs:SetWidth(inner)
        fs:SetWordWrap(true)
        fs:SetSpacing(2)
        fs:SetText(str)
        self:Add(fs, gap, math.ceil(fs:GetStringHeight() or 12))
        return fs
    end
    function card:Caption(str, gap)
        local fs = W.Caption(self, str)
        self:Add(fs, gap or 16, 12)
        return fs
    end
    function card:Rule(gap)
        local line = self:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(unpack(C.lineQuiet))
        line:SetSize(inner, 1)
        self:Add(line, gap or 12, 1)
    end
    -- a status light with a name and, right of it, a word
    function card:Light(name, gap)
        local holder = CreateFrame("Frame", nil, self)
        holder:SetSize(inner, 16)
        local dot = W.Dot(holder, 8)
        dot:SetPoint("LEFT", 1, 0)
        local text = W.Text(holder, "GameFontHighlightSmall", 11, C.text)
        text:SetPoint("LEFT", 16, 0)
        text:SetText(name)
        local word = W.Text(holder, "GameFontHighlightSmall", 10, C.textDim)
        word:SetPoint("RIGHT", 0, 0)
        word:SetJustifyH("RIGHT")
        self:Add(holder, gap or 4, 16)
        function holder:Set(color, str)
            dot:SetColor(color)
            word:SetText(str or "")
        end
        return holder
    end
    return card
end

local function CardHead(card, iconPath, title)
    local icon = card:CreateTexture(nil, "ARTWORK")
    icon:SetSize(36, 36)
    icon:SetPoint("TOPLEFT", PAD, -PAD)
    W.SetIcon(icon, iconPath)
    local name = W.Text(card, "GameFontNormalLarge", 15, C.gold)
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    name:SetWidth(S.cardW - 2 * PAD - 46)
    name:SetWordWrap(false)
    name:SetText(title)
    local dot = W.Dot(card, 8)
    dot:SetPoint("TOPLEFT", icon, "TOPRIGHT", 11, -23)
    local status = W.Text(card, "GameFontHighlightSmall", 11, C.textSoft)
    status:SetPoint("LEFT", dot, "RIGHT", 6, 0)
    status:SetWidth(S.cardW - 2 * PAD - 62)
    status:SetWordWrap(false)
    card.y = PAD + 36
    return icon, dot, status
end

---------------------------------------------------------------------------------------------
-- Module page
---------------------------------------------------------------------------------------------

local function AddOnWord(state)
    if state == "loaded" then return C.good, "Loaded" end
    if state == "off" then return C.warn, "Not loaded" end
    return C.idle, "Not installed"
end

-- A module's state as a light and one or two words (settings tab, minimap tooltip).
local function StateOf(mod)
    if mod.state == "active" then return C.good, "Running" end
    if mod.state == "off" then return C.idle, "Off" end
    if mod.state == "conflict" then return C.warn, "Addon conflict" end
    if mod.state == "error" then return C.bad, "Startup error" end
    if mod.state == "inactive" then return C.warn, "Not loaded" end
    return C.idle, "Not installed"
end
Pages.StateOf = StateOf

-- The light and the words under the name on a module's own tab: about its addon.
local function StatusOf(mod)
    if mod.state == "off" then return C.idle, "Off" end
    if mod.state == "conflict" then return C.warn, "Addon conflict" end
    if mod.state == "error" then return C.bad, "Startup error" end
    if mod.state == "missing" then return C.idle, "Not installed" end
    if mod.state == "inactive" then return C.warn, "Not loaded" end
    if not mod.addon then return C.good, "Built in" end
    local version = AE.Meta(mod.addon, "Version")
    return C.good, version and ("Loaded  " .. version) or "Loaded"
end

-- What the right side says while the module is not running.
local function NoticeOf(mod)
    local title = mod.addonTitle or mod.tab
    if mod.state == "off" then
        return "This module is off", "Turn on the module with the switch on the left, then reload."
    elseif mod.state == "missing" then
        return title .. " is not installed", "This module adds features to " .. title .. ". Install and enable it, then restart the game."
    elseif mod.state == "inactive" then
        return title .. " is not loaded", "Check that " .. title .. " is enabled for this character in the AddOns list, then reload."
    elseif mod.state == "conflict" then
        return mod.conflict .. " is loaded",
            "This module is off to avoid running the same feature twice. Disable the "
            .. mod.conflict .. " addon, then reload."
    elseif mod.state == "error" then
        return "Module startup error",
            "Look for an AllExtensions update. To turn off the module, use the switch on the left and reload.\n\n"
            .. T.Hex(C.textDim) .. (mod.error or "") .. "|r"
    end
end

function Pages.Module(parent, mod)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    local card = NewCard(page)

    local _, dot, status = CardHead(card, AE.ModuleIcon(mod), mod.addonTitle or mod.tab)
    card:Rule(12)

    -- on / off
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(S.cardW - 2 * PAD, 26)
    local enableText = W.Text(holder, "GameFontHighlight", 12, C.text)
    enableText:SetPoint("LEFT", 0, 0)
    enableText:SetText("Enable module")
    local enable = W.Switch(holder, function(on)
        mod:SetEnabled(on)
        AE:RefreshUI()
    end)
    enable:SetPoint("RIGHT", 4, 0)
    card:Add(holder, 8, 26)
    card:Rule(8)

    card:Paragraph(mod.desc, C.textSoft, 12)
    if mod.adds then
        card:Caption("WHAT IT ADDS")
        for i, line in ipairs(mod.adds) do
            local bullet = W.Dot(card, 4)
            bullet:SetColor(C.brass)
            bullet:SetPoint("TOPLEFT", card, "TOPLEFT", PAD + 2, -(card.y + (i == 1 and 8 or 4) + 5))
            local fs = W.Text(card, "GameFontHighlightSmall", 11, C.text)
            fs:SetWidth(S.cardW - 2 * PAD - 14)
            fs:SetWordWrap(true)
            fs:SetText(line)
            card:Add(fs, i == 1 and 8 or 4, math.ceil(fs:GetStringHeight() or 12), 14)
        end
    end
    local lights = {}
    if mod.uses then
        card:Caption("INTEGRATIONS")
        for i, use in ipairs(mod.uses) do
            local light = card:Light(use.title, i == 1 and 8 or 4)
            light:EnableMouse(true)
            W.Tip(light, use.title, use.note)
            lights[#lights + 1] = { light = light, addon = use.addon }
        end
    end
    if mod.commands then
        card:Caption("COMMANDS")
        for i, command in ipairs(mod.commands) do
            local fs = W.Text(card, "GameFontHighlightSmall", 11, C.goldSoft)
            fs:SetText(command[1])
            card:Add(fs, i == 1 and 8 or 6, 13)
            local what = W.Text(card, "GameFontHighlightSmall", 11, C.textDim)
            what:SetText(command[2])
            card:Add(what, 2, 12)
        end
    end

    -- right side: the options, or why there are none
    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", card, "TOPRIGHT", BODY_GAP, 0)
    body:SetPoint("BOTTOMRIGHT", 0, 0)
    local bodyW = parent.contentWidth - S.cardW - BODY_GAP
    local rows = {}
    if mod.state == "active" and #mod.groups > 0 then
        local scroll = W.Scroll(body)
        scroll:SetPoint("TOPLEFT", 0, 0)
        scroll:SetPoint("BOTTOMRIGHT", -18, 0)
        rows = FillRows(scroll, mod.groups, bodyW - 18, function() AE:RefreshUI() end)
    else
        local head, text = NoticeOf(mod)
        local box = CreateFrame("Frame", nil, body)
        box:SetPoint("TOPLEFT", 0, 0)
        box:SetPoint("TOPRIGHT", 0, 0)
        box:SetHeight(150)
        W.Panel(box, C.sunken, C.lineQuiet)
        local title = W.Text(box, "GameFontNormalLarge", 15, C.gold)
        title:SetPoint("TOPLEFT", 20, -20)
        title:SetText(head or "No options")
        local para = W.Text(box, "GameFontHighlight", 12, C.textSoft)
        para:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
        para:SetWidth(bodyW - 40)
        para:SetWordWrap(true)
        para:SetSpacing(3)
        para:SetText(text or "This module has no options.")
        box:SetHeight(math.max(96, 64 + math.ceil(para:GetStringHeight() or 14)))
    end

    page.rows, page.enable = rows, enable -- for the offline tests
    function page:Refresh()
        local color, words = StatusOf(mod)
        dot:SetColor(color)
        status:SetText(words)
        enable:SetChecked(mod:IsEnabled())
        for _, entry in ipairs(lights) do
            entry.light:Set(AddOnWord(AE.AddOnState(entry.addon)))
        end
        for _, row in ipairs(rows) do row:Refresh() end
    end

    -- rows that show a running value (the gold per hour) follow it while the page is open
    local since = 0
    page:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        for _, row in ipairs(rows) do
            if row.live then row:Refresh() end
        end
    end)
    return page
end

---------------------------------------------------------------------------------------------
-- Settings page (the gear tab)
---------------------------------------------------------------------------------------------

local SCALES = {}
for percent = 70, 130, 10 do SCALES[#SCALES + 1] = { key = percent, label = percent .. " %" } end

function Pages.Settings(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    local card = NewCard(page)

    local _, dot, status = CardHead(card, Tex("logo"), "AllExtensions")
    dot:Hide()
    status:ClearAllPoints()
    status:SetPoint("TOPLEFT", card, "TOPLEFT", PAD + 46, -(PAD + 21))
    status:SetText("Version " .. AE.version)
    card:Rule(12)
    card:Paragraph("Extensions and quality-of-life helpers. A module that extends an addon runs only if that addon is loaded.", C.textSoft, 12)

    card:Caption("MODULES")
    local lights = {}
    for i, mod in ipairs(AE.order) do
        lights[#lights + 1] = { light = card:Light(mod.tab, i == 1 and 8 or 4), mod = mod }
    end
    card:Caption("COMMANDS")
    local openTab = {}
    for i, mod in ipairs(AE.order) do openTab[i] = "/ae " .. mod.key end
    for i, command in ipairs({
        { "/ae  or  /allextensions", "Open or close the window" },
        { table.concat(openTab, ", "), "Open a module" },
        { "/ae minimap", "Show or hide the minimap button" },
        { "/ae reset", "Center the window at normal size" },
    }) do
        local fs = W.Text(card, "GameFontHighlightSmall", 11, C.goldSoft)
        fs:SetText(command[1])
        card:Add(fs, i == 1 and 8 or 6, 13)
        local what = W.Text(card, "GameFontHighlightSmall", 11, C.textDim)
        what:SetText(command[2])
        card:Add(what, 2, 12)
    end
    card:Paragraph("Case and punctuation don't matter. /ae rxp focus and /ae rxpfocus do the same thing.", C.textDim, 10)

    local groups = {
        {
            title = "Window",
            rows = {
                {
                    kind = "choice", label = "Size", desc = "Makes the whole window larger or smaller.",
                    options = SCALES, width = 100,
                    get = function() return math.floor((AE.db.window.scale or 1) * 100 + 0.5) end,
                    set = function(percent) AE.UI.SetScale(percent / 100) end,
                },
                {
                    kind = "action", label = "Reset the window", button = "Reset",
                    desc = "Centers the window at normal size.",
                    run = function() AE.UI.ResetWindow() end,
                },
            },
        },
        {
            title = "Minimap",
            rows = {
                {
                    kind = "toggle", label = "Show minimap button",
                    desc = "Shows the AllExtensions button on the minimap.",
                    tip = "Click the button to open or close the window. Drag it to move it around the minimap. You can also open the window with /ae or from the minimap's addon list if your client has one.",
                    get = function() return not AE.db.minimap.hide end,
                    set = function(on) AE.Minimap.SetShown(on) end,
                },
            },
        },
        {
            title = "Modules",
            rows = {
                {
                    kind = "toggle", label = "Hide modules for unloaded addons",
                    desc = "Hides modules marked Not installed or Not loaded.",
                    get = function() return AE.db.ui.onlyUsable and true or false end,
                    set = function(on)
                        AE.db.ui.onlyUsable = on or nil
                        AE.UI.LayoutTabs()
                    end,
                },
            },
        },
    }

    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", card, "TOPRIGHT", BODY_GAP, 0)
    body:SetPoint("BOTTOMRIGHT", 0, 0)
    local scroll = W.Scroll(body)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -18, 0)
    local rows = FillRows(scroll, groups, parent.contentWidth - S.cardW - BODY_GAP - 18, function() AE:RefreshUI() end)

    page.rows = rows -- for the offline tests
    function page:Refresh()
        for _, entry in ipairs(lights) do
            entry.light:Set(StateOf(entry.mod))
        end
        for _, row in ipairs(rows) do row:Refresh() end
    end
    return page
end
