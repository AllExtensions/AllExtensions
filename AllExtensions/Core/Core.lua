-- AllExtensions: small extensions for other addons and a few quality-of-life helpers, in one
-- addon with one settings window.
--
-- How it is put together:
--   * Core\Registry.lua lists the modules. A module is one tab of the window: the extensions
--     for one other addon ("RestedXP", "Almanac", ...) or the Quality of Life helpers.
--   * A module's code lives in Modules\<Name>\*.lua. Each file hands its body to
--     AE:ModulePart(key, function(ns, mod) ... end). Nothing in it runs at file load.
--   * When the saved settings are in (ADDON_LOADED), every module that is switched on and
--     whose addon is loaded runs its parts once, in TOC order. A module that is off or whose
--     addon is missing never runs a line of its code, so it cannot break anything.
--   * Parts describe their options with mod:AddGroup(title, rows); the window draws them
--     (UI\Pages.lua). The module code itself knows nothing about the window.
--   * Commands all go through /ae. Parts add theirs with mod:AddCommand ("/ae rxp focus");
--     see "Commands" at the end of this file.

local ADDON, AE = ...
_G.AllExtensions = AE

AE.name = ADDON
AE.modules = {}  -- key -> module
AE.order = {}    -- modules in tab order
AE.loggedIn = false

---------------------------------------------------------------------------------------------
-- Other addons: loaded, version, installed
---------------------------------------------------------------------------------------------

local CA = _G.C_AddOns

function AE.Meta(addon, field)
    local get = (CA and CA.GetAddOnMetadata) or _G.GetAddOnMetadata
    if not get then return nil end
    local ok, value = pcall(get, addon, field)
    if ok and type(value) == "string" and value ~= "" then return value end
    return nil
end

function AE.IsLoaded(addon)
    local check = (CA and CA.IsAddOnLoaded) or _G.IsAddOnLoaded
    if not check then return false end
    local ok, loaded, finished = pcall(check, addon)
    if not ok then return false end
    -- C_AddOns.IsAddOnLoaded returns "loaded or loading", then "finished loading"
    if finished ~= nil then return (loaded and true or false), (finished and true or false) end
    return loaded and true or false
end

-- "loaded", "off" (installed, not enabled for this character) or "missing"
function AE.AddOnState(addon)
    if AE.IsLoaded(addon) then return "loaded" end
    local info = (CA and CA.GetAddOnInfo) or _G.GetAddOnInfo
    if info then
        local ok, name, _, _, _, reason = pcall(info, addon)
        if ok and name and reason ~= "MISSING" then return "off" end
    end
    return "missing"
end

-- A module's icon: the IconTexture in its addon's TOC, else the addonIcon file inside that
-- addon (only while the addon is installed: the path is missing otherwise), else mod.icon.
function AE.ModuleIcon(mod)
    if not mod.addon then return mod.icon end
    local fromToc = AE.Meta(mod.addon, "IconTexture")
    if fromToc then return fromToc end
    if mod.addonIcon and AE.AddOnState(mod.addon) ~= "missing" then return mod.addonIcon end
    return mod.icon
end

AE.version = AE.Meta(ADDON, "Version") or "dev"

---------------------------------------------------------------------------------------------
-- Errors: nothing is printed to chat. A failing module is marked on its tab, and the error
-- goes to the game's error handler (BugSack and the like pick it up there).
---------------------------------------------------------------------------------------------

AE.errors = {}

