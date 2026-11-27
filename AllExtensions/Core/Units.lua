-- Modules and integrations ("units" in the code): finding them, choosing which folder runs,
-- loading, and where each one stands.
--
-- A unit is an addon folder that is load on demand and says in its TOC what it is:
--
--   ## X-AllExtensions-API: 1               the API it was written for
--   ## X-AllExtensions-Module: rxp          a module: this is its id
--   ## X-AllExtensions-Name: RestedXP       its name in the window
--   ## X-AllExtensions-Addon: RXPGuides     the addon it is for (none: it needs no addon)
--   ## X-AllExtensions-AddonTitle: RestedXP Guides
--   ## X-AllExtensions-AddonIcon: <texture inside that addon, used while it is installed>
--   ## X-AllExtensions-Uses: questdata, route    the shared jobs it asks
--   ## X-AllExtensions-Conflicts: RXPQuestFocus  addons that do the same job
--
-- An integration has, next to the lines above:
--
--   ## X-AllExtensions-Integration: questie   its id, and
--   ## X-AllExtensions-Module: rxp            the module it belongs to
--
-- Everything the window says about a unit that is not loaded comes from those lines and from
-- the TOC's Title, Notes, Author and Version. No code of the unit runs for that.
--
-- Sources. Several folders may carry the same id: the original and its forks. Each is a
-- "source" of the unit. One source runs. Which one is saved the first time the unit is seen
-- and changes only when the player picks another, so a folder that turns up later never takes
-- over by itself. Features, settings and the unit's own data are saved under the id, so a fork
-- starts with what the player had.
--
-- States: "active", or why not: "off" (turned off here), "missing" / "inactive" (its addon is
-- not installed / not loaded), "conflict" (an addon that does the same job is loaded),
-- "outdated" (it needs a newer AllExtensions), "error" (it could not be loaded), and for an
-- integration "idle" (its module does not run).

local _, AE = ...
local F, Store, Jobs = AE.Features, AE.Store, AE.Jobs

local Units = {}
AE.Units = Units

AE.modules = {} -- id -> module
AE.order = {}   -- modules in the sidebar's order
Units.sourceByAddon = {}

