-- Shared jobs. A job is something any module may need from some other addon: a route to a
-- place, facts about a quest. A module asks the job (M:Job("route")), and a provider answers.
-- A job's providers are tried in the order they were added: the first one that is available
-- takes the job.
--
-- Modules never call a provider's addon themselves. So a module keeps working when the player
-- uses another route addon, and two modules never drive the same addon in two ways.

local _, AE = ...

local Jobs = { order = {}, byName = {} }
AE.Jobs = Jobs

-- title: the job's name in the window ("Routes"). api: the functions modules get.
function Jobs.Define(name, title, api)
    local job = { name = name, title = title, api = api, providers = {} }
    -- what modules hold: the job's functions, and nothing they could change for each other
    job.facade = setmetatable({}, {
        __index = function(_, key)
            local fn = api[key]
            if fn then return fn end
            error(("AllExtensions: the job '%s' has no '%s'"):format(name, tostring(key)), 2)
        end,
        __newindex = function() error("AllExtensions: a job cannot be changed", 2) end,
        __metatable = false,
    })
    Jobs.byName[name] = job
    Jobs.order[#Jobs.order + 1] = job
    return job
end

-- provider = { title = "Questie", addon = "Questie" (nil: the game itself),
--              Available = function() -> bool, and the functions its job asks for }
function Jobs.Provide(name, provider)
    local job = Jobs.byName[name]
    job.providers[#job.providers + 1] = provider
end

function Jobs.Get(name)
    return Jobs.byName[name]
end

-- The provider that takes the job now, or nil.
function Jobs.Provider(name)
    local job = Jobs.byName[name]
    for _, provider in ipairs(job and job.providers or {}) do
        local ok, yes = pcall(provider.Available)
        if ok and yes then return provider end
    end
    return nil
end

-- For the window: who does the job. The provider's title and "loaded"; without a provider,
-- the first one's title and its addon's state ("loaded" while it is still starting up, "off"
-- or "missing").
function Jobs.Status(name)
    local job = Jobs.byName[name]
    if not job then return nil end
    local provider = Jobs.Provider(name)
    if provider then return provider.title, "loaded" end
    local first = job.providers[1]
    if not first then return nil end
    return first.title, first.addon and AE.AddOnState(first.addon) or "missing"
end
