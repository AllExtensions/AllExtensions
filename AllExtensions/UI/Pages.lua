-- The pages behind the tabs. A module page has an "about" card on the left (what the module
-- is, whether its addon was found, the on/off switch) and on the right what the module and
-- its integrations declared: one section each, features as switches, a feature's settings
-- indented under it. Nothing on the right is built by a module: it is drawn from the
-- declarations (Core\Features.lua).
--
-- What is indented under a switch goes off with that switch: such rows are greyed out, not
-- hidden.
--
-- A row is drawn from a spec:
--
--   { kind = "toggle", label, desc, tip, get = function() -> bool, set = function(on) }
--   { kind = "choice", label, desc, tip, options = { { key, label }, ... }, get, set = function(key) }
--   { kind = "number", label, desc, tip, min, max, step, get, set = function(number) }
--   { kind = "action", label, desc, tip, button = "Open", run = function() }
--   { kind = "note",   text }                                         (a paragraph, no control)
--
-- Any row may have indent = <levels> and enabled = function() -> bool (greyed out while
-- false). desc and tip may be functions. tip is the longer text of the tooltip; without it a
-- cut-off desc is shown.

local _, AE = ...
local T, W = AE.Theme, AE.Widgets
local F, Units, Jobs = AE.Features, AE.Units, AE.Jobs
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack

local Pages = {}
AE.Pages = Pages

local LABEL_X = 58  -- where a row's text starts; the switch sits left of it
local INDENT = 24   -- one level
local BODY_GAP = 14 -- between the card and the options

local function Value(v)
    if type(v) == "function" then return v() end
    return v
end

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
    local indent = (spec.indent or 0) * INDENT
    local text = W.Text(row, "GameFontHighlightSmall", 11, C.textDim)
    text:SetPoint("TOPLEFT", LABEL_X + indent, -4)
    text:SetWidth(width - LABEL_X - indent - 20)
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
    local indent = (spec.indent or 0) * INDENT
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
    elseif kind == "number" then
        local stepper = W.Stepper(row, spec.min, spec.max, spec.step or 1, function(value)
            spec.set(value)
            changed()
        end)
        place(stepper)
        draw = function(on)
            stepper:SetValue(spec.get())
            stepper:SetLook(on)
        end
        row.stepper = stepper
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
    end
    desc:SetWidth(math.max(60, width - LABEL_X - indent - rightW - 8))

    function row:Refresh()
        local on = usable()
        desc:SetText(Value(spec.desc) or "")
        label:SetAlpha(on and 1 or 0.45)
        desc:SetAlpha(on and 1 or 0.45)
        if draw then draw(on) end
    end

    local function tipTitle()
        if Value(spec.tip) then return spec.label end
        if desc.IsTruncated and desc:IsTruncated() then return spec.label end
        return nil
    end
    local function tipText() return Value(spec.tip) or Value(spec.desc) end
    W.Tip(row, tipTitle, tipText, PlaceRowTip)
    if row.switch then
        W.Tip(row.switch, tipTitle, tipText, function(tooltip) PlaceRowTip(tooltip, row) end)
    end
    return row
end

-- Lays the groups out in the scroll area; returns the rows. A group is a section:
-- { title =, rows =, head = function(heading) } where head may add to the heading.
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
            if group.head then group.head(head) end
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
        function holder:SetName(str) text:SetText(str) end
        return holder
    end
    -- command lines: the command, and under it what it does
    function card:Commands(list)
        for i, command in ipairs(list) do
            local fs = W.Text(self, "GameFontHighlightSmall", 11, C.goldSoft)
            fs:SetText(command[1])
            self:Add(fs, i == 1 and 8 or 6, 13)
            local what = W.Text(self, "GameFontHighlightSmall", 11, C.textDim)
            what:SetText(command[2])
            self:Add(what, 2, 12)
        end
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
-- What a module's state reads as
---------------------------------------------------------------------------------------------

local function AddOnWord(state)
    if state == "loaded" then return C.good, "Loaded" end
    if state == "off" then return C.warn, "Not loaded" end
    return C.idle, "Not installed"
end

