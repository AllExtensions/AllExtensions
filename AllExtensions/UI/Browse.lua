-- The Browse modules window: the modules in a list with a search box and filters, and on the
-- right the details of the one chosen. A window of its own, opened from the sidebar
-- (UI\Sidebar.lua); it stands above the main window and is not one of its pages.
--
-- The list holds the installed modules and the catalog's modules that are not installed. The
-- game cannot reach the internet: the catalog is a data file in the core
-- (Core\CatalogData.lua), written by tools\catalog.py.

local _, AE = ...
local T, W, Pages = AE.Theme, AE.Widgets, AE.Pages
local C, S, Tex = T.color, T.size, T.Tex
local unpack = unpack or table.unpack
local UI, Units = AE.UI, AE.Units
local Sidebar = UI.Sidebar

local Browse = {}
UI.Browse = Browse

local TITLE = "Browse modules"
local HINT = "Search by name, description, author, addon, integration, or source"
local ONLY = "Only for your addons"
local ONLY_LINE = "Hides modules that need an addon you don't have."
local NONE = "No matching modules"
local OPEN = "Open module page"
local OPEN_HIDDEN = "This module's sidebar entry is hidden. To open its page, turn off \"Hide modules for unloaded addons\" in Settings."
local STATUS = "Status"
local STATUS_OPTIONS = {
    { key = "all", label = "All" },
    { key = "installed", label = "Installed" },
    { key = "missing", label = "Not installed" },
}
local DATE = "Catalog from %s"
local LINK = "PROJECT LINK"
local LINK_OF = "For %s"
local COPY = "Click the link to select it. Copy with Ctrl+C (Cmd+C on Mac)."
local RESTART = "Restart the game after installing. A reload won't find new addon folders."
local TURNED_OFF = "If %s is turned off in the AddOns list, enable it and reload."
local SHOW_LINK = "Click: show its link"
local SHOW_MODULE_LINK = "Click: show the module's link"

local ROW_GAP = 2
local LIST_W = S.browseW - 2 * S.inset - S.sidebarGap - S.browseCardW
local ROW_W = LIST_W - 22 -- 6 on each side, 10 for the scroll bar
local INNER = S.browseCardW - 2 * Pages.PAD
local BODY_W = INNER - 2  -- the details that scroll: room for the scroll bar

local frame, search, only, filterW, statusText, statusDrop, date, scroll, empty, side, blank
local rows, cards = {}, {} -- entry key -> its row, its details
local listed = {}          -- the keys of the entries in the list now, top down
local chosen               -- the chosen entry's key
local wanted = "all"       -- the Status dropdown's choice, for the session

---------------------------------------------------------------------------------------------
-- The catalog
---------------------------------------------------------------------------------------------

-- The catalog's modules, or nil: no data, a format this version does not read, or none.
local function CatalogModules()
    local catalog = AE.Catalog
    if type(catalog) ~= "table" or catalog.format ~= 1 or type(catalog.modules) ~= "table" then return nil end
    if #catalog.modules == 0 then return nil end
    return catalog.modules
end

-- The catalog's texts come from other people's repositories. Each one that is drawn goes
-- through here: no escape code of the game (|c, |T, |H) works in it, and it has no line
-- breaks.
local function Plain(text)
    if type(text) ~= "string" then return nil end
    return (text:gsub("\r\n", " "):gsub("%c", " "):gsub("|", "||"))
end

local function List(value)
    return type(value) == "table" and value or {}
end

