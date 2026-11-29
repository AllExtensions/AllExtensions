-- The public side: the global AllExtensions table. It is all a module or an integration can
-- reach; the rest of the core is private. docs\MODULES.md is the contract, with examples.
--
--   local ADDON = ...
--   local M = AllExtensions:Module(ADDON)        in a module's files
--   local I = AllExtensions:Integration(ADDON)   in an integration's files
--
-- Both answer only while the core loads that folder, and both give the same object to every
-- file of the folder:
--
--   M.id, M.addon         the module's id, and the folder name of the addon it is for
--   M.settings            its own settings (M:Setting), strict
--   M.data, M.chardata    tables of its own, saved for the account and for the character
--   M.shared              (module) what it offers its integrations: a plain table
--   I.module              (integration) that same table
--
--   M:Feature(spec)  M:Setting(spec)  M:Action(spec)  M:Note(text)      what the window shows
--   M:Break()             starts a new block of rows in the window
--   M:Command(spec)  M:Quick(spec)                                      (module only)
--   M:Job(name)           the functions of a shared job named in X-AllExtensions-Uses
--   M:Fire(signal, ...)   tells the features that listen (f:Listen)
--   M:LogError(where, err)   keeps an error quietly in AllExtensions.errors
--   M:RunCommand(text)    runs a command of the module, typed as after "/ae <id>"
--   M:Open()              opens the module in the window
--   M:RefreshWindow()     redraws the window after the module changed a value itself
--   M:Path(file)          a file in the folder that runs: "Interface\AddOns\<folder>\<file>"

local _, AE = ...
local F, Units, Jobs = AE.Features, AE.Units, AE.Jobs

local API = {
    api = AE.API_VERSION,
    version = AE.version,
    errors = AE.errors, -- /dump AllExtensions.errors
}

local unitOf = setmetatable({}, { __mode = "k" }) -- the object a folder gets -> its unit
local Decl = {}

-- Features, settings and commands are declared while the folder loads, never later: the
-- window and the saved state rely on the full list.
local function Declaring(decl, what)
    local unit = unitOf[decl]
    if not unit.loading then
        error("AllExtensions: " .. what .. " only works while the addon's files load", 3)
    end
    return unit
end

local function ModuleOnly(decl, what)
    local unit = Declaring(decl, what)
    if unit.module then error("AllExtensions: " .. what .. " belongs to a module, not to an integration", 3) end
    return unit
end

function Decl:Feature(spec) F.Declare(Declaring(self, "Feature"), spec) end
function Decl:Setting(spec) F.DeclareSetting(Declaring(self, "Setting"), nil, spec) end
function Decl:Action(spec) F.DeclareAction(Declaring(self, "Action"), nil, spec) end
function Decl:Note(text) F.DeclareNote(Declaring(self, "Note"), text) end

-- The rows declared after it stand in a block of their own. A block has no title.
function Decl:Break(...)
    local unit = Declaring(self, "Break")
    if select("#", ...) > 0 then error("AllExtensions: Break() takes no arguments", 2) end
    F.DeclareBreak(unit)
end

function Decl:Command(spec) AE.Commands.Declare(ModuleOnly(self, "Command"), spec) end

-- What a right-click on the minimap button does while the module runs:
-- { hint = "skip ahead", run = function() end }
function Decl:Quick(spec)
    local unit = ModuleOnly(self, "Quick")
    if type(spec) ~= "table" or type(spec.hint) ~= "string" or type(spec.run) ~= "function" then
        error("AllExtensions: Quick({ hint = text, run = function })", 2)
    end
    unit.quick = { hint = spec.hint, run = spec.run }
end

function Decl:Job(name)
    local unit = unitOf[self]
    local job = Jobs.Get(name)
    if not job then error(("AllExtensions: there is no job '%s'"):format(tostring(name)), 2) end
    local source = unit.loading or unit.loadedSource or unit.source
    for _, used in ipairs(source.uses) do
        if used == name then return job.facade end
    end
    -- the window tells the player which jobs a module uses from its TOC, before any code runs
    error(("AllExtensions: add '%s' to X-AllExtensions-Uses in the TOC of %s"):format(name, source.addon), 2)
end

function Decl:Fire(signal, ...)
    local unit = unitOf[self]
    F.Fire(unit.module or unit, signal, ...)
end

-- Keeps an error quietly, as the core does for a feature's callbacks (/dump AllExtensions.errors).
-- For a module that guards parts of its own code with pcall.
function Decl:LogError(where, err)
    AE.Note(unitOf[self].path .. " " .. tostring(where), err)
end

function Decl:RunCommand(text)
    local unit = unitOf[self]
    return AE.Commands.RunFor(unit.module or unit, text)
end

function Decl:Open()
    local unit = unitOf[self]
    AE:Open((unit.module or unit).id)
end

function Decl:RefreshWindow()
    AE:RefreshUI()
end

function Decl:Path(file)
    local unit = unitOf[self]
    local source = unit.loading or unit.loadedSource or unit.source
    return F.Path(source.addon, file)
end

local DeclMeta = {
    __index = function(_, key)
        local method = Decl[key]
        if method then return method end
        error("AllExtensions: there is no '" .. tostring(key) .. "' in API " .. AE.API_VERSION, 2)
    end,
    __newindex = function(_, key)
        error("AllExtensions: '" .. tostring(key) .. "' cannot be set; keep your state in your own variables", 2)
    end,
    __metatable = false,
}

local function Object(unit)
    if not unit.decl then
        local decl = {
            id = unit.id, addon = unit.addon or false, settings = unit.settings,
            data = unit.db.data, chardata = unit.cdb.data,
        }
        if unit.module then decl.module = unit.module.shared else decl.shared = unit.shared end
        unitOf[decl] = unit
        unit.decl = setmetatable(decl, DeclMeta)
    end
    return unit.decl
end

function API:Module(addon)
    return Object(Units.Loading(addon, "module"))
end

function API:Integration(addon)
    return Object(Units.Loading(addon, "integration"))
end

-- For other addons and macros: the window.
function API:Open(page) AE:Open(page) end
function API:Toggle(page) AE:Toggle(page) end

_G.AllExtensions = API