-- A module's state as a light and one or two words (settings tab, minimap tooltip).
local function StateOf(unit)
    if unit.state == "active" then return C.good, "Running" end
    if unit.state == "off" then return C.idle, "Off" end
    if unit.state == "conflict" then return C.warn, "Addon conflict" end
    if unit.state == "error" then return C.bad, "Startup error" end
    if unit.state == "outdated" then return C.warn, "Needs update" end
    if unit.state == "inactive" then return C.warn, "Not loaded" end
    return C.idle, "Not installed"
end
Pages.StateOf = StateOf

-- The light and the words under the name on a module's own tab: about its addon.
local function StatusOf(module)
    if module.state ~= "active" then return StateOf(module) end
    if not module.addon then return C.good, "Running" end
    local version = AE.Meta(module.addon, "Version")
    return C.good, version and ("Loaded  " .. version) or "Loaded"
end

-- What the right side says while the module is not running.
local function NoticeOf(module)
    local title = module.addonTitle or module.label
    if module.state == "off" then
        return "This module is off", "Turn on the module with the switch on the left."
    elseif module.state == "missing" then
        return title .. " is not installed", "This module adds features to " .. title .. ". Install and enable it, then restart the game."
    elseif module.state == "inactive" then
        return title .. " is not loaded", "Check that " .. title .. " is enabled for this character in the AddOns list, then reload."
    elseif module.state == "conflict" then
        return module.conflict .. " is loaded",
            "This module is off to avoid running the same feature twice. Disable the "
            .. module.conflict .. " addon, then reload."
    elseif module.state == "outdated" then
        return "This module needs a newer AllExtensions", "Update AllExtensions, then restart the game."
    elseif module.state == "error" then
        return "Module startup error",
            "Look for an update of this module. To turn off the module, use the switch on the left.\n\n"
            .. T.Hex(C.textDim) .. (module.error or "") .. "|r"
    end
end

-- One line for an integration that does not run, or nil.
local function IntegrationNotice(unit)
    local title = unit.addonTitle or unit.label
    if unit.state == "missing" then
        return title .. " is not installed."
    elseif unit.state == "inactive" then
        return title .. " is not loaded."
    elseif unit.state == "conflict" then
        return "Off while the " .. unit.conflict .. " addon is loaded."
    elseif unit.state == "outdated" then
        return "This integration needs a newer AllExtensions."
    elseif unit.state == "error" then
        return "Startup error. Look for an update of this integration.\n" .. (unit.error or "")
    end
end

---------------------------------------------------------------------------------------------
-- Rows from declarations
---------------------------------------------------------------------------------------------

-- The line under a feature's label: what it does, or why it cannot run.
local function FeatureLine(feat)
    if feat.error then return "Startup error. Look for an update." end
    if feat.blocked then return "Off while the " .. feat.blocked .. " addon is loaded." end
    for _, need in ipairs(feat.needs) do
        if not need.running and need.unit ~= feat.unit and need.label then
            return ("Needs \"%s\" in %s."):format(need.label, need.unit.label)
        end
    end
    return feat.desc
end

