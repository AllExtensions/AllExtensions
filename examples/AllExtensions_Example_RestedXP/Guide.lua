-- An example integration for AllExtensions: it adds the name of your RestedXP guide to the
-- Example module's level note.
--
-- An integration belongs to one module (X-AllExtensions-Module in the TOC) and connects it to
-- one other addon (X-AllExtensions-Addon). It is loaded when the module runs and that addon
-- is loaded. docs\MODULES.md in the AllExtensions repository explains every part.

local ADDON = ...
local I = AllExtensions:Integration(ADDON)

-- I.module is what the module shares with its integrations (M.shared in the module's files).
local lines = I.module.lines

-- Reads RestedXP Guides from outside. Its fields may change with an update, so check them.
local function GuideLine()
    local guide = RXP and RXP.currentGuide
    if type(guide) == "table" and type(guide.name) == "string" then return "Guide: " .. guide.name end
end

I:Feature({
    id = "guide-name",
    label = "Guide name in the level note",
    desc = "Adds the name of your RestedXP guide to the note.",
    on = function() lines.rxp = GuideLine end,
    -- off(f): the feature has been cut off. Take back what it put somewhere else.
    off = function() lines.rxp = nil end,
})