-- Keeps the error for /dump AllExtensions.errors, and nothing else. For code that runs often
-- (a tooltip hook): one broken tooltip must not open an error window on every mouse move.
local function Note(where, err)
    local text = where .. ": " .. tostring(err)
    if AE.errors[#AE.errors] == text then return end -- the same thing again
    AE.errors[#AE.errors + 1] = text
    if #AE.errors > 20 then table.remove(AE.errors, 1) end
end
AE.Note = Note

local function Report(where, err)
    Note(where, err)
    local handler = _G.geterrorhandler and _G.geterrorhandler()
    if handler then pcall(handler, ADDON .. " (" .. where .. "): " .. tostring(err)) end
end
AE.Report = Report

-- Runs fn(...); an error is reported and false returned.
function AE.Try(where, fn, ...)
    local ok, a, b, c = pcall(fn, ...)
    if ok then return true, a, b, c end
    Report(where, a)
    return false
end

---------------------------------------------------------------------------------------------
-- Modules
---------------------------------------------------------------------------------------------

local Module = {}
Module.__index = Module

-- Adds a block of option rows to the module's tab. See UI\Pages.lua for the row kinds.
function Module:AddGroup(title, rows)
    self.groups[#self.groups + 1] = { title = title, rows = rows }
end

function Module:IsEnabled()
    return self.db == nil or self.db.enabled ~= false
end

-- The switch on the module's tab. A module's code only starts or stops at load, so the
-- window asks for a reload when this differs from how the session started.
function Module:SetEnabled(on)
    self.db.enabled = on and true or false
end

function Module:NeedsReload()
    return self.startedEnabled ~= nil and self:IsEnabled() ~= self.startedEnabled
end

-- spec: key, tab, addon, addonTitle, icon, addonIcon, desc, adds, commands, uses,
-- conflicts, defaults (account settings), charDefaults
function AE:RegisterModule(spec)
    local mod = setmetatable(spec, Module)
    mod.parts, mod.groups, mod.ns = {}, {}, {}
    mod.commandIndex = {} -- what its parts add with mod:AddCommand, by name as typed
    mod.state = "idle"
    self.modules[mod.key] = mod
    self.order[#self.order + 1] = mod
    return mod
end

-- One file's share of a module. fn(ns, mod): ns is the module's private table, shared by its
-- files; ns.db are the account-wide settings, ns.cdb the per-character ones.
function AE:ModulePart(key, fn)
    local mod = self.modules[key]
    if not mod then error("AllExtensions: unknown module " .. tostring(key), 2) end
    mod.parts[#mod.parts + 1] = fn
end

local function FillDefaults(target, defaults)
    for k, v in pairs(defaults or {}) do
        if target[k] == nil then
            if type(v) == "table" then
                local copy = {}
                for kk, vv in pairs(v) do copy[kk] = vv end
                target[k] = copy
            else
                target[k] = v
            end
        end
    end
end

-- "active", or why not: "off" (switched off here), "missing" / "inactive" (its addon is not
-- installed / not enabled), "conflict" (the old standalone addon is still loaded), "error"
local function StartModule(mod)
    mod.startedEnabled = mod:IsEnabled()
    mod.addonState = mod.addon and AE.AddOnState(mod.addon) or "loaded"
    mod.conflict = nil
    for _, other in ipairs(mod.conflicts or {}) do
        if AE.IsLoaded(other) then mod.conflict = other end
    end
    if not mod.startedEnabled then
        mod.state = "off"
    elseif mod.conflict then
        mod.state = "conflict"
    elseif mod.addon and mod.addonState ~= "loaded" then
        mod.state = mod.addonState == "missing" and "missing" or "inactive"
    else
        mod.state = "active"
        local ns = mod.ns
        ns.mod, ns.db, ns.cdb = mod, mod.db, mod.cdb
        for i, part in ipairs(mod.parts) do
            local ok, err = pcall(part, ns, mod)
            if not ok then
                mod.state, mod.error = "error", tostring(err)
                Report(mod.key .. " part " .. i, err)
                break
            end
        end
    end
end

---------------------------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------------------------

local function SetupDB()
    if type(_G.AllExtensionsDB) ~= "table" then _G.AllExtensionsDB = {} end
    if type(_G.AllExtensionsCharDB) ~= "table" then _G.AllExtensionsCharDB = {} end
    local db, cdb = _G.AllExtensionsDB, _G.AllExtensionsCharDB
    FillDefaults(db, { modules = {}, window = {}, minimap = {}, ui = {} })
    FillDefaults(cdb, { modules = {} })
    AE.db, AE.cdb = db, cdb
    for _, mod in ipairs(AE.order) do
        if type(db.modules[mod.key]) ~= "table" then db.modules[mod.key] = {} end
        if type(cdb.modules[mod.key]) ~= "table" then cdb.modules[mod.key] = {} end
        mod.db, mod.cdb = db.modules[mod.key], cdb.modules[mod.key]
        FillDefaults(mod.db, mod.defaults)
        FillDefaults(mod.cdb, mod.charDefaults)
    end
end

function AE:NeedsReload()
    for _, mod in ipairs(self.order) do
        if mod:NeedsReload() then return true end
    end
    return false
end

---------------------------------------------------------------------------------------------
-- Login callbacks (for code that may start before or after PLAYER_LOGIN)
---------------------------------------------------------------------------------------------

local atLogin = {}

function AE:OnLogin(fn)
    if self.loggedIn then
        AE.Try("login", fn)
    else
        atLogin[#atLogin + 1] = fn
    end
end

---------------------------------------------------------------------------------------------
-- Window (UI\MainFrame.lua fills these in)
---------------------------------------------------------------------------------------------

AE.UI = AE.UI or {}

function AE:Toggle(tab)
    if AE.UI.Toggle then AE.Try("window", AE.UI.Toggle, tab) end
end

function AE:Open(tab)
    if AE.UI.Open then AE.Try("window", AE.UI.Open, tab) end
end

-- Modules call this after changing a setting themselves (a slash command, a click elsewhere),
-- so an open window shows the new state.
function AE:RefreshUI()
    if AE.UI.Refresh then AE.Try("window", AE.UI.Refresh) end
end

---------------------------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        self:UnregisterEvent("ADDON_LOADED")
        SetupDB()
        for _, mod in ipairs(AE.order) do StartModule(mod) end
    elseif event == "PLAYER_LOGIN" then
        AE.loggedIn = true
        for _, fn in ipairs(atLogin) do AE.Try("login", fn) end
        atLogin = {}
    end
end)

---------------------------------------------------------------------------------------------
-- Commands: everything goes through /ae (also /allext and /allextensions)
--
--   /ae                          opens or closes the window
--   /ae <tab>                    opens a tab, by key or by name: rxp, restedxp, qol, settings
--   /ae <tab> <command> [word]   a command of that tab: /ae rxp focus, /ae rxp focus off
--   /ae <command> [word]         a command of the window itself (minimap, reset), or a tab's
--                                command without its tab while no other running tab has one of
--                                that name: /ae focus
--
-- The format is loose. Case, spacing and punctuation do not matter, and words may be typed
-- apart or run together: "/ae rxp focus", "/ae rxpfocus", "/ae RXP-Focus" and "/ae focus" are
-- the same command, and so are "/ae quality of life" and "/ae qualityoflife".
--
-- What is not understood opens the window, on the tab that was named if one was: a tab lists
-- its main commands. Nothing is printed.
--
-- A command is one of two kinds, like the option rows:
--   { name, alias = { ... }, run = function() }                    does something
--   { name, alias = { ... }, get = function() -> bool,             a switch: alone or with "toggle"
--     set = function(on), on = { ... }, off = { ... } }            it flips; "on" / "off" or one
--                                                                  of its own words sets it
---------------------------------------------------------------------------------------------

-- "Quality of Life" -> "qualityoflife": how names are compared with what was typed
local function Squash(text)
    return (tostring(text or ""):lower():gsub("[^%w]", ""))
end

local function Words(text)
    local words = {}
    for word in tostring(text or ""):lower():gmatch("%w+") do words[#words + 1] = word end
    return words
end

-- Files a command under its name and its other names.
local function Index(index, spec)
    index[Squash(spec.name)] = spec
    for _, alias in ipairs(spec.alias or {}) do index[Squash(alias)] = spec end
end

-- Takes a name off the front of words and returns what it stands for: the longest name in
-- names that the words begin with, whether it was typed as one word, as several ("skip ahead")
-- or stuck to the next one ("rxpfocus"). Nil, and words untouched, when none fits.
local function Take(words, names)
    local text = table.concat(words)
    local found, length = nil, 0
    for name, value in pairs(names) do
        if #name > length and text:sub(1, #name) == name then found, length = value, #name end
    end
    while length > 0 do
        local word = words[1]
        if #word > length then
            words[1] = word:sub(length + 1)
            length = 0
        else
            length = length - #word
            table.remove(words, 1)
        end
    end
    return found
end

local ON = { on = true, enable = true, show = true, yes = true }
local OFF = { off = true, disable = true, hide = true, no = true }

-- What a switch was told: true, false, "flip" (nothing, or "toggle"), nil for anything else.
local function Wanted(spec, word)
    if word == "" or word == "toggle" then return "flip" end
    if ON[word] then return true end
    if OFF[word] then return false end
    for _, own in ipairs(spec.on or {}) do
        if Squash(own) == word then return true end
    end
    for _, own in ipairs(spec.off or {}) do
        if Squash(own) == word then return false end
    end
    return nil
end

-- Runs a command with the words typed after it. False: it has no use for those words.
local function Run(spec, words)
    local word = table.concat(words)
    local on
    if spec.set then
        on = Wanted(spec, word)
        if on == nil then return false end
    elseif word ~= "" then
        return false
    end
    AE.Try("/ae " .. spec.name, function()
        if not spec.set then return spec.run() end
        if on == "flip" then on = not spec.get() end
        spec.set(on)
    end)
    AE:RefreshUI() -- an open window shows the new state
    return true
end

local own = {} -- the window's commands, by squashed name

function AE:AddCommand(spec)
    Index(own, spec)
end

-- Adds a command of the module's tab: /ae <tab> <name>.
function Module:AddCommand(spec)
    Index(self.commandIndex, spec)
end

-- Runs a command of this tab, typed as after "/ae <tab>". False when it is none.
function Module:Command(text)
    local words = Words(text)
    local spec = Take(words, self.commandIndex)
    return spec ~= nil and Run(spec, words)
end

local OPEN = { "settings", "options", "config" }

-- Everything a line may start with. Where names collide the later lines here win: a tab's
-- command typed without its tab (left out when two tabs have one of that name), a tab, the
-- settings tab, a command of the window.
local function FirstWords()
    local names, count = {}, {}
    for _, mod in ipairs(AE.order) do
        for name, spec in pairs(mod.commandIndex) do
            count[name] = (count[name] or 0) + 1
            names[name] = { tab = mod.key, spec = spec }
        end
    end
    for name, times in pairs(count) do
        if times > 1 then names[name] = nil end
    end
    for _, mod in ipairs(AE.order) do
        names[Squash(mod.key)], names[Squash(mod.tab)] = { tab = mod.key }, { tab = mod.key }
    end
    for _, word in ipairs(OPEN) do names[word] = { tab = "settings" } end
    for name, spec in pairs(own) do names[name] = { spec = spec } end
    return names
end

-- What may follow a tab: its commands, and "settings" and the like, which open it.
local function TabWords(tab)
    local names = {}
    local open = { name = tab, run = function() AE:Open(tab) end }
    for _, word in ipairs(OPEN) do names[word] = open end
    local mod = AE.modules[tab]
    for name, spec in pairs(mod and mod.commandIndex or {}) do names[name] = spec end
    return names
end

-- Runs what was typed after /ae. False when it was not understood.
function AE:Command(text)
    if not self.db then return false end -- before the saved settings are in
    local words = Words(text)
    if #words == 0 then
        self:Toggle()
        return true
    end
    local first = Take(words, FirstWords()) or {}
    local tab, spec = first.tab, first.spec
    if tab and not spec then
        if #words == 0 then
            self:Open(tab)
            return true
        end
        spec = Take(words, TabWords(tab))
    end
    if spec and Run(spec, words) then return true end
    self:Open(tab)
    return false
end

AE:AddCommand({
    name = "minimap", alias = { "minimap button", "button" },
    get = function() return not AE.db.minimap.hide end,
    set = function(on)
        if AE.Minimap then AE.Minimap.SetShown(on) end
    end,
})

AE:AddCommand({
    name = "reset", alias = { "reset window" },
    run = function()
        if AE.UI.ResetWindow then AE.UI.ResetWindow() end
    end,
})

SLASH_ALLEXTENSIONS1 = "/allextensions"
SLASH_ALLEXTENSIONS2 = "/allext"
SLASH_ALLEXTENSIONS3 = "/ae"
SlashCmdList.ALLEXTENSIONS = function(msg) AE:Command(msg) end

-- Addon list button of the minimap (TOC: AddonCompartmentFunc) and the key binding.
function _G.AllExtensions_OnCompartmentClick() AE:Toggle() end
function _G.AllExtensions_Toggle() AE:Toggle() end
_G.BINDING_HEADER_ALLEXTENSIONS = "AllExtensions"
_G.BINDING_NAME_ALLEXTENSIONS_TOGGLE = "Open or close the window"
