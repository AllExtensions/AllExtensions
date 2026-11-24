-- Saved settings. One table for the account (AllExtensionsDB) and one for the character
-- (AllExtensionsCharDB). Modules never touch these: they declare features and settings, and get
-- a "data" table of their own for anything else they keep.
--
--   db.modules[<module id>] = {
--       enabled  = false,          the module's switch (nil: on)
--       source   = "<folder>",     the addon folder that runs this module (forks: Core\Units.lua)
--       features = { id = bool },  what the player turned on and off
--       settings = { key = value },
--       data     = {},             the module's own table
--       integrations = { [<integration id>] = { the same fields } },
--   }
--
-- The character's table has the same shape, without "enabled" and "source".

local _, AE = ...

local Store = {}
AE.Store = Store

local VERSION = 2

local function Table(parent, key)
    if type(parent[key]) ~= "table" then parent[key] = {} end
    return parent[key]
end

-- Version 1.0.0 kept one flat table per module, with the module's switch and everything the
-- module saved side by side. That table becomes the module's "data"; the module itself turns
-- what it knows in there into features and settings the first time it loads.
local function Upgrade(root)
    if root.version then return end
    for id, old in pairs(Table(root, "modules")) do
        if type(old) == "table" then
            local data = {}
            for key, value in pairs(old) do
                if key ~= "enabled" then data[key] = value end
            end
            root.modules[id] = { enabled = old.enabled, data = data }
        end
    end
    root.version = VERSION
end

function Store.Setup()
    if type(_G.AllExtensionsDB) ~= "table" then _G.AllExtensionsDB = {} end
    if type(_G.AllExtensionsCharDB) ~= "table" then _G.AllExtensionsCharDB = {} end
    local db, cdb = _G.AllExtensionsDB, _G.AllExtensionsCharDB
    Upgrade(db)
    Upgrade(cdb)
    for _, key in ipairs({ "modules", "window", "minimap", "ui" }) do Table(db, key) end
    Table(cdb, "modules")
    AE.db, AE.cdb = db, cdb
end

-- The account's and the character's table of a module or an integration.
function Store.For(unit)
    local function at(root)
        local t = Table(root.modules, unit.module and unit.module.id or unit.id)
        if unit.module then t = Table(Table(t, "integrations"), unit.id) end
        Table(t, "features")
        Table(t, "settings")
        Table(t, "data")
        return t
    end
    return at(AE.db), at(AE.cdb)
end
