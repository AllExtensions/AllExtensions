-- AllExtensions: a host for modules, with one window for all of them.
--
-- How it is put together:
--   * A module is a set of features for one other addon ("RestedXP", "Almanac") or for the game
--     itself ("Quality of Life"). Its code lives in its own addon folder, loaded on demand. Its
--     TOC says what it is (X-AllExtensions-Module and the fields around it).
--   * An integration extends one module for one more addon ("RestedXP for Questie"). It is an
--     addon folder too.
--   * This addon, the core, finds those folders in the game's addon list (Core\Units.lua), loads
--     the ones that are turned on and whose addon is loaded, and starts their features
--     (Core\Features.lua). A module that is off or whose addon is missing is never loaded, so it
--     cannot break anything.
--   * Several folders may offer the same module: a fork. One of them runs; the player picks it.
--   * Modules reach the core only through the global AllExtensions table (Core\API.lua).
--     Everything else in this folder is private.
--   * Shared jobs (Core\Jobs.lua) are things any module may need from some other addon, such as
--     a route to a place. A module asks the job; which addon answers is the core's business.
--   * The window draws each module's features and settings from what the module declared
--     (UI\Pages.lua). Modules build no page.
--   * Commands all go through /ae (Core\Commands.lua).
--
-- The contract for module authors is docs\MODULES.md.

local ADDON, AE = ...

AE.name = ADDON
AE.API_VERSION = 3 -- what "## X-AllExtensions-API:" in a module's TOC is compared with
AE.loggedIn = false

---------------------------------------------------------------------------------------------
-- Other addons: loaded, version, installed
---------------------------------------------------------------------------------------------

local CA = _G.C_AddOns

local function Game(name)
    return (CA and CA[name]) or _G[name]
end

function AE.Meta(addon, field)
    local get = Game("GetAddOnMetadata")
    if not get then return nil end
    local ok, value = pcall(get, addon, field)
    if ok and type(value) == "string" and value ~= "" then return value end
    return nil
end

function AE.IsLoaded(addon)
    local check = Game("IsAddOnLoaded")
    if not check then return false end
    local ok, loaded, finished = pcall(check, addon)
    if not ok then return false end
    -- C_AddOns.IsAddOnLoaded returns "loaded or loading", then "finished loading"
    if finished ~= nil then return (loaded and true or false), (finished and true or false) end
    return loaded and true or false
end

function AE.NumAddOns()
    local count = Game("GetNumAddOns")
    return count and count() or 0
end

-- name, title, notes, loadable, reason. which: a place in the game's addon list, or a folder name.
function AE.AddOnInfo(which)
    local info = Game("GetAddOnInfo")
    if not info then return nil end
    local ok, name, title, notes, loadable, reason = pcall(info, which)
    if ok then return name, title, notes, loadable, reason end
    return nil
end

-- "loaded", "off" (installed, but it does not run in this session) or "missing"
function AE.AddOnState(addon)
    if AE.IsLoaded(addon) then return "loaded" end
    local name, _, _, _, reason = AE.AddOnInfo(addon)
    if name and reason ~= "MISSING" then return "off" end
    return "missing"
end

-- True when the addon runs in this session, or will: during the login an enabled addon may
-- simply not have had its turn yet (the game loads them in alphabetical order).
function AE.Present(addon)
    if AE.IsLoaded(addon) then return true end
    if AE.loggedIn then return false end
    local name, _, _, loadable, reason = AE.AddOnInfo(addon)
    return name ~= nil and loadable and not reason and not AE.IsLoadOnDemand(addon) or false
end

function AE.IsLoadOnDemand(addon)
    local check = Game("IsAddOnLoadOnDemand")
    if not check then return false end
    local ok, yes = pcall(check, addon)
    return ok and yes and true or false
end

-- Loads an addon that is load on demand. Returns true, or false and the game's reason.
function AE.LoadAddOn(addon)
    local load = Game("LoadAddOn")
    if not load then return false, "MISSING" end
    local loaded, reason = load(addon)
    return loaded and true or false, reason
end

AE.version = AE.Meta(ADDON, "Version") or "dev"

---------------------------------------------------------------------------------------------
-- Errors: nothing is printed to chat. What fails is marked in the window, and the error goes
-- to the game's error handler (BugSack and the like pick it up there).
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

-- Core\Start.lua calls this at PLAYER_LOGIN.
function AE.RunLogin()
    AE.loggedIn = true
    local list = atLogin
    atLogin = {}
    for _, fn in ipairs(list) do AE.Try("login", fn) end
end

---------------------------------------------------------------------------------------------
-- Window (UI\MainFrame.lua fills these in)
---------------------------------------------------------------------------------------------

AE.UI = AE.UI or {}

function AE:Toggle(page)
    if AE.UI.Toggle then AE.Try("window", AE.UI.Toggle, page) end
end

-- commands: also shows the useful commands on the module's card, for what was typed wrong.
function AE:Open(page, commands)
    if AE.UI.Open then AE.Try("window", AE.UI.Open, page, commands) end
end

-- Called after anything the window shows has changed, so an open window follows.
function AE:RefreshUI()
    if AE.UI.Refresh then AE.Try("window", AE.UI.Refresh) end
end
