-- Commands: everything goes through /ae (also /allext and /allextensions)
--
--   /ae                             opens or closes the window
--   /ae <page>                      opens a module's page or Settings, by id or by name: rxp,
--                                   restedxp, qol, settings
--   /ae <module> <command> [word]   a command of that module: /ae rxp focus, /ae rxp focus off
--   /ae <command> [word]            a command of the window itself (minimap, reset), or a
--                                   module's command without its module while no other running
--                                   module has one of that name: /ae focus
--
-- The format is loose. Case, spacing and punctuation do not matter, and words may be typed
-- apart or run together: "/ae rxp focus", "/ae rxpfocus", "/ae RXP-Focus" and "/ae focus" are
-- the same command, and so are "/ae quality of life" and "/ae qualityoflife".
--
-- What is not understood opens the window, on the page that was named if one was, with the
-- useful commands on that module's card shown. Nothing is printed.
--
-- A module declares its commands (M:Command). A command is one of three kinds:
--   { name, alias = { ... }, run = function() }                    does something
--   { name, alias = { ... }, feature = "<feature id>",             the switch of a feature: alone
--     on = { ... }, off = { ... } }                                or with "toggle" it flips; "on" /
--                                                                  "off" or one of its own words sets it
--   { name, alias = { ... }, get = function() -> bool,             a switch of the module's own that
--     set = function(on), on = { ... }, off = { ... } }            is not saved (a demo, a test mode)
-- With summary = "..." the command is listed on the module's card under USEFUL COMMANDS: for
-- the few commands a player types or puts into a macro. With needs = "<feature id>" it only
-- exists while that feature runs. The tooltip of a feature's row shows the first command
-- declared for its switch. An action row shows the command its `command` names.
--
-- A module's commands work while the module runs.

local _, AE = ...
local F, Units = AE.Features, AE.Units

local Commands = {}
AE.Commands = Commands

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

-- Runs a command with the words typed after it. False: it has no use for those words, or
-- the feature it needs does not run.
local function Run(spec, words)
    if spec.needs and not spec.needs.running then return false end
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

---------------------------------------------------------------------------------------------
-- A module's commands
---------------------------------------------------------------------------------------------

local FIELDS = { name = 1, alias = 1, summary = 1, run = 1, get = 1, set = 1, feature = 1, on = 1, off = 1, needs = 1 }

function Commands.Declare(module, given)
    local function fail(text)
        error(module.loading.addon .. ": command '" .. tostring(type(given) == "table" and given.name) .. "': " .. text, 0)
    end
    if type(given) ~= "table" then fail("is declared with a table") end
    for key in pairs(given) do
        if not FIELDS[key] then fail("unknown field '" .. tostring(key) .. "'") end
    end
    if type(given.name) ~= "string" or Squash(given.name) == "" then fail("needs a name") end
    local spec = { name = given.name, alias = given.alias, on = given.on, off = given.off }
    spec.text = "/ae " .. module.id .. " " .. spec.name
    local feat
    local kinds = (given.run and 1 or 0) + (given.feature and 1 or 0) + ((given.get or given.set) and 1 or 0)
    if kinds ~= 1 then fail("is one of: run, feature, or get and set") end
    if given.feature then
        feat = module.featureById[given.feature]
        if not feat or feat.base then fail("'" .. tostring(given.feature) .. "' is no feature with a switch, declared before it") end
        spec.get = function() return F.Wanted(feat) end
        spec.set = function(on) Units.SetFeature(feat, on) end
    elseif given.run then
        if type(given.run) ~= "function" then fail("'run' must be a function") end
        spec.run = given.run
    else
        if type(given.get) ~= "function" or type(given.set) ~= "function" then fail("'get' and 'set' must be functions") end
        spec.get, spec.set = given.get, given.set
    end
    if given.needs ~= nil then
        spec.needs = module.featureById[given.needs]
        if not spec.needs then fail("needs '" .. tostring(given.needs) .. "', which is not declared before it") end
    end
    for _, name in ipairs({ spec.name, unpack(spec.alias or {}) }) do
        if module.commandIndex[Squash(name)] then fail("'" .. name .. "' is taken by another command") end
    end
    Index(module.commandIndex, spec)
    if given.summary ~= nil then
        if type(given.summary) ~= "string" then fail("'summary' must be text") end
        module.commandList[#module.commandList + 1] = { spec.text, given.summary }
    end
    if feat then feat.command = feat.command or spec end
end

-- An action may name a command declared after it, so the names are looked up once the folder
-- has loaded.
function Commands.Link(unit)
    local module = unit.module or unit
    local function link(action)
        if not action.commandName then return end
        action.command = module.commandIndex[Squash(action.commandName)]
        if not action.command then
            AE.Report(unit.path, ("action '%s' names the command '%s', which %s does not declare"):format(
                action.label, action.commandName, module.id))
        end
    end
    for _, row in ipairs(unit.rows) do
        if row.kind == "action" then link(row.action) end
    end
    for _, feat in ipairs(unit.features) do
        for _, action in ipairs(feat.actions) do link(action) end
    end
end

-- Runs a command of this module, typed as after "/ae <module>". False when it is none.
function Commands.RunFor(module, text)
    if module.state ~= "active" then return false end
    local words = Words(text)
    local spec = Take(words, module.commandIndex)
    return spec ~= nil and Run(spec, words)
end

---------------------------------------------------------------------------------------------
-- /ae
---------------------------------------------------------------------------------------------

local OPEN = { "settings", "options", "config" }

-- Everything a line may start with. Where names collide the later lines here win: a module's
-- command typed without its module (left out when two modules have one of that name), a
-- module, Settings, a command of the window.
local function FirstWords()
    local names, count = {}, {}
    for _, module in ipairs(AE.order) do
        for name, spec in pairs(module.state == "active" and module.commandIndex or {}) do
            count[name] = (count[name] or 0) + 1
            names[name] = { page = module.id, spec = spec }
        end
    end
    for name, times in pairs(count) do
        if times > 1 then names[name] = nil end
    end
    for _, module in ipairs(AE.order) do
        names[Squash(module.id)], names[Squash(module.label)] = { page = module.id }, { page = module.id }
    end
    for _, word in ipairs(OPEN) do names[word] = { page = "settings" } end
    for name, spec in pairs(own) do names[name] = { spec = spec } end
    return names
end

-- What may follow a page's name: the module's commands, and "settings" and the like, which
-- open the page.
local function PageWords(page)
    local names = {}
    local open = { name = page, run = function() AE:Open(page) end }
    for _, word in ipairs(OPEN) do names[word] = open end
    local module = AE.modules[page]
    for name, spec in pairs(module and module.state == "active" and module.commandIndex or {}) do names[name] = spec end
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
    local page, spec = first.page, first.spec
    if page and not spec then
        if #words == 0 then
            self:Open(page)
            return true
        end
        spec = Take(words, PageWords(page))
    end
    if spec and Run(spec, words) then return true end
    self:Open(page, true)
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
