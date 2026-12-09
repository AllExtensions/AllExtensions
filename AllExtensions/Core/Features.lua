-- Features and settings: what a module or an integration declares, and what the core does
-- with it.
--
--   Feature   Something that runs. It is on or off and nothing else. The core keeps that
--             state, shows it as a switch and decides whether the feature's code is called:
--             hooks, events and timers made through the handle "f" reach a feature only while
--             it is on. So a feature never asks "am I enabled?".
--   Setting   A value a running feature reads: a choice or a number. Never on/off. It is
--             declared with its kind and its default; reading or writing one that was not
--             declared is an error. The core stores it and draws its control.
--   Action    A button.
--   Note      A paragraph in the window.
--
-- A feature's life: start(f) the first time it goes on in a session, then on(f) every time it
-- goes on and off(f) every time it goes off. All three are optional. A timer that comes due
-- while its feature is off does nothing, so a feature that waits for one resets that in on(f).
--
-- "unit" in this file is a module or an integration (Core\Units.lua).

local _, AE = ...

local F = {}
AE.Features = F

local unpack = unpack or table.unpack
local ID = "^[a-z][a-z0-9%-]*$"

local function Pack(...)
    return { n = select("#", ...), ... }
end

local function Where(feat, what)
    return feat.unit.path .. "/" .. feat.id .. (what and (" " .. what) or "")
end

