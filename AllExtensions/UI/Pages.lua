-- The pages the sidebar opens. A module page has an "about" card on the left (what the module
-- is, whether its addon was found, the on/off switch) and on the right what the module and
-- its integrations declared: one section each, features as switches, a feature's settings
-- indented under it. Nothing on the right is built by a module: it is drawn from the
-- declarations (Core\Features.lua).
--
-- What is indented under a switch goes off with that switch: such rows are greyed out, not
-- hidden. A row's text starts right of its switch, or where a switch would stand when
-- it has none; one level of indent moves it to the text of the row above.
--
-- A row is drawn from a spec:
--
--   { kind = "toggle", label, desc, tip, get = function() -> bool, set = function(on) }
--   { kind = "choice", label, desc, tip, options = { { key, label }, ... }, get, set = function(key) }
--                                         (options may be a function that returns them)
--   { kind = "number", label, desc, tip, min, max, step, get, set = function(number) }
--   { kind = "action", label, desc, tip, button = "Open", run = function() }
--   { kind = "note",   text }                                         (a paragraph, no control)
--
-- Any row may have indent = <levels> and enabled = function() -> bool (greyed out while
-- false). desc and tip may be functions. tip is the text of the row's tooltip; a row without
-- one has no tooltip. A label or desc too long for one line wraps and the row grows.
-- image = { path, width, height } puts a picture into the tooltip; a toggle may have
-- image = { on = path, off = path, width, height }, the picture of the switch's position.

local _, AE = ...
local T, W = AE.Theme, AE.Widgets
local F, Units, Jobs = AE.Features, AE.Units, AE.Jobs
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack

local Pages = {}
AE.Pages = Pages

local LABEL_X = 58  -- where a row's text starts; the switch sits left of it
local SWITCH_X = 8  -- a switch's left edge in a row, before the indent
local INDENT = LABEL_X - SWITCH_X -- one level: a child's switch starts at its parent's label

-- Where the text of a row starts. A switch row starts it right of its switch; a row without a
-- switch starts it where a switch of its level would start, so a child's text and a child's
-- switch both stand at the text of its master.
local function TextX(spec)
    local indent = (spec.indent or 0) * INDENT
    if (spec.kind or "toggle") == "toggle" then return LABEL_X + indent end
    return SWITCH_X + indent
