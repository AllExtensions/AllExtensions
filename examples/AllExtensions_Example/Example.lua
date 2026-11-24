-- An example module for AllExtensions: a note on the screen when you gain a level.
--
-- Copy this folder, give it your own name (folder, TOC file and the id in the TOC) and change
-- what it does. docs\MODULES.md in the AllExtensions repository explains every part.

local ADDON = ...                     -- this folder's name. Never write it out: a fork has another.
local M = AllExtensions:Module(ADDON) -- the module this folder's TOC names

-- What the module offers its integrations: each may add a line to the note. An integration
-- sets M.shared.lines.<its id> = function(level) -> text or nil, and takes it out again.
M.shared.lines = {}

local note -- the handle of the feature below, set when it starts

local function Show(level)
    local text = "Level " .. level
    local top = note.settings.top
    if note.settings.wording == "left" and level < top then
        text = text .. ". " .. (top - level) .. " to go"
    end
    for _, line in pairs(M.shared.lines) do
        local more = line(level)
        if more then text = text .. ". " .. more end
    end
    UIErrorsFrame:AddMessage(text, 1, 0.82, 0)
end

-- A feature: something that runs, on or off. The window shows it as a switch. Its code is only
-- reached while it is on: the event below is not delivered to a feature that is off.
M:Feature({
    id = "level-note",
    label = "Note when you gain a level",
    desc = "Shows your new level in the middle of the screen.",
    -- Settings: values the feature reads. Never on/off. The window draws them under the switch.
    settings = {
        {
            id = "wording", kind = "choice", label = "Wording",
            options = { { key = "short", label = "Level only" }, { key = "left", label = "With levels to go" } },
            default = "left",
        },
        {
            id = "top", kind = "number", label = "Top level", desc = "The level you are heading for.",
            min = 10, max = 60, step = 10, default = 60,
        },
    },
    actions = {
        { label = "Show the note now", button = "Show", run = function() Show(UnitLevel("player")) end },
    },
    -- start(f) runs the first time the feature goes on in a session.
    start = function(f)
        note = f
        f:Event("PLAYER_LEVEL_UP", function(_, level) Show(level) end)
    end,
})

-- /ae example note. It exists only while the feature it needs runs.
M:Command({
    name = "note", summary = "Show the level note", needs = "level-note",
    run = function() Show(UnitLevel("player")) end,
})