-- Runs a feature's callback. An error is kept quietly (/dump AllExtensions.errors): these run
-- often, and one broken tooltip must not open an error window on every mouse move.
local function Call(feat, what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then AE.Note(Where(feat, what), err) end
    return ok
end

---------------------------------------------------------------------------------------------
-- Saved state
---------------------------------------------------------------------------------------------

local function StoreOf(unit, perCharacter)
    return perCharacter and unit.cdb or unit.db
end

-- What the player chose: on or off. A base feature has no switch.
function F.Wanted(feat)
    if feat.base then return true end
    local value = StoreOf(feat.unit, feat.perCharacter).features[feat.id]
    if value == nil then return feat.default end
    return value and true or false
end

function F.SetWanted(feat, on)
    StoreOf(feat.unit, feat.perCharacter).features[feat.id] = on and true or false
end

local function Valid(setting, value)
    if setting.kind == "choice" then return value ~= nil and setting.optionByKey[value] ~= nil end
    return type(value) == "number" and value >= setting.min and value <= setting.max
end

function F.Get(setting)
    local value = StoreOf(setting.unit, setting.perCharacter).settings[setting.key]
    if not Valid(setting, value) then return setting.default end
    return value
end

function F.Set(setting, value)
    if not Valid(setting, value) then
        error(("AllExtensions: %s is no value for the setting '%s'"):format(tostring(value), setting.id), 3)
    end
    StoreOf(setting.unit, setting.perCharacter).settings[setting.key] = value
end

-- From the window: stores the value and tells the setting's owner, if that is running.
function F.Change(setting, value)
    F.Set(setting, value)
    local feat = setting.feature
    local running = (feat and feat.running) or (not feat and setting.unit.state == "active")
    if setting.changed and running then
        local ok, err = pcall(setting.changed, value)
        if not ok then AE.Note(setting.unit.path .. " setting " .. setting.key, err) end
    end
end

-- The table a feature, a module or an integration reads its settings from. Strict: a name
-- that was not declared is an error, and so is a value the setting does not allow.
function F.Proxy(owner, byId)
    local function find(id)
        local setting = byId[id]
        if not setting then
            error(("AllExtensions: %s has no setting '%s'"):format(owner, tostring(id)), 3)
        end
        return setting
    end
    return setmetatable({}, {
        __index = function(_, id) return F.Get(find(id)) end,
        __newindex = function(_, id, value) F.Set(find(id), value) end,
        __metatable = false,
    })
end

---------------------------------------------------------------------------------------------
-- The handle a feature's functions get
---------------------------------------------------------------------------------------------

local featOf = setmetatable({}, { __mode = "k" }) -- handle -> feature: nothing private hangs on the handle

local function Arg(ok, text)
    if not ok then error("AllExtensions: " .. text, 3) end
end

-- The feature's own frame: its events and its OnUpdate. Hidden while the feature is off.
local function Frame(feat)
    if not feat.frame then
        local frame = CreateFrame("Frame")
        frame:SetScript("OnEvent", function(_, event, ...)
            local list = feat.events[event]
            for i = 1, list and #list or 0 do Call(feat, event, list[i], event, ...) end
        end)
        frame:SetShown(feat.running)
        feat.frame = frame
    end
    return feat.frame
end

local function Register(feat, event)
    if not pcall(feat.frame.RegisterEvent, feat.frame, event) then
        AE.Note(Where(feat), "the game has no event " .. event)
    end
end

local function Connect(feat)
    if not feat.frame then return end
    for event in pairs(feat.events) do Register(feat, event) end
    feat.frame:Show()
end

local function Disconnect(feat)
    if not feat.frame then return end
    feat.frame:UnregisterAllEvents()
    feat.frame:Hide()
end

local Handle = {}

-- f:Event("PLAYER_LEVEL_UP", function(event, ...) end)
function Handle:Event(event, fn)
    local feat = featOf[self]
    Arg(type(event) == "string" and type(fn) == "function", "f:Event(event, function)")
    local list = feat.events[event]
    if not list then
        list = {}
        feat.events[event] = list
        Frame(feat)
        if feat.running then Register(feat, event) end
    end
    list[#list + 1] = fn
end

function Handle:Events(events, fn)
    Arg(type(events) == "table", "f:Events({ event, ... }, function)")
    for _, event in ipairs(events) do self:Event(event, fn) end
end

-- Every frame while the feature is on: fn(elapsed).
function Handle:OnUpdate(fn)
    local feat = featOf[self]
    Arg(type(fn) == "function", "f:OnUpdate(function)")
    if #feat.updates == 0 then
        Frame(feat):SetScript("OnUpdate", function(_, elapsed)
            for i = 1, #feat.updates do Call(feat, "update", feat.updates[i], elapsed) end
        end)
    end
    feat.updates[#feat.updates + 1] = fn
end

-- A timer that does nothing if the feature is off when it comes due.
function Handle:After(seconds, fn)
    local feat = featOf[self]
    Arg(type(seconds) == "number" and type(fn) == "function", "f:After(seconds, function)")
    C_Timer.After(seconds, function()
        if feat.running then Call(feat, "timer", fn) end
    end)
end

-- A repeating timer; it skips its turns while the feature is off. fn(ticker); ticker:Cancel() ends it.
function Handle:Ticker(seconds, fn)
    local feat = featOf[self]
    Arg(type(seconds) == "number" and type(fn) == "function", "f:Ticker(seconds, function)")
    return C_Timer.NewTicker(seconds, function(ticker)
        if feat.running then Call(feat, "ticker", fn, ticker) end
    end)
end

-- Runs at login, or now if that is over. Waits for the feature to be on.
function Handle:OnLogin(fn)
    local feat = featOf[self]
    Arg(type(fn) == "function", "f:OnLogin(function)")
    if AE.loggedIn and feat.running then
        Call(feat, "login", fn)
    else
        feat.atLogin[#feat.atLogin + 1] = fn
    end
end

-- f:Hook(table, "name", fn) or f:Hook("GlobalName", fn): fn runs after the function, with its
-- arguments (the game's hooksecurefunc).
function Handle:Hook(a, b, c)
    local feat = featOf[self]
    local tbl, name, fn = a, b, c
    if type(a) == "string" then tbl, name, fn = _G, a, b end
    Arg(type(tbl) == "table" and type(name) == "string" and type(fn) == "function", "f:Hook(table, name, function)")
    Arg(type(tbl[name]) == "function", "f:Hook: " .. name .. " is not a function")
    local function hook(...)
        if feat.running then Call(feat, "hook " .. name, fn, ...) end
    end
    if tbl == _G then hooksecurefunc(name, hook) else hooksecurefunc(tbl, name, hook) end
end

-- fn runs after the frame's own script.
function Handle:HookScript(frame, script, fn)
    local feat = featOf[self]
    Arg(type(frame) == "table" and type(script) == "string" and type(fn) == "function", "f:HookScript(frame, script, function)")
    frame:HookScript(script, function(...)
        if feat.running then Call(feat, "script " .. script, fn, ...) end
    end)
end

-- A function that calls fn while the feature is on and does nothing otherwise. For handing a
-- callback to code the core does not know.
function Handle:Guard(fn)
    local feat = featOf[self]
    Arg(type(fn) == "function", "f:Guard(function)")
    return function(...)
        if feat.running then Call(feat, "callback", fn, ...) end
    end
end

-- What stands in for `original`: fn(original, ...) while the feature is on, the original
-- itself while it is off. If fn fails, the original still gets its call.
local function Wrapper(feat, what, original, fn)
    return function(...)
        if not feat.running then return original(...) end
        local called, results = false, nil
        local function through(...)
            called = true
            results = Pack(original(...))
            return unpack(results, 1, results.n)
        end
        local out = Pack(pcall(fn, through, ...))
        if out[1] then return unpack(out, 2, out.n) end
        AE.Note(Where(feat, what), out[2])
        if called then return unpack(results, 1, results.n) end
        return original(...)
    end
end

-- Replaces table[name] with fn(original, ...). For when the answer has to change, not only be
-- seen. Returns false when it is already wrapped by this feature.
function Handle:Wrap(tbl, name, fn)
    local feat = featOf[self]
    Arg(type(tbl) == "table" and type(name) == "string" and type(fn) == "function", "f:Wrap(table, name, function)")
    local original = tbl[name]
    Arg(type(original) == "function", "f:Wrap: " .. name .. " is not a function")
    local mine = feat.wraps[tbl]
    if mine and mine[name] == original then return false end
    if not mine then
        mine = {}
        feat.wraps[tbl] = mine
    end
    mine[name] = Wrapper(feat, "wrap " .. name, original, fn)
    tbl[name] = mine[name]
    return true
end

-- The same for a frame's script: fn(original, frame, ...).
function Handle:WrapScript(frame, script, fn)
    local feat = featOf[self]
    Arg(type(frame) == "table" and type(script) == "string" and type(fn) == "function", "f:WrapScript(frame, script, function)")
    local original = frame:GetScript(script)
    local mine = feat.wraps[frame]
    if mine and original ~= nil and mine[script] == original then return false end
    if not mine then
        mine = {}
        feat.wraps[frame] = mine
    end
    mine[script] = Wrapper(feat, "script " .. script, original or function() end, fn)
    frame:SetScript(script, mine[script])
    return true
end

-- fn(...) runs when the module, or one of its integrations, fires the signal (M:Fire).
function Handle:Listen(signal, fn)
    local feat = featOf[self]
    Arg(type(signal) == "string" and type(fn) == "function", "f:Listen(signal, function)")
    local module = feat.unit.module or feat.unit
    local list = module.listeners[signal]
    if not list then
        list = {}
        module.listeners[signal] = list
    end
    list[#list + 1] = { feat = feat, fn = fn }
end

local HandleMeta = {
    __index = function(_, key)
        local method = Handle[key]
        if method then return method end
        error("AllExtensions: a feature handle has no '" .. tostring(key) .. "'", 2)
    end,
    __newindex = function(_, key)
        error("AllExtensions: a feature handle is read-only ('" .. tostring(key) .. "'); keep your state in your own variables", 2)
    end,
    __metatable = false,
}

function F.Fire(module, signal, ...)
    local list = module.listeners[signal]
    for i = 1, list and #list or 0 do
        local listener = list[i]
        if listener.feat.running then Call(listener.feat, "signal " .. signal, listener.fn, ...) end
    end
end

---------------------------------------------------------------------------------------------
-- Declaring
---------------------------------------------------------------------------------------------

local function Fail(unit, text)
    error((unit.loading and unit.loading.addon or unit.path) .. ": " .. text, 0)
end

-- The path of a file inside an addon folder.
function F.Path(addon, file)
    return "Interface\\AddOns\\" .. addon .. "\\" .. tostring(file or "")
end

-- The API version the folder that declares now was written for.
local function Api(unit)
    return unit.loading and unit.loading.api or AE.API_VERSION
end

-- allowed: field name -> the API version that brought it.
local function Fields(unit, what, spec, allowed)
    if type(spec) ~= "table" then Fail(unit, what .. " is declared with a table") end
    local api = Api(unit)
    for key in pairs(spec) do
        if not allowed[key] then Fail(unit, what .. ": unknown field '" .. tostring(key) .. "'") end
        if allowed[key] > api then
            Fail(unit, what .. ": '" .. tostring(key) .. "' needs X-AllExtensions-API: " .. allowed[key])
        end
    end
end

local function Text(unit, what, spec, key, required)
    local value = spec[key]
    if value == nil and not required then return nil end
    if type(value) ~= "string" or value == "" then Fail(unit, what .. ": '" .. key .. "' must be text") end
    return value
end

local function Fn(unit, what, spec, key, required)
    local value = spec[key]
    if value == nil and not required then return nil end
    if type(value) ~= "function" then Fail(unit, what .. ": '" .. key .. "' must be a function") end
    return value
end

local IMAGE = { file = 1, on = 1, off = 1, width = 1, height = 1 }

-- image = { file = "Art\\note.tga", width = 256, height = 128 }, stored as { path =, width =,
-- height = } with the full path. switch: the row has a switch, so the image may be a pair,
-- { on = "Art\\on.tga", off = "Art\\off.tga", width =, height = } (API 3), stored as { on =
-- path, off = path, width =, height = }.
local function Image(unit, what, spec, switch)
    local value = spec.image
    if value == nil then return nil end
    if type(value) ~= "table" then Fail(unit, what .. ": 'image' must be a table") end
    for key in pairs(value) do
        if not IMAGE[key] then Fail(unit, what .. ": image has no field '" .. tostring(key) .. "'") end
    end
    local function path(key)
        local file = value[key]
        if type(file) ~= "string" or file == "" or file:find("[|:]") then
            Fail(unit, what .. ": the image's '" .. key .. "' must be text without | and :")
        end
        if file:lower():find("^interface[\\/]") then return file end
        return F.Path(unit.loading and unit.loading.addon or unit.path, file)
    end
    local image = { width = value.width, height = value.height }
    if value.on ~= nil or value.off ~= nil then
        if Api(unit) < 3 then Fail(unit, what .. ": an image's 'on' and 'off' need X-AllExtensions-API: 3") end
        if not switch then Fail(unit, what .. ": an image's 'on' and 'off' are for a feature with a switch") end
        if value.file ~= nil then Fail(unit, what .. ": use either 'file' or both 'on' and 'off' in the image") end
        if value.on == nil then Fail(unit, what .. ": the image needs 'on' when 'off' is set") end
        if value.off == nil then Fail(unit, what .. ": the image needs 'off' when 'on' is set") end
        image.on, image.off = path("on"), path("off")
    else
        image.path = path("file")
    end
    for _, key in ipairs({ "width", "height" }) do
        local size = value[key]
        if type(size) ~= "number" or size ~= math.floor(size) or size < 16 or size > 512 then
            Fail(unit, what .. ": the image's '" .. key .. "' must be a whole number from 16 to 512")
        end
    end
    return image
end

local function List(unit, what, spec, key)
    local value = spec[key]
    if value == nil then return {} end
    if type(value) ~= "table" then Fail(unit, what .. ": '" .. key .. "' must be a list") end
    return value
end

local SETTING = {
    id = 1, kind = 1, label = 1, desc = 1, tip = 1, options = 1, default = 1, min = 1, max = 1, step = 1,
    perCharacter = 1, width = 1, changed = 1, image = 2,
}
-- What people reach for when they want a switch. A switch is a feature.
local SWITCH_KINDS = { toggle = 1, switch = 1, boolean = 1, bool = 1, check = 1, checkbox = 1, onoff = 1 }
local SWITCH_WORDS = {
    on = "off", yes = "no", enabled = "disabled", enable = "disable", show = "hide", shown = "hidden",
    ["true"] = "false", active = "inactive",
}
local NO_SWITCH = "a setting is never on or off: declare a feature for that"

local function IsSwitch(a, b)
    a, b = tostring(a):lower(), tostring(b):lower()
    return SWITCH_WORDS[a] == b or SWITCH_WORDS[b] == a
end

-- feat: the feature the setting belongs to, or nil for one of the module or integration itself.
function F.DeclareSetting(unit, feat, spec)
    Fields(unit, "a setting", spec, SETTING)
    local id = spec.id
    if type(id) ~= "string" or not id:match(ID) then
        Fail(unit, "a setting's id is lowercase letters, digits and hyphens, starting with a letter")
    end
    local what = "setting '" .. id .. "'"
    local byId = feat and feat.settingById or unit.settingById
    if byId[id] then Fail(unit, what .. " is declared twice") end
    local setting = {
        unit = unit, feature = feat, id = id, key = feat and (feat.id .. "." .. id) or id, kind = spec.kind,
        label = Text(unit, what, spec, "label", true), desc = Text(unit, what, spec, "desc"),
        tip = Text(unit, what, spec, "tip"), changed = Fn(unit, what, spec, "changed"),
        image = Image(unit, what, spec),
        perCharacter = spec.perCharacter and true or false, width = spec.width,
    }
    if type(spec.default) == "boolean" or SWITCH_KINDS[tostring(spec.kind):lower()] then
        Fail(unit, what .. ": " .. NO_SWITCH)
    elseif spec.kind == "choice" then
        setting.options, setting.optionByKey = {}, {}
        for _, option in ipairs(List(unit, what, spec, "options")) do
            if type(option) ~= "table" then option = { key = option, label = tostring(option) } end
            if (type(option.key) ~= "string" and type(option.key) ~= "number") or type(option.label) ~= "string" then
                Fail(unit, what .. ": an option is a text, or { key = text or number, label = text }")
            end
            if setting.optionByKey[option.key] then Fail(unit, what .. ": option '" .. tostring(option.key) .. "' is listed twice") end
            setting.options[#setting.options + 1] = { key = option.key, label = option.label }
            setting.optionByKey[option.key] = option.label
        end
        if #setting.options < 2 then Fail(unit, what .. ": a choice needs at least two options") end
        if #setting.options == 2 and (IsSwitch(setting.options[1].label, setting.options[2].label)
            or IsSwitch(setting.options[1].key, setting.options[2].key)) then
            Fail(unit, what .. ": " .. NO_SWITCH)
        end
    elseif spec.kind == "number" then
        setting.min, setting.max, setting.step = spec.min, spec.max, spec.step or 1
        if type(setting.min) ~= "number" or type(setting.max) ~= "number" or setting.min >= setting.max then
            Fail(unit, what .. ": a number needs 'min' and 'max', min below max")
        end
        if type(setting.step) ~= "number" or setting.step <= 0 then Fail(unit, what .. ": 'step' must be above 0") end
    else
        Fail(unit, what .. ": 'kind' must be \"choice\" or \"number\"")
    end
    setting.default = spec.default
    if not Valid(setting, setting.default) then Fail(unit, what .. ": 'default' must be a value the setting allows") end
    byId[id] = setting
    if feat then
        feat.settings[#feat.settings + 1] = setting
    else
        unit.rows[#unit.rows + 1] = { kind = "setting", setting = setting }
    end
    -- the first time: the default becomes the saved value
    local store = StoreOf(unit, setting.perCharacter).settings
    if store[setting.key] == nil then store[setting.key] = setting.default end
    return setting
end

local ACTION = { label = 1, desc = 1, tip = 1, button = 1, run = 1, command = 2, image = 2 }

function F.DeclareAction(unit, feat, spec)
    Fields(unit, "an action", spec, ACTION)
    local what = "action '" .. tostring(spec.label) .. "'"
    local action = {
        unit = unit, feature = feat,
        label = Text(unit, what, spec, "label", true), desc = Text(unit, what, spec, "desc"),
        tip = Text(unit, what, spec, "tip"), button = Text(unit, what, spec, "button"),
        run = Fn(unit, what, spec, "run", true), commandName = Text(unit, what, spec, "command"),
        image = Image(unit, what, spec),
    }
    if feat then
        feat.actions[#feat.actions + 1] = action
    else
        unit.rows[#unit.rows + 1] = { kind = "action", action = action }
    end
    return action
end

function F.DeclareNote(unit, text)
    if type(text) ~= "string" or text == "" then Fail(unit, "a note is a text") end
    unit.rows[#unit.rows + 1] = { kind = "note", text = text }
end

-- A break between two rows of the module or integration itself: the window draws the rows
-- after it in a box of their own.
function F.DeclareBreak(unit)
    if Api(unit) < 3 then Fail(unit, "a break needs X-AllExtensions-API: 3") end
    unit.rows[#unit.rows + 1] = { kind = "break" }
end

local FEATURE = {
    id = 1, label = 1, desc = 1, tip = 1, default = 1, perCharacter = 1, base = 1, needs = 1, conflicts = 1,
    settings = 1, actions = 1, notes = 1, start = 1, on = 1, off = 1, image = 2,
}

function F.Declare(unit, spec)
    Fields(unit, "a feature", spec, FEATURE)
    local id = spec.id
    if type(id) ~= "string" or not id:match(ID) then
        Fail(unit, "a feature's id is lowercase letters, digits and hyphens, starting with a letter")
    end
    local what = "feature '" .. id .. "'"
    if unit.featureById[id] then Fail(unit, what .. " is declared twice") end
    local base = spec.base and true or false
    if spec.default ~= nil and type(spec.default) ~= "boolean" then Fail(unit, what .. ": 'default' must be true or false") end
    if base and spec.default == false then Fail(unit, what .. ": a base feature has no switch, so it cannot start off") end

    local feat = {
        unit = unit, id = id, base = base, default = spec.default ~= false,
        label = Text(unit, what, spec, "label", not base), desc = Text(unit, what, spec, "desc"),
        tip = Text(unit, what, spec, "tip"), perCharacter = spec.perCharacter and true or false,
        image = Image(unit, what, spec, not base),
        start = Fn(unit, what, spec, "start"), on = Fn(unit, what, spec, "on"), off = Fn(unit, what, spec, "off"),
        needs = {}, needsLater = {}, conflicts = {}, settings = {}, settingById = {}, actions = {}, notes = {},
        events = {}, updates = {}, atLogin = {}, wraps = setmetatable({}, { __mode = "k" }),
        started = false, running = false,
    }

    -- What it needs must be there already: its own module's or integration's features, and
    -- for an integration also its module's. So nothing can need itself in a circle.
    local needs = spec.needs
    if type(needs) == "string" then needs = { needs } end
    if needs ~= nil and type(needs) ~= "table" then Fail(unit, what .. ": 'needs' is a feature id or a list of them") end
    -- "<integration id>/<feature id>" names a feature of an integration of the same module. That
    -- integration may load later or never, so the need is kept apart and looked up on every apply.
    for _, other in ipairs(needs or {}) do
        if type(other) == "string" and other:find("/", 1, true) then
            local integrationId, featureId = other:match("^([^/]*)/([^/]*)$")
            if not (integrationId and integrationId:match(ID) and featureId:match(ID)) then
                Fail(unit, what .. " needs '" .. other .. "', which is no feature id and no '<integration id>/<feature id>'")
            end
            if unit.kind == "integration" and integrationId == unit.id then
                Fail(unit, what .. " needs '" .. other .. "': an integration names its own features by the plain feature id")
            end
            if Api(unit) < 2 then
                Fail(unit, what .. ": a need in another integration needs X-AllExtensions-API: 2")
            end
            feat.needsLater[#feat.needsLater + 1] = { integration = integrationId, feature = featureId }
        else
            local need = unit.featureById[other] or (unit.module and unit.module.featureById[other])
            if not need then Fail(unit, what .. " needs '" .. tostring(other) .. "', which is not declared before it") end
            feat.needs[#feat.needs + 1] = need
        end
    end
    for _, addon in ipairs(List(unit, what, spec, "conflicts")) do
        if type(addon) ~= "string" then Fail(unit, what .. ": 'conflicts' lists addon folder names") end
        feat.conflicts[#feat.conflicts + 1] = addon
    end

    for _, setting in ipairs(List(unit, what, spec, "settings")) do F.DeclareSetting(unit, feat, setting) end
    for _, action in ipairs(List(unit, what, spec, "actions")) do F.DeclareAction(unit, feat, action) end
    for _, note in ipairs(List(unit, what, spec, "notes")) do
        if type(note) ~= "string" then Fail(unit, what .. ": 'notes' lists texts") end
        feat.notes[#feat.notes + 1] = note
    end

    feat.handle = setmetatable({}, HandleMeta)
    rawset(feat.handle, "id", id)
    rawset(feat.handle, "settings", F.Proxy(what, feat.settingById))
    featOf[feat.handle] = feat

    unit.features[#unit.features + 1] = feat
    unit.featureById[id] = feat
    unit.rows[#unit.rows + 1] = { kind = "feature", feature = feat }
    -- the first time: the default becomes the saved state
    local store = StoreOf(unit, feat.perCharacter).features
    if not base and store[id] == nil then store[id] = feat.default end
    return feat
end

-- The feature a need in another integration points at, or nil while it is not there.
function F.Later(feat, entry)
    local module = feat.unit.module or feat.unit
    local integration = module.integrationById[entry.integration]
    return integration and integration.featureById[entry.feature] or nil
end

---------------------------------------------------------------------------------------------
-- Turning on and off (Core\Units.lua decides which)
---------------------------------------------------------------------------------------------

-- One of the feature's own three functions. If it fails the feature stays off for the session.
local function Run(feat, what, fn)
    local ok, err = pcall(fn, feat.handle)
    if ok then return true end
    feat.error = tostring(err)
    feat.running = false
    Disconnect(feat)
    AE.Report(Where(feat, what), err)
    return false
end

function F.FlushLogin(feat)
    if not (AE.loggedIn and feat.running) or #feat.atLogin == 0 then return end
    local list = feat.atLogin
    feat.atLogin = {}
    for _, fn in ipairs(list) do Call(feat, "login", fn) end
end

function F.TurnOn(feat)
    feat.running = true
    Connect(feat)
    if not feat.started then
        feat.started = true
        if feat.start and not Run(feat, "start", feat.start) then return false end
    end
    F.FlushLogin(feat)
    if feat.on and not Run(feat, "on", feat.on) then return false end
    return true
end

-- off(f) runs when the feature is already cut off: what it hooked and wrapped behaves as if
-- the feature were not there, so off can put back what is still on screen.
function F.TurnOff(feat)
    feat.running = false
    Disconnect(feat)
    if feat.off then
        local ok, err = pcall(feat.off, feat.handle)
        if not ok then AE.Report(Where(feat, "off"), err) end
    end
end