end
local BODY_GAP = 14 -- between the card and the options
local GROUP_OFF = 0.45 -- the box of a section whose rows are all off
local SECTION_PAD, SECTION_RULE_END = 6, 12 -- room inside a section box, above and below; a hairline stops this far from its right edge
-- From a heading's frame to the box under it, and from a box to the next heading. The
-- integration's switch hangs 1 below its heading's frame, so it stands 9 above the box.
local HEAD_GAP_UNDER, HEAD_GAP_ABOVE = 10, 20
local BLOCK_GAP = 8 -- between two boxes of one section (a module's break): less than around a heading
local FOLD_W = 26 -- room at the right of a master row for its chevron

-- What is folded, saved with the window's state: section key = the integration's path, master
-- key = the feature's path, the commands on a module's card = the module's id and ":commands".
-- byDefault: true for what is folded until the player opens it. Only the state that is not
-- the default is saved.
function Pages.Folded(key, byDefault)
    local saved = AE.db.ui.folded and AE.db.ui.folded[key]
    if saved == nil then return byDefault == true end
    return saved == true
end

function Pages.SetFolded(key, on, byDefault)
    local folded = AE.db.ui.folded
    if on ~= (byDefault == true) then
        folded = folded or {}
        AE.db.ui.folded = folded
        folded[key] = on
    elseif folded then
        folded[key] = nil
        if next(folded) == nil then AE.db.ui.folded = nil end
    end
end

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

-- The caption above a switch's image pair: which of the two pictures the tooltip shows.
local IMAGE_ON, IMAGE_OFF = "While on", "While off"

local function NewNote(parent, spec, width)
    local row = CreateFrame("Frame", nil, parent)
    row.spec = spec
    local textX = TextX(spec)
    local text = W.Text(row, "GameFontHighlightSmall", 11, C.textDim)
    text:SetPoint("TOPLEFT", textX, -4)
    text:SetWidth(width - textX - 20)
    text:SetWordWrap(true)
    text:SetText(spec.text)
    row:SetSize(width, math.max(20, math.ceil(text:GetStringHeight() or 12) + 10))
    function row:Refresh() end
    return row
end

-- changed(): the page redraws all rows, because one option often greys out another.
-- fold: { toggle = function } for a master row: a chevron at its right end hides or shows the
-- rows under it.
local function NewRow(parent, spec, width, changed, fold)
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
    label:SetPoint("TOPLEFT", TextX(spec), -6)
    label:SetText(spec.label)
    local desc = W.Text(row, "GameFontDisableSmall", 11, C.textDim)
    desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)

    local function usable()
        if not spec.enabled then return true end
        return spec.enabled() and true or false
    end

    -- controls line up on the right edge, right to left
    local rightW = 12
    local chevron
    if fold then
        local button = CreateFrame("Button", nil, row)
        button:SetSize(20, 20)
        button:SetPoint("RIGHT", row, "RIGHT", -10, 0)
        chevron = button:CreateTexture(nil, "ARTWORK")
        chevron:SetSize(12, 12)
        chevron:SetPoint("CENTER")
        chevron:SetTexture(Tex("chevron"))
        chevron:SetVertexColor(C.accent[1], C.accent[2], C.accent[3])
        button:SetScript("OnEnter", function() chevron:SetVertexColor(C.chosenText[1], C.chosenText[2], C.chosenText[3]) end)
        button:SetScript("OnLeave", function() chevron:SetVertexColor(C.accent[1], C.accent[2], C.accent[3]) end)
        button:SetScript("OnClick", fold.toggle)
        row.foldButton = button
        rightW = rightW + FOLD_W
    end
    local function place(widget, gap)
        widget:ClearAllPoints()
        widget:SetPoint("RIGHT", row, "RIGHT", -rightW, 0)
        rightW = rightW + (widget:GetWidth() or 0) + (gap or 8)
    end

    local draw    -- shows the option's current value
    local control -- the dropdown, stepper or button at the right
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
        row.drop, control = drop, drop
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
        row.stepper, control = stepper, stepper
    elseif kind == "action" then
        local button = W.Button(row, spec.button or "Open", nil, 22)
        place(button)
        button:SetScript("OnClick", function()
            W.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            spec.run()
            changed()
        end)
        draw = function(on) button:SetLook(on) end
        row.button, control = button, button
    end

    -- the height of the texts, and room around the control
    local function fit()
        local h = S.rowH + W.Extra(label) + W.Extra(desc)
        if control then h = math.max(h, math.ceil(control:GetHeight() or 0) + 16) end
        row:SetHeight(h)
    end
    -- the label and the line under it take what the controls leave of the width
    function row:SetRowWidth(w)
        self:SetWidth(w)
        local room = math.max(60, w - TextX(spec) - rightW - 8)
        label:SetWidth(room)
        desc:SetWidth(room)
        fit()
    end
    row:SetRowWidth(width)

    function row:SetFolded(on)
        if chevron then chevron:SetRotation(on and math.pi / 2 or 0) end
    end

    local refreshTip -- set below
    function row:Refresh()
        local on = usable()
        desc:SetText(Value(spec.desc) or "")
        label:SetAlpha(on and 1 or 0.45)
        desc:SetAlpha(on and 1 or 0.45)
        if draw then draw(on) end
        fit()
        refreshTip()
    end

    local function tipTitle()
        if Value(spec.tip) or spec.command or spec.image or (spec.needs and #spec.needs() > 0) then return spec.label end
    end
    local function tipText() return Value(spec.tip) end
    local function tipImage()
        local image = spec.image
        if not (image and image.on) then return image end
        local on = spec.get()
        return {
            path = on and image.on or image.off, width = image.width, height = image.height,
            caption = on and IMAGE_ON or IMAGE_OFF,
        }
    end
    local function atRow(tooltip) PlaceRowTip(tooltip, row) end
    local extra = { command = spec.command, image = tipImage, needs = spec.needs }
    --@do-not-package@
    local ownImage = spec.image
    function row:SetDemoImage(image)
        spec.image = image or ownImage
    end
    --@end-do-not-package@
    -- the switch and the button open the tooltip at the row too, so the row owns all three
    refreshTip = W.Tip(row, tipTitle, tipText, PlaceRowTip, extra)
    if row.switch then W.Tip(row.switch, tipTitle, tipText, atRow, extra) end
    if row.button then W.Tip(row.button, tipTitle, tipText, atRow, extra) end
    return row
end
Pages.Row = NewRow

-- Lays the groups out in the scroll area. A group is a section: { title =, rows =, head =
-- function(heading) } where head may add to the heading and returns the width it takes at
-- the heading's right end. Returns the rows, and a function that places them again after
-- their heights changed.
local function FillRows(scroll, groups, width, changed)
    local child = scroll.child
    child:SetWidth(width)
    local rows, placed = {}, {}
    local function fold(key)
        return { toggle = function()
            Pages.SetFolded(key, not Pages.Folded(key))
            changed()
        end }
    end
    for i, group in ipairs(groups) do
        if group.title then
            local head = W.Section(child, group.title)
            local foldKey = group.fold
            if foldKey then head:MakeFoldable(fold(foldKey).toggle) end
            head:Fit(width, group.head and group.head(head))
            placed[#placed + 1] = { frame = head, before = i > 1 and HEAD_GAP_ABOVE or 0, after = HEAD_GAP_UNDER, foldKey = foldKey }
        end
        for j, spec in ipairs(group.rows) do
            local nextSpec = group.rows[j + 1]
            local masterKey = spec.feature and nextSpec and (nextSpec.indent or 0) > (spec.indent or 0)
                and (spec.feature.unit.path .. "/" .. spec.feature.id) or nil
            local row = NewRow(child, spec, width, changed, masterKey and fold(masterKey))
            placed[#placed + 1] = { frame = row, before = 0, after = 0, row = true, foldKey = masterKey, newBlock = spec.newBlock }
            rows[#rows + 1] = row
        end
    end

    -- A section's rows stand in one box with a hairline between two rows; the heading stays
    -- above it. Where the module declared a break, the rows after it stand in a box of their
    -- own, a little below the one before. A row that is folded away (its section, or a master
    -- above it) is hidden and takes no room. marks: the boxes shown now, { box, rules, rows,
    -- top, bottom, dim }.
    local marks = {}
    local sectionBoxes = {}
    local function scanSections()
        local list, current = {}, nil
        for _, p in ipairs(placed) do
            if not p.row then
                current = { head = p, rows = {} }
                list[#list + 1] = current
            elseif p.frame:IsShown() then
                local split = p.newBlock and current ~= nil and #current.rows > 0
                if not current or split then
                    current = { rows = {}, gap = split }
                    list[#list + 1] = current
                end
                current.rows[#current.rows + 1] = p
            end
        end
        for i = #list, 1, -1 do
            if #list[i].rows == 0 then table.remove(list, i) end
        end
        return list
    end
    local function sectionPads(list)
        local above, below = {}, {}
        for _, section in ipairs(list) do
            above[section.rows[1]] = SECTION_PAD + (section.gap and BLOCK_GAP or 0)
            below[section.rows[#section.rows]] = SECTION_PAD
        end
        return above, below
    end
    local function drawSections(list)
        for i, section in ipairs(list) do
            if not sectionBoxes[i] then
                local frame = CreateFrame("Frame", nil, child)
                frame:SetFrameLevel(child:GetFrameLevel())
                W.Panel(frame, C.sectionFill, C.lineSoft)
                sectionBoxes[i] = { box = frame, rules = {} }
            end
            local m = sectionBoxes[i]
            local first, last = section.rows[1], section.rows[#section.rows]
            m.top, m.bottom, m.rows = first.top - SECTION_PAD, last.bottom + SECTION_PAD, section.rows
            m.dim = true
            for _, p in ipairs(section.rows) do
                local enabled = p.frame.spec.enabled
                if p.frame.spec.kind ~= "note" and not (enabled and enabled() == false) then m.dim = false end
            end
            m.box:ClearAllPoints()
            m.box:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -m.top)
            m.box:SetPoint("BOTTOMRIGHT", child, "TOPLEFT", width, -m.bottom)
            m.box:SetAlpha(m.dim and GROUP_OFF or 1)
            m.box:Show()
            for r = 2, #section.rows do
                local rule = m.rules[r - 1]
                if not rule then
                    rule = m.box:CreateTexture(nil, "ARTWORK")
                    rule:SetColorTexture(unpack(C.sectionRule))
                    rule:SetHeight(1)
                    m.rules[r - 1] = rule
                end
                local row = section.rows[r]
                rule:ClearAllPoints()
                rule:SetPoint("TOPLEFT", m.box, "TOPLEFT", TextX(row.frame.spec), m.top - row.top)
                rule:SetPoint("TOPRIGHT", m.box, "TOPRIGHT", -SECTION_RULE_END, m.top - row.top)
                rule:Show()
                m.rules[r - 1].row = row
            end
            for r = #section.rows, #m.rules do m.rules[r].row = nil m.rules[r]:Hide() end
            marks[#marks + 1] = m
        end
        for i = #list + 1, #sectionBoxes do sectionBoxes[i].box:Hide() end
    end

    -- Hides the rows of a folded section and the rows under a folded master, at any level.
    local function applyFolds()
        local sectionFolded, masterLevel = false, nil
        for _, p in ipairs(placed) do
            if not p.row then
                sectionFolded = p.foldKey ~= nil and Pages.Folded(p.foldKey)
                masterLevel = nil
                if p.foldKey then p.frame:SetFolded(sectionFolded) end
                p.after = sectionFolded and 0 or HEAD_GAP_UNDER
            else
                local level = p.frame.spec.indent or 0
                if masterLevel and level <= masterLevel then masterLevel = nil end
                p.hidden = sectionFolded or masterLevel ~= nil
                if p.hidden then
                    p.frame:Hide()
                elseif p.wasHidden then
                    p.frame:Show()
                end
                p.wasHidden = p.hidden
                if p.foldKey then
                    local folded = Pages.Folded(p.foldKey)
                    p.frame:SetFolded(folded)
                    if folded and not p.hidden then masterLevel = level end
                end
            end
        end
    end

    local function layout()
        applyFolds()
        local sections = scanSections()
        local above, below = sectionPads(sections)
        local y = 0
        for _, p in ipairs(placed) do
            if not p.hidden then
                y = y + p.before + (above[p] or 0)
                p.top = y
                p.frame:SetPoint("TOPLEFT", 0, -y)
                y = y + p.frame:GetHeight()
                p.bottom = y
                y = y + p.after + (below[p] or 0)
            end
        end
        scroll:SetContentHeight(y + 10)
        for i = #marks, 1, -1 do marks[i] = nil end
        drawSections(sections)
    end
    layout()
    return rows, layout, marks
end

---------------------------------------------------------------------------------------------
-- The card: things stacked top to bottom
---------------------------------------------------------------------------------------------

local PAD = 14
Pages.PAD = PAD

-- The button beside a command on a card, before and after the player has a macro of the
-- command: its word, and its tooltip's title and text.
local MACRO = {
    create = {
        "Create macro", "Save this command",
        "The first click saves the macro in General Macros if there's room. Otherwise, it goes in your "
            .. "character's list. Click again or drag from the button to put the macro on your cursor.",
    },
    pickUp = {
        "Macro", "Add to an action bar",
        "Click or drag here to put it on your cursor. Click a slot to place it.",
    },
}

-- Gives frame the methods that stack things in it top to bottom, PAD from its left edge and
-- inner wide. frame.y is where the next one goes. frame:Restack() places them all again,
-- after a text changed and with it the height of what holds it.
local function Stack(frame, inner)
    frame.y, frame.items = PAD, {}

    local function place(self, item)
        if item.hidden then
            local hidden = item.hidden()
            item.region:SetShown(not hidden)
            if hidden then return end
        end
        self.y = self.y + item.gap
        item.region:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + item.x, -self.y)
        local h = item.h
        if type(h) == "function" then h = h() end
        self.y = self.y + (h or item.region:GetHeight() or 0)
    end
    -- puts a region under what is there; h: its height, a number or a function that returns
    -- it; nil: the region's own. hidden: a function; while it returns true the region is
    -- hidden and takes no room.
    function frame:Add(region, gap, h, x, hidden)
        self.top = self.top or self.y
        local item = { region = region, gap = gap or 0, h = h, x = x or 0, hidden = hidden }
        self.items[#self.items + 1] = item
        place(self, item)
    end
    function frame:Restack()
        self.y = self.top or self.y
        for _, item in ipairs(self.items) do place(self, item) end
    end
    function frame:Paragraph(str, color, gap, size)
        local fs = W.Text(self, "GameFontHighlightSmall", size or 11, color or C.textSoft)
        fs:SetWidth(inner)
        fs:SetWordWrap(true)
        fs:SetSpacing(2)
        fs:SetText(str)
        self:Add(fs, gap, function() return math.ceil(fs:GetStringHeight() or 12) end)
        return fs
    end
    function frame:Caption(str, gap)
        local fs = W.Caption(self, str)
        self:Add(fs, gap or 16, 12)
        return fs
    end
    -- a caption with a chevron: a click on either hides or shows what the caller adds with
    -- `hidden` = the function this returns. key: where the state is saved (Pages.Folded); it
    -- is folded until the player opens it. Also returns the caption's frame. Its Reveal(true)
    -- shows what is folded without saving that, until a click or Reveal(false).
    function frame:FoldCaption(str, key)
        local holder = CreateFrame("Frame", nil, self)
        holder:SetSize(inner, 12)
        holder.title = W.Caption(holder, str)
        holder.title:SetPoint("LEFT", 0, 0)
        local revealed = false
        local function folded() return not revealed and Pages.Folded(key, true) end
        holder.chevron, holder.hit = W.FoldChevron(holder, holder.title, function()
            local was = folded()
            revealed = false
            Pages.SetFolded(key, not was, true)
            self:Restack()
        end, 10, 4)
        function holder:Reveal(on) revealed = on end
        self:Add(holder, 16, function()
            holder.chevron:SetFolded(folded())
            return 12
        end)
        return folded, holder
    end
    function frame:Rule(gap)
        local line = self:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(unpack(C.lineQuiet))
        line:SetSize(inner, 1)
        self:Add(line, gap or 12, 1)
    end
    -- a status light with a name and, right of it, a word; x: indented by that much. A name
    -- too long for the room left of the word wraps and the light grows.
    function frame:Light(name, gap, x)
        local holder = CreateFrame("Frame", nil, self)
        local w = inner - (x or 0)
        holder:SetSize(w, 16)
        local dot = W.Dot(holder, 8)
        dot:SetPoint("LEFT", holder, "TOPLEFT", 1, -8)
        local word = W.Text(holder, "GameFontHighlightSmall", 10, C.textDim)
        word:SetPoint("RIGHT", holder, "TOPRIGHT", 0, -8)
        word:SetJustifyH("RIGHT")
        local text = W.Text(holder, "GameFontHighlightSmall", 11, C.text)
        text:SetPoint("LEFT", 16, 0)
        local function fit()
            local taken = (word:GetText() or "") ~= "" and math.ceil(word:GetStringWidth() or 0) + 8 or 0
            text:SetWidth(math.max(40, w - 16 - taken))
            holder:SetHeight(16 + W.Extra(text))
        end
        text:SetText(name)
        fit()
        self:Add(holder, gap or 4, nil, x)
        function holder:Set(color, str)
            dot:SetColor(color)
            word:SetText(str or "")
            fit()
        end
        function holder:SetName(str)
            text:SetText(str)
            fit()
        end
        holder.label = text
        return holder
    end
    -- command lines: the command, and under it what it does. hidden: as in Add. A command with
    -- `macro` (the name for its macro) has a button at the right end of its line, in one of
    -- two states (MACRO). While the player has no macro of the command, a click creates it.
    -- Once there is one, a click or a drag puts it on the cursor. Restack reads the state
    -- again. self.macros lists the buttons.
    function frame:Commands(list, hidden)
        for i, command in ipairs(list) do
            local line = CreateFrame("Frame", nil, self)
            line:SetSize(inner, 13)
            local fs = W.Text(line, "GameFontHighlightSmall", 11, C.goldSoft)
            fs:SetPoint("TOPLEFT", 0, 0)
            fs:SetText(command[1])
            local button
            local function state() return AE.Commands.HasMacro(command[1]) and MACRO.pickUp or MACRO.create end
            if command.macro then
                button = W.Button(line, "", nil, 16, 10)
                button:SetPoint("RIGHT", line, "TOPRIGHT", 0, -7) -- centered on the first line
                local refreshTip = W.Tip(button, function() return state()[2] end, function() return state()[3] end)
                button:SetScript("OnClick", function()
                    W.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
                    if state() == MACRO.create then
                        AE.Commands.CreateMacro(command[1], command.macro)
                    else
                        AE.Commands.PickUpMacro(command[1])
                    end
                    self:Restack()
                    refreshTip()
                end)
                button:RegisterForDrag("LeftButton")
                button:SetScript("OnDragStart", function()
                    if state() == MACRO.pickUp then AE.Commands.PickUpMacro(command[1]) end
                end)
                self.macros = self.macros or {}
                self.macros[#self.macros + 1] = button
            end
            self:Add(line, i == 1 and 8 or 6, function()
                local taken = 0
                if button then
                    button:SetLabel(state()[1])
                    taken = button:GetWidth() + 8
                end
                fs:SetWidth(inner - taken)
                line:SetHeight(13 + W.Extra(fs))
                return line:GetHeight()
            end, nil, hidden)
            local what = W.Text(self, "GameFontHighlightSmall", 11, C.textDim)
            what:SetWidth(inner)
            what:SetText(command[2])
            self:Add(what, 2, function() return 12 + W.Extra(what) end, nil, hidden)
        end
    end
    return frame
end
Pages.Stack = Stack

-- width: S.cardW if nil
local function NewCard(page, width)
    width = width or S.cardW
    local card = CreateFrame("Frame", nil, page)
    card:SetPoint("TOPLEFT", 0, 0)
    card:SetPoint("BOTTOMLEFT", 0, 0)
    card:SetWidth(width)
    W.Panel(card, C.card, C.lineSoft)
    card.width = width
    return Stack(card, width - 2 * PAD)
end

-- The card on the left of a module page and of the Settings page. It scrolls when what it
-- holds is too long; card.plate is what stands on the page.
local function PageCard(page)
    local plate = CreateFrame("Frame", nil, page)
    plate:SetPoint("TOPLEFT", 0, 0)
    plate:SetPoint("BOTTOMLEFT", 0, 0)
    plate:SetWidth(S.cardW)
    W.Panel(plate, C.card, C.lineSoft)
    local view = W.Scroll(plate)
    view:SetPoint("TOPLEFT", 0, 0)
    view:SetPoint("BOTTOMRIGHT", -14, 0)
    local card = view.child
    card:SetWidth(S.cardW - 14)
    card.width, card.plate, card.view = S.cardW, plate, view
    Stack(card, S.cardW - 2 * PAD)
    local restack = card.Restack
    function card:Restack()
        restack(self)
        view:SetContentHeight(self.y + PAD)
    end
    return card
end

-- The first thing on a card: icon, name, and under the name a light with the status. A name or
-- status too long for one line wraps and the head grows.
local function CardHead(card, iconPath, title)
    local head = CreateFrame("Frame", nil, card)
    head:SetSize(card.width - 2 * PAD, 36)
    local icon = head:CreateTexture(nil, "ARTWORK")
    icon:SetSize(36, 36)
    icon:SetPoint("TOPLEFT", 0, 0)
    W.SetIcon(icon, iconPath)
    local name = W.Text(head, "GameFontNormalLarge", 15, C.gold)
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    name:SetWidth(card.width - 2 * PAD - 46)
    name:SetText(title)
    local dot = W.Dot(head, 8)
    local status = W.Text(head, "GameFontHighlightSmall", 11, C.textSoft)
    status:SetWidth(card.width - 2 * PAD - 62)
    -- the first line centered on the dot
    status:SetPoint("TOPLEFT", dot, "TOPRIGHT", 6, (W.LineHeight(status) - 8) / 2)
    card:Add(head, 0, function()
        local extra = W.Extra(name)
        dot:SetPoint("TOPLEFT", icon, "TOPRIGHT", 11, -23 - extra)
        head:SetHeight(36 + extra + W.Extra(status))
        return head:GetHeight()
    end)
    return icon, dot, status, name
end

Pages.Card, Pages.CardHead = NewCard, CardHead

---------------------------------------------------------------------------------------------
-- What a module's state reads as
---------------------------------------------------------------------------------------------

-- The state of an addon folder as the game reports it, and of a module that is not installed.
local function AddOnWord(state)
    if state == "loaded" then return C.good, "Loaded" end
    if state == "off" then return C.warn, "Not loaded" end
    return C.idle, "Not installed"
end
Pages.AddOnWord = AddOnWord

-- An installed module or integration whose addon is not installed.
local ADDON_MISSING = "Addon missing"

-- A module's state as a light and one or two words (sidebar, Settings page, minimap tooltip).
local function StateOf(unit)
    if unit.state == "active" then return C.good, "Running" end
    if unit.state == "off" then return C.idle, "Off" end
    if unit.state == "conflict" then return C.warn, "Addon conflict" end
    if unit.state == "error" then return C.bad, unit.module and "Integration load error" or "Module load error" end
    if unit.state == "outdated" then return C.warn, "Needs update" end
    if unit.state == "inactive" then return C.warn, "Not loaded" end
    return C.idle, ADDON_MISSING
end
Pages.StateOf = StateOf

-- An integration's light on a module's card: about the addon it connects to.
local function IntegrationState(integration)
    if integration.state == "off" then return C.idle, "Off" end
    if integration.state == "error" or integration.state == "outdated" or integration.state == "conflict" then
        return StateOf(integration) -- its addon is there, and still it does not run
    end
    local state = integration.addon and AE.AddOnState(integration.addon)
    if state and state ~= "missing" then return AddOnWord(state) end
    return StateOf(integration)
end

-- INTEGRATIONS on a module's card: a light for each integration. under(integration) may add
-- what stands under its light. refresh collects what redraws the lights. more: how many
-- lights the caller adds after these.
local function IntegrationLights(card, module, refresh, under, more)
    if #module.integrations + (more or 0) == 0 then return end
    card:Caption("INTEGRATIONS")
    for i, integration in ipairs(module.integrations) do
        local light = card:Light(integration.label, i == 1 and 8 or 4)
        light:EnableMouse(true)
        W.Tip(light, integration.label, integration.desc)
        refresh[#refresh + 1] = function() light:Set(IntegrationState(integration)) end
        if under then under(integration) end
    end
end
Pages.IntegrationLights = IntegrationLights

-- The light and the words under the name on a module's own page: about its addon.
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
        return title .. " is not installed", "Install " .. title .. ", then restart the game. Check that it is enabled in the AddOns list."
    elseif module.state == "inactive" then
        return title .. " is not loaded", "Check that " .. title .. " is enabled for this character in the AddOns list, then reload."
    elseif module.state == "conflict" then
        return "Addon conflict", "Disable " .. module.conflict .. " in the AddOns list, then reload."
    elseif module.state == "outdated" then
        return "This module needs a newer AllExtensions", "Update AllExtensions, then restart the game."
    elseif module.state == "error" then
        return "Module load error",
            "Check for a module update. Use the switch on the left to turn the module off.\n\n"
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
        return "Blocked by " .. unit.conflict .. "."
    elseif unit.state == "outdated" then
        return "This integration needs a newer AllExtensions."
    elseif unit.state == "error" then
        return "Check for an integration update.\n" .. (unit.error or "")
    end
end

---------------------------------------------------------------------------------------------
-- Rows from declarations
---------------------------------------------------------------------------------------------

-- What a feature needs in another section, as { text, met } in the order declared: the
-- phrase after "Needs", without the period.
local function OtherNeeds(feat)
    local list = {}
    -- an integration's label also names its author; a sentence names the addon alone
    local function section(unit)
        return unit.module and unit.addonTitle or unit.label
    end
    local function named(need)
        return ("\"%s\" in %s"):format(need.label, section(need.unit))
    end
    for _, need in ipairs(feat.needs) do
        if need.unit ~= feat.unit and need.label then
            list[#list + 1] = { text = named(need), met = need.running }
        end
    end
    local module = feat.unit.module or feat.unit
    for _, entry in ipairs(feat.needsLater) do
        local need = F.Later(feat, entry)
        local integration = module.integrationById[entry.integration]
        if need and need.label then
            list[#list + 1] = { text = named(need), met = need.running }
        elseif integration then
            list[#list + 1] = { text = "the " .. section(integration) .. " integration", met = need ~= nil and need.running }
        else
            list[#list + 1] = { text = "an integration that isn't installed", met = false }
        end
    end
    return list
end

-- The line under a feature's label: what it does, or why it cannot run.
local function FeatureLine(feat)
    if feat.error then return "The feature failed to start." end
    if feat.blocked then return "Blocked by " .. feat.blocked .. "." end
    for _, need in ipairs(OtherNeeds(feat)) do
        if not need.met then return "Needs " .. need.text .. "." end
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
            image = setting.image, indent = level, enabled = usable, width = setting.width,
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
            command = action.command and action.command.text, image = action.image, indent = level, enabled = usable,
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
                command = feat.command and feat.command.text, image = feat.image,
                desc = function() return FeatureLine(feat) end,
                needs = function()
                    local texts = {}
                    for i, need in ipairs(OtherNeeds(feat)) do texts[i] = need.text end
                    return texts
                end,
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

    -- A break starts a new block at the next row that is drawn after it. It does nothing with
    -- no row above it or none after it, so a block is never empty.
    local broken = false
    for _, row in ipairs(unit.rows) do
        local n = #rows
        if row.kind == "feature" then
            if top[row.feature] then add(row.feature, 0) end
        elseif row.kind == "setting" then
            settingRow(row.setting, 0, active)
        elseif row.kind == "action" then
            actionRow(row.action, 0, active)
        elseif row.kind == "break" then
            broken = n > 0
        else
            rows[#rows + 1] = { kind = "note", text = row.text }
        end
        if broken and #rows > n then
            rows[n + 1].newBlock = true
            broken = false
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
Pages.SourceLine = SourceLine

-- Under the head of a module's card: its description, and who made which version.
local function About(card, desc, source)
    if desc then card:Paragraph(desc, C.textSoft, 12) end
    local by = SourceLine(source)
    if by then card:Paragraph(by, C.textDim, 6, 10) end
end
Pages.About = About

function Pages.Module(parent, module)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    local card = PageCard(page)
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

    About(card, module.desc, module.loadedSource or module.source)

    -- Several folders offer this module (forks): which one runs.
    if #module.sources > 1 then
        card:Caption("SOURCE")
        local drop = W.Dropdown(card, S.cardW - 2 * PAD, SourceOptions(module), function(addon) Units.SetSource(module, addon) end)
        card:Add(drop, 8)
        W.Tip(drop, "Source", SOURCE_TIP:format("module"))
        page.source = drop
        refresh[#refresh + 1] = function() drop:SetValue(module.source.addon) end
    end

    IntegrationLights(card, module, refresh)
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
    -- The commands the module gave a summary. A row's tooltip shows the command of its own
    -- switch or button, so this list is folded until the player opens it.
    if #module.commandList > 0 then
        local folded
        folded, page.commands = card:FoldCaption("USEFUL COMMANDS", module.id .. ":commands")
        card:Commands(module.commandList, folded)
        -- A command that was not understood opens the page to show these: without a click,
        -- until the page is left.
        function page:ShowCommands()
            self.commands:Reveal(true)
            card:Restack()
        end
        page:SetScript("OnHide", function() page.commands:Reveal(false) end)
    end
    card:Restack()

    -- right side: the sections, or why there are none
    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", card.plate, "TOPRIGHT", BODY_GAP, 0)
    body:SetPoint("BOTTOMRIGHT", 0, 0)
    local bodyW = parent.contentWidth - S.cardW - BODY_GAP
    local rows, layout, marks = {}, nil, {}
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
                title = integration.label, rows = list, fold = integration.path,
                head = function(head)
                    -- the integration's own switch, at the right end of its heading
                    local switch = W.Switch(head, function(on) Units.SetEnabled(integration, on) end)
                    switch:SetPoint("RIGHT", -4, -2)
                    local source = integration.loadedSource or integration.source
                    W.Tip(switch, source.title or integration.label, function()
                        local text = integration.desc or ""
                        local who = SourceLine(source)
                        if who then text = text .. (text ~= "" and "\n\n" or "") .. who end
                        return text
                    end)
                    page.sections[integration.id] = switch
                    refresh[#refresh + 1] = function() switch:SetChecked(Units.IsEnabled(integration)) end
                    return 52
                end,
            }
        end
        local scroll = W.Scroll(body)
        scroll:SetPoint("TOPLEFT", 0, 0)
        scroll:SetPoint("BOTTOMRIGHT", -18, 0)
        rows, layout, marks = FillRows(scroll, groups, bodyW - 18, function() AE:RefreshUI() end)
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
        title:SetWidth(bodyW - 40)
        title:SetText(head or "No options")
        local para = W.Text(box, "GameFontHighlight", 12, C.textSoft)
        para:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
        para:SetWidth(bodyW - 40)
        para:SetWordWrap(true)
        para:SetSpacing(3)
        para:SetText(text or "This module has no options.")
        box:SetHeight(math.max(96, 64 + W.Extra(title) + math.ceil(para:GetStringHeight() or 14)))
    end

    page.rows, page.enable, page.card, page.marks = rows, enable, card, marks -- for the offline tests
    function page:Refresh()
        local color, words = StatusOf(module)
        dot:SetColor(color)
        status:SetText(words)
        enable:SetChecked(Units.IsEnabled(module))
        for _, fn in ipairs(refresh) do fn() end
        for _, row in ipairs(rows) do row:Refresh() end
        if layout then layout() end
        card:Restack()
    end
    return page
end

---------------------------------------------------------------------------------------------
-- Settings page
---------------------------------------------------------------------------------------------

--@do-not-package@
-- "/ae tooltip demo" puts a demo image into the tooltip of each row of the Settings page (until
-- the next reload). The files are in Assets\do-not-package, a folder the zip leaves out. The
-- list follows the rows: the pair stands at a row with a switch.
local function DemoImage(file, width, height)
    return { path = Tex("do-not-package\\" .. file), width = width, height = height }
end
local function DemoPair(on, off, width, height)
    return { on = Tex("do-not-package\\" .. on), off = Tex("do-not-package\\" .. off), width = width, height = height }
end
local TIP_DEMO = {
    DemoImage("tip-256", 256, 128),
    DemoImage("tip-128", 128, 64),
    DemoImage("tip-512", 512, 256),
    DemoPair("tip-on-256.png", "tip-off-256.png", 256, 128),
}
local tipDemo = false

AE:AddCommand({
    name = "tooltip demo",
    get = function() return tipDemo end,
    set = function(on)
        tipDemo = on and true or false
        AE:Open("settings")
    end,
})
--@end-do-not-package@

function Pages.Settings(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    local card = PageCard(page)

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
    local openModule = {}
    for i, module in ipairs(AE.order) do openModule[i] = "/ae " .. module.id end
    card:Commands({
        { "/ae  or  /allextensions", "Open or close the window" },
        { #openModule > 0 and table.concat(openModule, ", ") or "/ae <module>", "Open a module" },
        { "/ae minimap", "Show or hide the minimap button" },
        { "/ae reset", "Center both windows and reset their size" },
        --@do-not-package@
        { "/ae browse demo", "Toggle the demo and open Browse modules" },
        { "/ae sidebar demo", "Show or hide demo entries in the sidebar" },
        { "/ae tooltip demo", "Show or hide demo images in tooltips" },
        --@end-do-not-package@
    })
    card:Paragraph("Case and punctuation don't matter. /ae rxp focus and /ae rxpfocus do the same thing.", C.textDim, 10)
    card:Restack()

    local groups = {
        {
            title = "Window",
            rows = {
                {
                    kind = "choice", label = "Size", desc = "Sets the size of both AllExtensions windows.",
                    tip = "The list shows only sizes that fit both windows on your screen. If your saved size is too large, the windows use the largest size listed. Your saved size takes effect again when it fits.",
                    options = AE.UI.SizeChoices, width = 100,
                    get = function() return math.floor(AE.UI.Scale() * 100 + 0.5) end,
                    set = function(percent) AE.UI.SetScale(percent / 100) end,
                },
                {
                    kind = "action", label = "Position and size", button = "Reset",
                    desc = "Centers both windows at 100 %, or at the screen limit if it's lower.",
                    command = "/ae reset",
                    run = function() AE.UI.ResetWindow() end,
                },
            },
        },
        {
            title = "Minimap",
            rows = {
                {
                    kind = "toggle", label = "Show minimap button",
                    command = "/ae minimap",
                    tip ="Click the button to open or close the window. Drag it to move it around the minimap. You can also open the window with /ae or from the minimap's addon list if your client has one.",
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
                    desc = "Hides modules marked \"Addon missing\" or \"Not loaded\" from the sidebar.",
                    get = function() return AE.db.ui.onlyUsable and true or false end,
                    set = function(on)
                        AE.db.ui.onlyUsable = on or nil
                        AE.UI.LayoutSidebar()
                    end,
                },
            },
        },
    }

    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", card.plate, "TOPRIGHT", BODY_GAP, 0)
    body:SetPoint("BOTTOMRIGHT", 0, 0)
    local scroll = W.Scroll(body)
    scroll:SetPoint("TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", -18, 0)
    local rows, layout, marks = FillRows(scroll, groups, parent.contentWidth - S.cardW - BODY_GAP - 18, function() AE:RefreshUI() end)

    page.rows, page.card, page.marks, page.scroll = rows, card, marks, scroll -- for the offline tests
    function page:Refresh()
        for _, entry in ipairs(lights) do
            entry.light:Set(StateOf(entry.module))
        end
        --@do-not-package@
        for i, row in ipairs(rows) do row:SetDemoImage(tipDemo and TIP_DEMO[(i - 1) % #TIP_DEMO + 1]) end
        --@end-do-not-package@
        for _, row in ipairs(rows) do row:Refresh() end
        layout()
        card:Restack()
    end
    return page
end