-- The folders that offer a catalog module: its own, then the other sources.
local function Folders(c)
    local folders = { c.folder }
    for _, source in ipairs(List(c.sources)) do folders[#folders + 1] = source.folder end
    return folders
end

-- What the search looks in, in lower case: the texts given and the texts in the lists given.
local function Find(...)
    local texts = {}
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if type(value) == "string" then
            texts[#texts + 1] = value
        elseif type(value) == "table" then
            for _, text in ipairs(value) do
                if type(text) == "string" then texts[#texts + 1] = text end
            end
        end
    end
    return table.concat(texts, "\n"):lower()
end

---------------------------------------------------------------------------------------------
-- Entries
---------------------------------------------------------------------------------------------

-- What the window lists, top down: one entry per installed module, in the sidebar's order,
-- then the catalog's modules that are not installed, by name. An entry:
--   key                  unique: the module's id
--   name, icon, desc     the row and the details
--   author, version      the details
--   addon, addonTitle    the folder and the name of the addon the module extends; nil: none
--   find                 the texts the search looks in, in lower case
--   module               the installed module (Core\Units.lua); nil while it is not installed
--   catalog              its entry in the catalog, if it has one
--   found                (not installed) one of its folders, which the game has but does not
--                        load: it is turned off in the AddOns list
local function FromModule(module, c)
    local more = {}
    for _, source in ipairs(module.sources) do
        more[#more + 1] = Find(source.name or source.title, source.notes, source.author, source.addon)
    end
    for _, integration in ipairs(module.integrations) do
        for _, source in ipairs(integration.sources) do
            more[#more + 1] = Find(source.needsTitle or source.needs, source.notes, source.author)
        end
    end
    local running = module.loadedSource or module.source
    return {
        key = module.id, module = module, catalog = c,
        name = module.label, icon = AE.ModuleIcon(module), desc = module.desc,
        author = running.author, version = running.version,
        addon = module.addon, addonTitle = module.addonTitle,
        find = Find(module.label, module.desc, running.author, module.addon, module.addonTitle, more,
            c and List(c.more), c and Folders(c)),
    }
end

-- A module of the catalog that is not installed. A game icon is shown; without one, the
-- default icon.
local function FromCatalog(c)
    local found
    for _, folder in ipairs(Folders(c)) do
        if type(folder) == "string" and AE.AddOnState(folder) ~= "missing" then found = found or folder end
    end
    local icon = type(c.icon) == "string" and c.icon:lower():find("^interface[\\/]icons[\\/]") and c.icon
    local addon = type(c.addon) == "string" and c.addon or nil
    return {
        key = c.id, catalog = c, found = found,
        name = Plain(c.name) or Plain(c.id), icon = icon or Units.DEFAULT_ICON, desc = Plain(c.desc),
        author = Plain(c.author), version = Plain(c.version),
        addon = addon, addonTitle = addon and Plain(c.addonTitle or addon),
        find = Find(c.name, c.desc, c.author, addon, c.addonTitle, List(c.more), Folders(c)),
        order = (type(c.name) == "string" and c.name or c.id):lower(),
    }
end

function Browse.Entries()
    local byId, others = {}, {}
    for _, c in ipairs(CatalogModules() or {}) do
        if type(c) == "table" and type(c.id) == "string" and not byId[c.id] then
            byId[c.id] = c
            if not AE.modules[c.id] then others[#others + 1] = FromCatalog(c) end
        end
    end
    table.sort(others, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    local list = {}
    for _, module in ipairs(AE.order) do list[#list + 1] = FromModule(module, byId[module.id]) end
    for _, entry in ipairs(others) do list[#list + 1] = entry end
    return list
end

local function Installed(entry)
    return entry.module ~= nil or entry.found ~= nil
end

local function StateOf(entry)
    if entry.module then return Pages.StateOf(entry.module) end
    return Pages.AddOnWord(entry.found and "off" or "missing")
end

-- Every word typed is in one of the entry's texts. Not case sensitive.
local function Matches(entry, words)
    for _, word in ipairs(words) do
        if not entry.find:find(word, 1, true) then return false end
    end
    return true
end

-- "Only for your addons": the module needs no addon, or its addon is installed here.
local function Mine(entry)
    return not entry.addon or AE.AddOnState(entry.addon) ~= "missing"
end

-- The entries the search, the switch and the Status dropdown leave in the list.
local function Filter(entries)
    local words = {}
    for word in search:GetText():lower():gmatch("%S+") do words[#words + 1] = word end
    local list = {}
    for _, entry in ipairs(entries) do
        local shown = wanted == "all" or (wanted == "installed") == Installed(entry)
        if shown and (not AE.db.ui.onlyMyAddons or Mine(entry)) and Matches(entry, words) then list[#list + 1] = entry end
    end
    return list
end

---------------------------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------------------------

local function NewRow(key)
    local b = CreateFrame("Button", nil, scroll.child)
    b:SetSize(ROW_W, S.browseRowH)
    local on = W.Shape(b, b, Tex("fill4"), { layer = "BACKGROUND", color = C.chosen })
    local mark = b:CreateTexture(nil, "ARTWORK")
    mark:SetColorTexture(unpack(C.accent))
    mark:SetWidth(2)
    mark:SetPoint("TOPLEFT", 1, -8)
    mark:SetPoint("BOTTOMLEFT", 1, 8)
    local hover = W.Shape(b, b, Tex("fill4"), { layer = "HIGHLIGHT", color = { 1, 0.80, 0.45, 0.07 } })
    hover:SetBlendMode("ADD")

    local icon = b:CreateTexture(nil, "OVERLAY")
    icon:SetSize(28, 28)
    icon:SetPoint("TOPLEFT", 10, -9)
    local status = W.Text(b, "GameFontHighlightSmall", 11, C.textSoft)
    status:SetPoint("TOPRIGHT", -12, -9)
    status:SetJustifyH("RIGHT")
    local dot = W.Dot(b, 7)
    dot:SetPoint("RIGHT", status, "LEFT", -6, 0)
    -- the name wraps beside the status, the description under it: the row grows
    local name = W.Text(b, "GameFontNormal", 13, C.sideText)
    name:SetPoint("TOPLEFT", 48, -8)
    local desc = W.Text(b, "GameFontDisableSmall", 11, C.textDim)
    desc:SetWidth(ROW_W - 60)

    b:SetScript("OnClick", function()
        if key ~= chosen then W.Sound("IG_CHARACTER_INFO_TAB") end
        chosen = key
        Browse.Refresh()
    end)

    function b:Set(entry, isOn)
        W.SetIcon(icon, entry.icon)
        name:SetText(entry.name)
        desc:SetText(entry.desc or "")
        local color, words = StateOf(entry)
        dot:SetColor(color)
        status:SetText(words)
        name:SetWidth(math.max(40, ROW_W - 80 - math.ceil(status:GetStringWidth() or 0)))
        local extra = W.Extra(name)
        desc:SetPoint("TOPLEFT", 48, -27 - extra)
        self:SetHeight(S.browseRowH + extra + W.Extra(desc))
        local dim = not (entry.module and Sidebar.Usable(entry.module))
        on:SetShown(isOn)
        mark:SetShown(isOn)
        local c = isOn and C.chosenText or (dim and C.textDim or C.sideText)
        name:SetTextColor(c[1], c[2], c[3])
        icon:SetDesaturated(dim and not isOn)
        icon:SetAlpha((dim and not isOn) and 0.5 or 1)
    end
    b.icon, b.state = icon, status -- for the offline tests
    return b
end

---------------------------------------------------------------------------------------------
-- The details of the chosen module
---------------------------------------------------------------------------------------------

-- A source's word: whether it is the one chosen in the Source dropdown, and whether it runs.
local function SourceState(unit, source)
    if source.outdated then return C.warn, "Needs update" end
    if source.problem then return C.bad, unit.module and "Integration load error" or "Module load error" end
    local loaded = unit.loadedSource
    if source == unit.source then
        if loaded and loaded ~= source then return C.warn, "After reload" end
        return C.good, "Selected"
    end
    if source == loaded then return C.warn, "Until reload" end
    return C.idle, "Not selected"
end

-- A light for each folder that offers the unit; x: indented by that much.
local function SourceLights(body, unit, refresh, x)
    for i, source in ipairs(unit.sources) do
        local light = body:Light(source.addon, (i == 1 and not x) and 8 or 4, x)
        light:EnableMouse(true)
        W.Tip(light, source.title or source.addon, function()
            local text = source.notes or ""
            local by = Pages.SourceLine(source)
            if by then text = text .. (text ~= "" and "\n\n" or "") .. by end
            return text
        end)
        refresh[#refresh + 1] = function() light:Set(SourceState(unit, source)) end
    end
end

-- The lines the catalog adds to a module's details, as { name, folder, author, link }: its
-- integrations and, when it has more than one, its folders. For an installed module only
-- those the game does not find.
local function CatalogLines(entry)
    local c, integrations, sources = entry.catalog, {}, {}
    if not c then return integrations, sources end
    local function wanted(folder)
        return type(folder) == "string" and not (entry.module and AE.AddOnState(folder) ~= "missing")
    end
    for _, i in ipairs(List(c.integrations)) do
        if type(i) == "table" and wanted(i.folder) then
            local author = Plain(i.author)
            integrations[#integrations + 1] = {
                name = (Plain(i.addonTitle or i.addon or i.name) or Plain(i.id) or i.folder) .. (author and (" · " .. author) or ""),
                folder = i.folder, author = author, link = Plain(i.link),
            }
        end
    end
    if #List(c.sources) > 0 then
        local own = { folder = c.folder, author = c.author, link = c.link }
        for _, source in ipairs({ own, unpack(List(c.sources)) }) do
            if type(source) == "table" and wanted(source.folder) then
                sources[#sources + 1] = {
                    name = Plain(source.folder), folder = source.folder, author = Plain(source.author), link = Plain(source.link),
                }
            end
        end
    end
    return integrations, sources
end

-- The details. Below the head they scroll when they are too long; the link and the button
-- stay at the bottom.
local function NewCard(entry)
    local module = entry.module
    local card = Pages.Card(side, S.browseCardW)
    local refresh = {}
    local icon, dot, status, name = Pages.CardHead(card, entry.icon, entry.name)
    card.icon, card.state, card.name = icon, status, name -- for the offline tests
    card:Rule(12)

    local view = W.Scroll(card)
    card:Add(view, 0, 0, -Pages.PAD)
    view.child:SetWidth(S.browseCardW - 16)
    local body = Pages.Stack(view.child, BODY_W)
    body.y = 0
    Pages.About(body, entry.desc, entry)
    if entry.found then body:Paragraph(TURNED_OFF:format(Plain(entry.found)), C.warn, 8) end

    if entry.addon then
        body:Caption("EXTENDS")
        local light = body:Light(entry.addonTitle, 8)
        refresh[#refresh + 1] = function() light:Set(Pages.AddOnWord(AE.AddOnState(entry.addon))) end
    end

    -- Lines with a link of their own put it into the link box. Without a link of the module
    -- (an installed one) the first of them is the one shown first.
    local moduleLink = entry.catalog and Plain(entry.catalog.link)
    local own = not Installed(entry) and moduleLink and { name = entry.name, link = moduleLink } or nil
    local links, shown, Show = {}, nil, nil
    local function catalogLine(line, gap)
        local light = body:Light(line.name, gap)
        refresh[#refresh + 1] = function() light:Set(Pages.AddOnWord(AE.AddOnState(line.folder))) end
        local hit = CreateFrame("Button", nil, light)
        hit:SetPoint("TOPLEFT", -4, 2)
        hit:SetPoint("BOTTOMRIGHT", 4, -2)
        if not (line.link and line.link ~= moduleLink and AE.AddOnState(line.folder) == "missing") then
            W.Tip(hit, line.name)
            return
        end
        local glow = hit:CreateTexture(nil, "HIGHLIGHT")
        glow:SetAllPoints()
        glow:SetColorTexture(unpack(C.hover))
        line.light = light
        links[#links + 1] = line
        hit:SetScript("OnClick", function()
            W.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Show((shown == line and own) and own or line)
        end)
        W.Tip(hit, line.name, function()
            if shown ~= line then return SHOW_LINK end
            return own and SHOW_MODULE_LINK or nil
        end)
        card.links[line.name] = hit
    end
    card.links = {}

    local integrations, sources = CatalogLines(entry)
    if module then
        if #module.sources > 1 or #sources > 0 then
            body:Caption("SOURCES")
            SourceLights(body, module, refresh)
            for _, line in ipairs(sources) do catalogLine(line, 4) end
        end
        Pages.IntegrationLights(body, module, refresh, function(integration)
            if #integration.sources > 1 then SourceLights(body, integration, refresh, 16) end
        end, #integrations)
        for i, line in ipairs(integrations) do catalogLine(line, (i == 1 and #module.integrations == 0) and 8 or 4) end
    else
        if #sources > 0 then
            body:Caption("SOURCES")
            for i, line in ipairs(sources) do catalogLine(line, i == 1 and 8 or 4) end
        end
        if #integrations > 0 then
            body:Caption("INTEGRATIONS")
            for i, line in ipairs(integrations) do catalogLine(line, i == 1 and 8 or 4) end
        end
    end

    local bottom = Pages.PAD
    if module then
        local open = W.Button(card, OPEN, INNER, 24)
        open:SetPoint("BOTTOMLEFT", Pages.PAD, Pages.PAD)
        open:SetMotionScriptsWhileDisabled(true) -- a greyed-out button still says why
        open:SetScript("OnClick", function()
            W.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            AE:Open(module.id)
            frame:Hide()
        end)
        W.Tip(open, function()
            if not Sidebar.Listed(module) then return OPEN end
        end, OPEN_HIDDEN)
        card.open = open
        bottom = bottom + 24 + 8
    end

    local first = own or links[1]
    if first then
        local block = CreateFrame("Frame", nil, card)
        Pages.Stack(block, INNER)
        block.y = 0
        block:Rule(0)
        block:Caption(LINK, 10)
        local whose = W.Text(block, "GameFontHighlightSmall", 11, C.textSoft)
        whose:SetWidth(INNER)
        block:Add(whose, 6, function() return 13 + W.Extra(whose) end)
        local copy = W.CopyBox(block, INNER)
        block:Add(copy, 5)
        block:Paragraph(COPY, C.textDim, 6, 10)
        block:Paragraph(RESTART, C.textDim, 3, 10)
        block:SetPoint("BOTTOMLEFT", 0, bottom)
        block:SetPoint("BOTTOMRIGHT", 0, bottom)
        view:SetPoint("BOTTOMRIGHT", block, "TOPRIGHT", -16, 8)
        Show = function(item)
            shown = item
            whose:SetText(LINK_OF:format(item.name))
            copy:SetValue(item.link)
            block:Restack()
            block:SetHeight(block.y)
            for _, line in ipairs(links) do
                local c = line == shown and C.chosenText or C.goldSoft
                line.light.label:SetTextColor(c[1], c[2], c[3])
            end
        end
        Show(first)
        card.box, card.whose, card.copy = copy.box, whose, copy
    else
        view:SetPoint("BOTTOMRIGHT", -16, bottom)
    end
    view:SetContentHeight(body.y + 10)

    card.version, card.catalog = module and module.version, AE.Catalog
    card.view = view
    card.body = body
    function card:Refresh()
        local color, words = StateOf(entry)
        dot:SetColor(color)
        status:SetText(words)
        if self.open then self.open:SetLook(Sidebar.Listed(module)) end
        for _, fn in ipairs(refresh) do fn() end
        body:Restack()
        view:SetContentHeight(body.y + 10)
        self:Restack()
    end
    return card
end

-- What the details show depends on where the module stands and on the catalog. When that
-- changes they are built again; frames cannot be deleted, so the old ones stay hidden.
local function CardFor(entry)
    local card = cards[entry.key]
    if card and (card.version ~= (entry.module and entry.module.version) or card.catalog ~= AE.Catalog) then
        card:Hide()
        card = nil
    end
    if not card then
        card = NewCard(entry)
        cards[entry.key] = card
    end
    return card
end

---------------------------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------------------------

local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if left and top then
        AE.db.window.browseLeft, AE.db.window.browseTop = left, top
    end
end

local function Place()
    local db = AE.db.window
    frame:ClearAllPoints()
    if db.browseLeft and db.browseTop then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.browseLeft, db.browseTop)
    else
        frame:SetPoint("CENTER")
    end
end

local function Build()
    frame = W.Window("AllExtensionsBrowseFrame", S.browseW, S.browseH, "DIALOG", SavePosition) -- above the main window
    frame:SetScale(UI.Scale())
    Place()

    local glyph = frame:CreateTexture(nil, "ARTWORK")
    glyph:SetSize(18, 18)
    glyph:SetPoint("TOPLEFT", 18, -16)
    glyph:SetTexture(Tex("search"))
    glyph:SetVertexColor(C.accent[1], C.accent[2], C.accent[3])
    local title = W.Text(frame, "GameFontNormalLarge", 16, C.gold)
    title:SetPoint("LEFT", glyph, "RIGHT", 10, 0)
    title:SetText(TITLE)
    date = W.Text(frame, "GameFontDisableSmall", 10, C.textDim)
    date:SetPoint("RIGHT", frame.close, "LEFT", -12, 0)
    date:SetJustifyH("RIGHT")
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(C.line))
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 12, -S.browseLine)
    line:SetPoint("TOPRIGHT", -12, -S.browseLine)

    -- left: the search box, the switch and the Status dropdown, the list
    search = W.Input(frame, LIST_W, HINT, function() Browse.Refresh() end)
    search:SetPoint("TOPLEFT", S.inset, -S.browseTop)
    statusText = W.Text(frame, "GameFontHighlightSmall", 11, C.textSoft)
    statusText:SetText(STATUS)
    statusDrop = W.Dropdown(frame, nil, STATUS_OPTIONS, function(key)
        wanted = key
        Browse.Refresh()
    end)
    -- the switch's row: what the Status dropdown leaves, the whole width without it
    filterW = LIST_W - statusDrop:GetWidth() - 8 - math.ceil(statusText:GetStringWidth() or 0) - 12
    only = Pages.Row(frame, {
        kind = "toggle", label = ONLY, desc = ONLY_LINE,
        get = function() return AE.db.ui.onlyMyAddons and true or false end,
        set = function(on) AE.db.ui.onlyMyAddons = on or nil end,
    }, filterW, function() Browse.Refresh() end)
    only:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -4)
    statusDrop:SetPoint("RIGHT", only, "LEFT", LIST_W, 0)
    statusText:SetPoint("RIGHT", statusDrop, "LEFT", -8, 0)
    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", only, "BOTTOMLEFT", 0, -4)
    list:SetPoint("BOTTOMLEFT", S.inset, S.inset)
    list:SetWidth(LIST_W)
    W.Panel(list, C.sunken, C.lineSoft)
    scroll = W.Scroll(list)
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -16, 6)
    scroll.child:SetWidth(ROW_W)
    empty = W.Text(list, "GameFontHighlight", 12, C.textDim)
    empty:SetPoint("TOP", 0, -28)
    empty:SetText(NONE)

    -- right: the details of the chosen module, or an empty plate while nothing is listed
    side = CreateFrame("Frame", nil, frame)
    side:SetPoint("TOPRIGHT", -S.inset, -S.browseTop)
    side:SetPoint("BOTTOMRIGHT", -S.inset, S.inset)
    side:SetWidth(S.browseCardW)
    blank = CreateFrame("Frame", nil, side)
    blank:SetAllPoints()
    W.Panel(blank, C.card, C.lineSoft)

    frame:SetScript("OnShow", function() Browse.Refresh() end)
end

-- Redraws the window. Cheap, and does nothing while it is closed. UI.Refresh calls it.
function Browse.Refresh()
    if not (frame and frame:IsShown()) then return end
    only:Refresh()
    local entries = Browse.Entries()
    -- the Status dropdown only while the catalog has a module that is not installed
    local offered = false
    for _, entry in ipairs(entries) do
        if not Installed(entry) then offered = true end
    end
    if not offered then wanted = "all" end
    statusText:SetShown(offered)
    statusDrop:SetShown(offered)
    statusDrop:SetValue(wanted)
    only:SetRowWidth(offered and filterW or LIST_W)
    local day = CatalogModules() and AE.Catalog.date
    day = type(day) == "string" and day:match("^%d%d%d%d%-%d%d%-%d%d$") or nil
    date:SetText(day and DATE:format(day) or "")
    date:SetShown(day ~= nil)

    local list = Filter(entries)
    -- the chosen entry stays chosen while it is listed; otherwise the first one is
    local current
    for _, entry in ipairs(list) do
        if entry.key == chosen then current = entry end
    end
    current = current or list[1]
    if current then chosen = current.key end

    local y, placed = 0, {}
    listed = {}
    for _, entry in ipairs(list) do
        local row = rows[entry.key] or NewRow(entry.key)
        rows[entry.key] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:Show()
        row:Set(entry, entry == current)
        placed[entry.key] = true
        listed[#listed + 1] = entry.key
        y = y + row:GetHeight() + ROW_GAP
    end
    for key, row in pairs(rows) do
        if not placed[key] then row:Hide() end
    end
    scroll:SetContentHeight(math.max(0, y - ROW_GAP))
    empty:SetShown(current == nil)

    for key, card in pairs(cards) do
        if not (current and key == current.key) then card:Hide() end
    end
    if current then
        local card = CardFor(current)
        card:Show()
        card:Refresh()
    end
    blank:SetShown(current == nil)
end

function Browse.Open()
    if not AE.db then return end -- before the saved settings are in
    if not frame then
        local ok, err = pcall(Build)
        if not ok then
            -- half built: drop it, so the next try starts clean
            if frame then frame:Hide() end
            frame, rows, cards, listed = nil, {}, {}, {}
            error(err, 0)
        end
    end
    frame:Show()
    frame:Raise()
end

function Browse.IsShown()
    return frame ~= nil and frame:IsShown()
end

-- The Size setting and Reset of the main window (UI\MainFrame.lua) apply here too.
function Browse.Fit()
    if frame then UI.FitWindow(frame, SavePosition) end
end

function Browse.Reset()
    local db = AE.db.window
    db.browseLeft, db.browseTop = nil, nil
    if not frame then return end
    frame:SetScale(UI.Scale())
    Place()
end

-- For the offline tests (tests\scenarios.lua).
function Browse.Peek()
    return {
        frame = frame, search = search, only = only, empty = empty, blank = blank,
        statusText = statusText, statusDrop = statusDrop, date = date,
        rows = rows, cards = cards, listed = listed, chosen = chosen,
    }
end

--@do-not-package@
-- "/ae browse demo" shows demo modules in place of the catalog's, until it is called again or
-- the game reloads.
local function Demo(id, name, desc, more)
    local folder = "AllExtensions_" .. name:gsub("[^%w]", "")
    local entry = {
        id = id, folder = folder, name = name, icon = "Interface\\Icons\\INV_Misc_Note_01", desc = desc,
        author = "Mira", version = "1.0.0", link = "https://github.com/mira-addons/" .. folder,
        integrations = {}, sources = {}, more = {},
    }
    for key, value in pairs(more or {}) do entry[key] = value end
    if entry.icon == false then entry.icon = nil end
    return entry
end

local DEMO = { format = 1, date = "2026-11-27", modules = {
    Demo("guide-notes", "Guide Notes", "Adds your own notes to the steps of a RestedXP guide.", {
        icon = "Interface\\Icons\\INV_Misc_Book_09", addon = "RXPGuides", addonTitle = "RestedXP Guides",
        more = { "RestedXP Guides", "RXPGuides" },
    }),
    Demo("auction-ledger", "Auction Ledger", "Keeps a list of what you sold at the auction house and for how much.", {
        icon = "Interface\\Icons\\INV_Misc_Coin_02", addon = "AuctionLedgerDemo", addonTitle = "Auction Ledger Classic",
        author = "Tomas", version = "2.4.1", link = "https://www.curseforge.com/projects/1828293",
        more = { "Auction Ledger Classic", "AuctionLedgerDemo" },
    }),
    Demo("combat-timer", "Combat Timer", "Shows how long the current fight has lasted.", {
        icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    }),
    Demo("fishing-log", "Fishing Log", "Counts the fish you catch in each zone. Its TOC names a picture file, so the list shows the default icon.", {
        icon = false, author = "Kai",
    }),
    Demo("herb-routes", "Herb Routes", "Routes to the herbs you can gather at your skill.", {
        icon = "Interface\\Icons\\INV_Misc_Herb_07",
        integrations = { {
            id = "tomtom", name = "AllExtensions: Herb Routes for TomTom", folder = "AllExtensions_HerbRoutes_TomTom",
            author = "Jonas", addon = "TomTom", addonTitle = "TomTom",
            link = "https://github.com/jonas-wow/AllExtensions_HerbRoutes_TomTom",
        } },
        more = { "AllExtensions: Herb Routes for TomTom", "Jonas", "TomTom" },
    }),
    Demo("dungeon-notes", "Dungeon Notes", "Shows a short note for each boss when you enter a dungeon.", {
        icon = "Interface\\Icons\\INV_Misc_Map_01",
        sources = { { folder = "AllExtensions_DungeonNotes_Plus", author = "Kai", link = "https://github.com/kai-addons/AllExtensions_DungeonNotes_Plus" } },
        more = { "Kai" },
    }),
    Demo("cooldowns", "Profession Cooldowns and Reagent Tracker for Every Character on Your Account",
        "Tracks the cooldowns of transmutes, salt shakers and other profession crafts on every character of your account, "
        .. "warns you a few minutes before one is ready, and lists the reagents each of your characters has in its bags, "
        .. "its bank and its mail, so that you know who can craft what before you log in to that character. A long text "
        .. "for the demo: the details scroll when they do not fit.", {
        icon = "Interface\\Icons\\INV_Misc_Gem_Variety_01", author = "Somebody With A Very Long Author Name", version = "10.12.3-beta",
        link = "https://github.com/somebody-with-a-very-long-author-name/"
            .. "AllExtensions_ProfessionCooldownsAndReagentTrackerForEveryCharacterOnYourAccount/releases/latest",
        integrations = {
            { id = "altoholic", name = "AllExtensions: Profession Cooldowns for Altoholic", folder = "AllExtensions_Cooldowns_Altoholic",
              author = "Somebody With A Very Long Author Name", addon = "Altoholic", addonTitle = "Altoholic",
              link = "https://github.com/mira-addons/AllExtensions_Cooldowns" },
            { id = "tsm", name = "AllExtensions: Profession Cooldowns for TradeSkillMaster", folder = "AllExtensions_Cooldowns_TSM",
              author = "Ann", addon = "TradeSkillMaster", addonTitle = "TradeSkillMaster",
              link = "https://github.com/ann-wow/AllExtensions_Cooldowns_TSM" },
        },
        sources = { { folder = "AllExtensions_ProfessionCooldownsAndReagentTrackerClassic", author = "Kai",
                      link = "https://github.com/kai-addons/AllExtensions_ProfessionCooldownsAndReagentTrackerClassic" } },
        more = { "AllExtensions: Profession Cooldowns for Altoholic", "Altoholic", "Ann", "TradeSkillMaster", "Kai" },
    }),
    Demo("qol", "Quality of Life", "Adds small helpers for everyday play.", {
        icon = "Interface\\Icons\\INV_Misc_Gear_01", folder = "AllExtensions_QoL", author = "Oldkisik",
        link = "https://github.com/AllExtensions/AllExtensions_QoL",
        integrations = {
            { id = "shortest-path", name = "AllExtensions: Quality of Life for Shortest Path Forever", folder = "AllExtensions_QoL_ShortestPath",
              author = "Oldkisik", addon = "ShortestPathForever", addonTitle = "Shortest Path Forever",
              link = "https://github.com/AllExtensions/AllExtensions_QoL" },
            { id = "bag-sorter", name = "AllExtensions: Quality of Life for Bag Sorter", folder = "AllExtensions_QoL_BagSorter",
              author = "Jonas", addon = "BagSorterDemo", addonTitle = "Bag Sorter",
              link = "https://github.com/jonas-wow/AllExtensions_QoL_BagSorter" },
        },
        sources = { { folder = "AllExtensions_QoL_Lite", author = "Tomas", link = "https://github.com/tomas-addons/AllExtensions_QoL_Lite" } },
        more = { "Bag Sorter", "Jonas", "BagSorterDemo", "Tomas" },
    }),
    Demo("text-check", "Text Check", "Shows |cffff0000a color code|r, |TInterface\\Icons\\INV_Misc_Coin_01:16|t an icon code and |Hurl|h a link code as typed.", {
        author = "|cff00ff00Green|r",
    }),
    Demo("mail-sender", "Mail Sender", "Fills in the mail you send often.", {
        icon = "Interface\\Icons\\INV_Letter_15",
    }),
    Demo("pet-care", "Pet Care", "Reminds you to feed your pet before it gets unhappy.", {
        icon = "Interface\\Icons\\Ability_Hunter_BeastTraining", author = "Ann",
    }),
    Demo("vendor-prices", "Vendor Prices", "Adds the vendor price to ItemTree's recipe cards.", {
        icon = "Interface\\Icons\\INV_Misc_Coin_04", addon = "ItemTree", addonTitle = "ItemTree",
        more = { "ItemTree" },
    }),
} }

local real -- the catalog while the demo is on

AE:AddCommand({
    name = "browse demo",
    get = function() return AE.Catalog == DEMO end,
    set = function(on)
        if on and AE.Catalog ~= DEMO then
            real, AE.Catalog = AE.Catalog, DEMO
        elseif not on and AE.Catalog == DEMO then
            AE.Catalog, real = real, nil
        end
        Browse.Open()
    end,
})
--@end-do-not-package@