local ID = "^[a-z][a-z0-9%-]*$"
-- words /ae understands or keeps for the window's own commands: a module of that name could
-- not be opened. tools/catalog.py reads the list from this line.
local RESERVED = { settings = 1, options = 1, config = 1, minimap = 1, reset = 1, browse = 1, sidebar = 1 }
-- the order players know; other modules follow by name
local OWN_ORDER = { rxp = 1, almanac = 2, qol = 3 }
Units.DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function Split(text)
    local list = {}
    for part in tostring(text or ""):gmatch("[^,;]+") do
        part = part:match("^%s*(.-)%s*$")
        if part ~= "" then list[#list + 1] = part end
    end
    return list
end

-- The game's own words for why an addon did not load ("Dependency missing").
local function ReasonText(reason)
    if type(reason) ~= "string" or reason == "" then return "The game could not load this addon." end
    local text = rawget(_G, "ADDON_" .. reason)
    if type(text) == "string" then return text end
    return "The game could not load this addon (" .. reason .. ")."
end

local function Bump(unit)
    local module = unit.module or unit
    module.version = module.version + 1
end
Units.Bump = Bump

---------------------------------------------------------------------------------------------
-- Finding
---------------------------------------------------------------------------------------------

local function ReadSource(index)
    local addon, title, notes, _, reason = AE.AddOnInfo(index)
    if type(addon) ~= "string" then return nil end
    local moduleId = AE.Meta(addon, "X-AllExtensions-Module")
    if not moduleId then return nil end
    if reason == "DISABLED" then return nil end -- turned off in the game's AddOns list
    local integrationId = AE.Meta(addon, "X-AllExtensions-Integration")
    local source = {
        addon = addon, kind = integrationId and "integration" or "module",
        id = integrationId or moduleId, moduleId = moduleId,
        name = AE.Meta(addon, "X-AllExtensions-Name"), title = title, notes = notes,
        author = AE.Meta(addon, "Author"), version = AE.Meta(addon, "Version"),
        website = AE.Meta(addon, "X-Website"), icon = AE.Meta(addon, "IconTexture"),
        needs = AE.Meta(addon, "X-AllExtensions-Addon"),
        needsTitle = AE.Meta(addon, "X-AllExtensions-AddonTitle"),
        needsIcon = AE.Meta(addon, "X-AllExtensions-AddonIcon"),
        uses = Split(AE.Meta(addon, "X-AllExtensions-Uses")),
        conflicts = Split(AE.Meta(addon, "X-AllExtensions-Conflicts")),
    }
    -- What keeps this folder from running, whatever the player does in the window.
    local api = tonumber(AE.Meta(addon, "X-AllExtensions-API"))
    source.api = api
    if not api then
        source.problem = "The TOC needs a numeric X-AllExtensions-API value."
    elseif api > AE.API_VERSION then
        source.outdated = true
    elseif not AE.IsLoadOnDemand(addon) then
        source.problem = "The TOC needs LoadOnDemand: 1."
    elseif source.kind == "module" and not source.icon then
        source.problem = "The TOC needs IconTexture."
    elseif source.kind == "integration" and not source.needs then
        source.problem = "The integration's TOC needs X-AllExtensions-Addon."
    elseif reason and reason ~= "DEMAND_LOADED" and not reason:find("^DEP_") then
        source.problem = ReasonText(reason)
    end
    for _, job in ipairs(source.uses) do
        if not Jobs.Get(job) then source.outdated = true end
    end
    return source
end

local function NewUnit(kind, id, module)
    local unit = {
        kind = kind, id = id, module = module, path = module and (module.id .. "+" .. id) or id,
        sources = {}, sourceByAddon = {}, state = "idle", version = 0,
        features = {}, featureById = {}, rows = {}, settingById = {},
    }
    unit.db, unit.cdb = Store.For(unit)
    unit.settings = F.Proxy("the " .. kind .. " '" .. id .. "'", unit.settingById)
    if module then
        module.integrations[#module.integrations + 1] = unit
        module.integrationById[id] = unit
    else
        unit.integrations, unit.integrationById = {}, {}
        unit.listeners, unit.shared = {}, {}
        unit.commandIndex, unit.commandList = {}, {}
        AE.modules[id] = unit
        AE.order[#AE.order + 1] = unit
    end
    return unit
end

-- What the window says about the unit: taken from the source that runs.
local function Describe(unit)
    local source = unit.loadedSource or unit.source
    unit.addon = source.needs
    unit.addonTitle = source.needs and (source.needsTitle or source.needs) or nil
    unit.desc = source.notes
    unit.uses, unit.conflicts = source.uses, source.conflicts
    if unit.module then
        unit.label = (unit.addonTitle or source.name or unit.id) .. (source.author and (" · " .. source.author) or "")
    else
        unit.label = source.name or source.title or unit.id
    end
end

-- The source that runs: the saved one. The shortest folder name stands in the first time
-- (a fork usually adds to the original's name) and when the saved folder is gone.
local function Choose(unit)
    table.sort(unit.sources, function(a, b)
        if #a.addon ~= #b.addon then return #a.addon < #b.addon end
        return a.addon < b.addon
    end)
    local source = unit.sourceByAddon[unit.db.source or ""]
    if not source then
        source = unit.sources[1]
        unit.db.source = source.addon
    end
    unit.source = source
    Describe(unit)
end

function Units.Discover()
    local sources = {}
    for index = 1, AE.NumAddOns() do
        local source = ReadSource(index)
        if source then
            if not source.id:match(ID) or not source.moduleId:match(ID) or RESERVED[source.moduleId] then
                AE.Note(source.addon, "its id is not lowercase letters, digits and hyphens, or it is a word /ae uses")
            else
                sources[#sources + 1] = source
            end
        end
    end
    local function add(unit, source)
        source.unit = unit
        unit.sources[#unit.sources + 1] = source
        unit.sourceByAddon[source.addon] = source
        Units.sourceByAddon[source.addon] = source
    end
    for _, source in ipairs(sources) do
        if source.kind == "module" then add(AE.modules[source.id] or NewUnit("module", source.id), source) end
    end
    for _, source in ipairs(sources) do
        local module = source.kind == "integration" and AE.modules[source.moduleId]
        if module then add(module.integrationById[source.id] or NewUnit("integration", source.id, module), source) end
    end
    for _, module in ipairs(AE.order) do
        Choose(module)
        for _, integration in ipairs(module.integrations) do Choose(integration) end
        table.sort(module.integrations, function(a, b) return a.label:lower() < b.label:lower() end)
    end
    table.sort(AE.order, function(a, b)
        local oa, ob = OWN_ORDER[a.id] or 100, OWN_ORDER[b.id] or 100
        if oa ~= ob then return oa < ob end
        return a.label:lower() < b.label:lower()
    end)
end

-- A module's icon: the IconTexture of its addon's TOC, else the texture inside that addon its
-- own TOC names (only while the addon is installed: the path is missing otherwise), else the
-- module's own IconTexture.
function AE.ModuleIcon(module)
    local source = module.loadedSource or module.source
    if module.addon then
        local fromToc = AE.Meta(module.addon, "IconTexture")
        if fromToc then return fromToc end
        if source.needsIcon and AE.AddOnState(module.addon) ~= "missing" then return source.needsIcon end
    end
    return source.icon or Units.DEFAULT_ICON
end

---------------------------------------------------------------------------------------------
-- Loading and states
---------------------------------------------------------------------------------------------

-- The unit that declares itself while its folder loads. kind: "module" or "integration".
function Units.Loading(addon, kind)
    local source = Units.sourceByAddon[addon]
    if not source or source.kind ~= kind then
        error(("AllExtensions: the TOC of %s does not say it is %s"):format(tostring(addon),
            kind == "module" and "a module" or "an integration"), 3)
    end
    local unit = source.unit
    if unit.loading ~= source then
        error(("AllExtensions: %s was not loaded by AllExtensions. Its TOC needs LoadOnDemand: 1, and its features are declared while its files load."):format(addon), 3)
    end
    return unit
end

-- A need in another integration whose integration has loaded and does not declare the feature.
local function CheckLater(unit)
    local module = unit.module or unit
    local units = { module }
    for _, integration in ipairs(module.integrations) do units[#units + 1] = integration end
    for _, owner in ipairs(units) do
        for _, feat in ipairs(owner.features) do
            for _, entry in ipairs(feat.needsLater) do
                local integration = module.integrationById[entry.integration]
                if not entry.reported and integration and integration.loadedSource
                    and not integration.featureById[entry.feature] then
                    entry.reported = true
                    AE.Report(owner.path, ("feature '%s' needs '%s/%s', which %s does not declare")
                        :format(feat.id, entry.integration, entry.feature, entry.integration))
                end
            end
        end
    end
end

local function Load(unit)
    local source = unit.source
    unit.loading = source
    local ok, loaded, reason = pcall(AE.LoadAddOn, source.addon)
    unit.loading = nil
    if ok and loaded then
        unit.loadedSource = source
        AE.Commands.Link(unit)
        CheckLater(unit)
        return true
    end
    unit.loadFailed = true
    unit.error = ok and ReasonText(reason) or tostring(loaded)
    AE.Note(unit.path, source.addon .. " did not load: " .. unit.error)
    return false
end

-- Where the unit stands. A unit that may run and is not loaded yet is loaded here.
local function StateOf(unit)
    if unit.module and unit.module.state ~= "active" then return "idle" end
    if unit.db.enabled == false then return "off" end
    if unit.loadedSource then return "active" end -- what is loaded stays loaded
    local source = unit.source
    if source.outdated then return "outdated" end
    if source.problem then
        unit.error = source.problem
        return "error"
    end
    if unit.loadFailed then return "error" end
    unit.conflict = nil
    for _, addon in ipairs(unit.conflicts) do
        if AE.Present(addon) then unit.conflict = addon end
    end
    if unit.conflict then return "conflict" end
    local addonState = unit.addon and AE.AddOnState(unit.addon) or "loaded"
    if addonState == "missing" then return "missing" end
    if addonState ~= "loaded" then return "inactive" end
    return Load(unit) and "active" or "error"
end

local function SetState(unit, state)
    if unit.state ~= state then
        unit.state = state
        Bump(unit)
    end
end

-- All features of the units in one order where each comes after the features it needs: the
-- order declared, except where a need in another integration points ahead. A feature that
-- reaches one still being walked is in a circle; it is returned in the second table.
local function Order(units)
    local order, state, circle = {}, {}, {}
    local function visit(feat)
        if state[feat] then return state[feat] == "done" end
        state[feat] = "walking"
        for _, need in ipairs(feat.needs) do
            if visit(need) == false then circle[feat] = true end
        end
        for _, entry in ipairs(feat.needsLater) do
            local need = F.Later(feat, entry)
            if need and visit(need) == false then circle[feat] = true end
        end
        state[feat] = "done"
        order[#order + 1] = feat
        return true
    end
    for _, unit in ipairs(units) do
        for _, feat in ipairs(unit.features) do visit(feat) end
    end
    return order, circle
end

-- Turns each feature of a module and its integrations on or off to match what the player
-- chose and what can run. Off: last of that order first, so nothing loses what it needs while
-- it still runs. On: first first.
function Units.Apply(module)
    local units = { module }
    for _, integration in ipairs(module.integrations) do units[#units + 1] = integration end
    local order, circle = Order(units)
    local want = {}
    for _, feat in ipairs(order) do
        local ok = feat.unit.state == "active" and not feat.error and F.Wanted(feat) and not circle[feat]
        feat.blocked = nil
        for _, addon in ipairs(feat.conflicts) do
            if AE.Present(addon) then feat.blocked = addon end
        end
        ok = ok and not feat.blocked
        for _, need in ipairs(feat.needs) do ok = ok and want[need] end
        for _, entry in ipairs(feat.needsLater) do
            local need = F.Later(feat, entry)
            ok = ok and need ~= nil and want[need] == true
        end
        want[feat] = ok and true or false
    end
    for i = #order, 1, -1 do
        if order[i].running and not want[order[i]] then F.TurnOff(order[i]) end
    end
    for _, feat in ipairs(order) do
        if want[feat] and not feat.running then
            local ready = true
            for _, need in ipairs(feat.needs) do ready = ready and need.running end
            for _, entry in ipairs(feat.needsLater) do
                local need = F.Later(feat, entry)
                ready = ready and need ~= nil and need.running
            end
            if ready and not F.TurnOn(feat) then Bump(feat.unit) end
        end
    end
end

local function Evaluate(module)
    SetState(module, StateOf(module))
    for _, integration in ipairs(module.integrations) do SetState(integration, StateOf(integration)) end
    Units.Apply(module)
end

-- Loading a unit loads an addon, which lands here again: one round at a time.
local evaluating, again = false, false

function Units.EvaluateAll()
    if evaluating then
        again = true
        return
    end
    evaluating = true
    repeat
        again = false
        for _, module in ipairs(AE.order) do Evaluate(module) end
    until not again
    evaluating = false
    AE:RefreshUI()
end

-- Another addon finished loading: a module that waited for it can start now.
function Units.OnAddonLoaded(addon)
    if Units.sourceByAddon[addon] then return end -- one of ours: Load deals with it
    Units.EvaluateAll()
end

function Units.OnLogin()
    Units.EvaluateAll()
    for _, module in ipairs(AE.order) do
        for _, feat in ipairs(module.features) do F.FlushLogin(feat) end
        for _, integration in ipairs(module.integrations) do
            for _, feat in ipairs(integration.features) do F.FlushLogin(feat) end
        end
    end
end

---------------------------------------------------------------------------------------------
-- What the player changes
---------------------------------------------------------------------------------------------

-- The switch of a module or an integration. It takes effect at once: features go off, or the
-- folder is loaded and its features go on.
function Units.SetEnabled(unit, on)
    unit.db.enabled = on and true or false
    Bump(unit)
    Units.EvaluateAll()
end

function Units.IsEnabled(unit)
    return unit.db.enabled ~= false
end

function Units.SetFeature(feat, on)
    F.SetWanted(feat, on)
    Units.Apply(feat.unit.module or feat.unit)
    AE:RefreshUI()
end

-- Why a feature's switch cannot be used right now, or nil.
function Units.Locked(feat)
    if feat.unit.state ~= "active" then return "unit" end
    if feat.error then return "error" end
    if feat.blocked then return "conflict" end
    for _, need in ipairs(feat.needs) do
        if not need.running then return "needs" end
    end
    for _, entry in ipairs(feat.needsLater) do
        local need = F.Later(feat, entry)
        if not (need and need.running) then return "needs" end
    end
    return nil
end

-- Another folder for this unit. Code cannot be unloaded, so it runs from the next load on.
function Units.SetSource(unit, addon)
    if not unit.sourceByAddon[addon] then return end
    unit.db.source = addon
    unit.source = unit.sourceByAddon[addon]
    if not unit.loadedSource then
        unit.loadFailed, unit.error = nil, nil
        Describe(unit)
    end
    Bump(unit)
    Units.EvaluateAll()
end

-- True while a unit runs from another folder than the one chosen.
function AE:NeedsReload()
    for _, module in ipairs(self.order) do
        if module.loadedSource and module.loadedSource ~= module.source then return true end
        for _, integration in ipairs(module.integrations) do
            if integration.loadedSource and integration.loadedSource ~= integration.source then return true end
        end
    end
    return false
end