-- The rows of a module or an integration, in the order declared. A feature that needs
-- another feature of the same unit stands under it, one level in. A base feature has no row:
-- what belongs to it stands where its row would.
local function UnitRows(unit)
    local rows = {}
    local function active() return unit.state == "active" end

    local function settingRow(setting, level, usable)
        local row = {
            kind = setting.kind, setting = setting, label = setting.label, desc = setting.desc, tip = setting.tip,
            indent = level, enabled = usable, width = setting.width,
            get = function() return F.Get(setting) end,
            set = function(value) F.Change(setting, value) end,
        }
        if setting.kind == "choice" then
            row.options = setting.options
        else
            row.min, row.max, row.step = setting.min, setting.max, setting.step
        end
        rows[#rows + 1] = row
    end
    local function actionRow(action, level, usable)
        rows[#rows + 1] = {
            kind = "action", label = action.label, desc = action.desc, tip = action.tip, button = action.button,
            indent = level, enabled = usable,
            run = function() AE.Try(unit.path .. " " .. action.label, action.run) end,
        }
    end

    local children, top = {}, {}
    for _, feat in ipairs(unit.features) do
        local parent = feat.needs[1]
        if parent and parent.unit == unit then
            children[parent] = children[parent] or {}
            table.insert(children[parent], feat)
        else
            top[feat] = true
        end
    end

    local function add(feat, level)
        local inner = level
        local function running() return feat.running end
        if not feat.base then
            rows[#rows + 1] = {
                kind = "toggle", feature = feat, label = feat.label, indent = level,
                desc = function() return FeatureLine(feat) end,
                -- the tooltip of a feature that cannot run says why, in place of what it does
                tip = function()
                    if feat.error then return feat.error end
                    if Units.Locked(feat) == "conflict" then return FeatureLine(feat) end
                    return feat.tip
                end,
                get = function() return F.Wanted(feat) end,
                set = function(on) Units.SetFeature(feat, on) end,
                enabled = function() return Units.Locked(feat) == nil end,
            }
            inner = level + 1
        end
        for _, setting in ipairs(feat.settings) do settingRow(setting, inner, running) end
        for _, action in ipairs(feat.actions) do actionRow(action, inner, running) end
        for _, note in ipairs(feat.notes) do rows[#rows + 1] = { kind = "note", text = note, indent = inner } end
        for _, child in ipairs(children[feat] or {}) do add(child, inner) end
    end

    for _, row in ipairs(unit.rows) do
        if row.kind == "feature" then
            if top[row.feature] then add(row.feature, 0) end
        elseif row.kind == "setting" then
            settingRow(row.setting, 0, active)
        elseif row.kind == "action" then
            actionRow(row.action, 0, active)
        else
            rows[#rows + 1] = { kind = "note", text = row.text }
        end
    end
    return rows
end

---------------------------------------------------------------------------------------------
-- Module page
---------------------------------------------------------------------------------------------

-- The folders that offer a module or an integration, as a dropdown's options.
local function SourceOptions(unit)
    local options = {}
    for i, source in ipairs(unit.sources) do
        options[i] = { key = source.addon, label = source.addon }
    end
    return options
end

local SOURCE_TIP = "Choose the addon folder for this %s. If the window shows Reload now, click it to use the new source. The new source keeps saved values it supports for the same settings."

-- "By Oldkisik, version 1.2.0"
local function SourceLine(source)
    local parts = {}
    if source.author then parts[#parts + 1] = "By " .. source.author end
    if source.version then parts[#parts + 1] = (#parts > 0 and "version " or "Version ") .. source.version end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

function Pages.Module(parent, module)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    local card = NewCard(page)
    local refresh = {} -- what Refresh redraws besides the rows

    local _, dot, status = CardHead(card, AE.ModuleIcon(module), module.addonTitle or module.label)
    card:Rule(12)

    -- on / off
    local holder = CreateFrame("Frame", nil, card)
    holder:SetSize(S.cardW - 2 * PAD, 26)
    local enableText = W.Text(holder, "GameFontHighlight", 12, C.text)
    enableText:SetPoint("LEFT", 0, 0)
    enableText:SetText("Enable module")
    local enable = W.Switch(holder, function(on) Units.SetEnabled(module, on) end)
    enable:SetPoint("RIGHT", 4, 0)
    card:Add(holder, 8, 26)
    card:Rule(8)

    if module.desc then card:Paragraph(module.desc, C.textSoft, 12) end
    local running = module.loadedSource or module.source
    local by = SourceLine(running)
    if by then card:Paragraph(by, C.textDim, 6, 10) end

    -- Several folders offer this module (forks): which one runs.
    if #module.sources > 1 then
        card:Caption("SOURCE")
        local drop = W.Dropdown(card, S.cardW - 2 * PAD, SourceOptions(module), function(addon) Units.SetSource(module, addon) end)
        card:Add(drop, 8, 22)
        W.Tip(drop, "Source", SOURCE_TIP:format("module"))
        page.source = drop
        refresh[#refresh + 1] = function() drop:SetValue(module.source.addon) end
    end

    if #module.integrations > 0 then
        card:Caption("INTEGRATIONS")
        for i, integration in ipairs(module.integrations) do
            local light = card:Light(integration.label, i == 1 and 8 or 4)
            light:EnableMouse(true)
            W.Tip(light, integration.label, integration.desc)
            refresh[#refresh + 1] = function()
                if integration.state == "off" then
                    light:Set(C.idle, "Off")
                elseif integration.state == "error" or integration.state == "outdated" or integration.state == "conflict" then
                    light:Set(StateOf(integration)) -- its addon is there, and still it does not run
                elseif integration.addon then
                    light:Set(AddOnWord(AE.AddOnState(integration.addon)))
                else
                    light:Set(StateOf(integration))
                end
            end
        end
    end
    -- The shared jobs the module and its integrations ask, and who answers them now. A job
    -- this AllExtensions does not know (the module is for a newer one) is left out.
    local jobs, listed = {}, {}
    local function add(names)
        for _, name in ipairs(names) do
            if Jobs.Get(name) and not listed[name] then
                listed[name] = true
                jobs[#jobs + 1] = Jobs.Get(name)
            end
        end
    end
    add(module.uses)
    for _, integration in ipairs(module.integrations) do add(integration.uses) end
    if #jobs > 0 then
        card:Caption("USES")
        for i, job in ipairs(jobs) do
            local light = card:Light(job.title, i == 1 and 8 or 4)
            refresh[#refresh + 1] = function()
                local who, state = Jobs.Status(job.name)
                light:SetName(job.title .. ": " .. (who or "none"))
                light:Set(AddOnWord(state))
            end
        end
    end
    if #module.commandList > 0 then
        card:Caption("COMMANDS")
        card:Commands(module.commandList)
    end

    -- right side: the sections, or why there are none
    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", card, "TOPRIGHT", BODY_GAP, 0)
    body:SetPoint("BOTTOMRIGHT", 0, 0)
    local bodyW = parent.contentWidth - S.cardW - BODY_GAP
    local rows = {}
    page.sections = {} -- integration id -> its heading's switch, for the offline tests
    if module.state == "active" then
        local groups = {}
        local own = UnitRows(module)
        if #own > 0 then groups[#groups + 1] = { title = module.label, rows = own } end
        for _, integration in ipairs(module.integrations) do
            local list = UnitRows(integration)
            local notice = IntegrationNotice(integration)
            if notice then table.insert(list, 1, { kind = "note", text = notice }) end
            -- Several folders offer this integration (forks): which one runs.
            if #integration.sources > 1 then
                table.insert(list, 1, {
                    kind = "choice", label = "Source", width = 230,
                    desc = "Chooses which addon folder runs this integration.",
                    tip = SOURCE_TIP:format("integration"),
                    options = SourceOptions(integration),
                    get = function() return integration.source.addon end,
                    set = function(addon) Units.SetSource(integration, addon) end,
                })
            end
            groups[#groups + 1] = {
                title = integration.label, rows = list,
                head = function(head)
                    -- the integration's own switch, at the right end of its heading
                    local switch = W.Switch(head, function(on) Units.SetEnabled(integration, on) end)
                    switch:SetPoint("RIGHT", -4, -2)
                    head.line:SetPoint("RIGHT", switch, "LEFT", -6, 0)
                    local source = integration.loadedSource or integration.source
                    W.Tip(switch, source.title or integration.label, function()
                        local text = integration.desc or ""
                        local who = SourceLine(source)
                        if who then text = text .. (text ~= "" and "\n\n" or "") .. who end
                        return text
                    end)
                    page.sections[integration.id] = switch
                    refresh[#refresh + 1] = function() switch:SetChecked(Units.IsEnabled(integration)) end
                end,
            }
        end
        local scroll = W.Scroll(body)
        scroll:SetPoint("TOPLEFT", 0, 0)
        scroll:SetPoint("BOTTOMRIGHT", -18, 0)
        rows = FillRows(scroll, groups, bodyW - 18, function() AE:RefreshUI() end)
        page.scroll = scroll
    else
        local head, text = NoticeOf(module)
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
        local color, words = StatusOf(module)
        dot:SetColor(color)
        status:SetText(words)
        enable:SetChecked(Units.IsEnabled(module))
        for _, fn in ipairs(refresh) do fn() end
        for _, row in ipairs(rows) do row:Refresh() end
    end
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
    for i, module in ipairs(AE.order) do
        lights[#lights + 1] = { light = card:Light(module.label, i == 1 and 8 or 4), module = module }
    end
    card:Caption("COMMANDS")
    local openTab = {}
    for i, module in ipairs(AE.order) do openTab[i] = "/ae " .. module.id end
    card:Commands({
        { "/ae  or  /allextensions", "Open or close the window" },
        { #openTab > 0 and table.concat(openTab, ", ") or "/ae <module>", "Open a module" },
        { "/ae minimap", "Show or hide the minimap button" },
        { "/ae reset", "Center the window at normal size" },
    })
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
            entry.light:Set(StateOf(entry.module))
        end
        for _, row in ipairs(rows) do row:Refresh() end
    end
    return page
end
