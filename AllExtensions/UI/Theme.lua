-- Colors, sizes and texture paths of the window. One look: warm near-black plates, thin
-- bronze lines, gold for what is active.

local ADDON, AE = ...

local T = {}
AE.Theme = T

local ASSETS = "Interface\\AddOns\\" .. ADDON .. "\\Assets\\"
function T.Tex(name) return ASSETS .. name end

T.color = {
    window     = { 0.065, 0.058, 0.048, 0.97 },
    card       = { 0.090, 0.080, 0.064, 0.96 },
    sunken     = { 0.040, 0.037, 0.032, 0.95 },
    line       = { 0.50, 0.38, 0.19, 1 },     -- window edge, the line the tabs stand on
    lineSoft   = { 0.42, 0.33, 0.20, 0.90 },  -- cards, buttons
    lineQuiet  = { 0.40, 0.32, 0.20, 0.35 },  -- separators
    accent     = { 1.00, 0.80, 0.40, 1 },     -- active edges and glows
    gold       = { 1.00, 0.82, 0.20 },        -- headings
    goldSoft   = { 0.95, 0.82, 0.50 },        -- button text
    cream      = { 1.00, 0.93, 0.80 },        -- the addon's name
    brass      = { 0.90, 0.68, 0.30 },        -- small capitals under it
    text       = { 0.92, 0.89, 0.83 },
    textSoft   = { 0.80, 0.77, 0.70 },
    textDim    = { 0.58, 0.55, 0.50 },
    tabOff     = { 0.085, 0.078, 0.066, 1 },
    tabOffEdge = { 0.36, 0.28, 0.16, 1 },
    tabOn      = { 0.21, 0.15, 0.08, 1 },
    tabText    = { 0.84, 0.80, 0.72 },
    tabTextOn  = { 1.00, 0.90, 0.62 },
    button     = { 0.135, 0.108, 0.070, 1 },
    buttonDown = { 0.19, 0.145, 0.085, 1 },
    hover      = { 0.90, 0.66, 0.22, 0.07 },  -- row highlight
    trackOff   = { 0.23, 0.23, 0.25, 1 },
    trackOn    = { 0.62, 0.49, 0.27, 1 },
    knobOff    = { 0.55, 0.56, 0.58, 1 },
    knobOn     = { 0.92, 0.89, 0.82, 1 },
    good       = { 0.45, 0.85, 0.45 },
    warn       = { 1.00, 0.66, 0.25 },
    bad        = { 1.00, 0.38, 0.30 },
    idle       = { 0.55, 0.55, 0.55 },
}

T.size = {
    width = 900, height = 640,
    header = 72,        -- logo, name, banner
    tabTop = 78, tabH = 30, tabGap = 4,
    contentTop = 122,   -- pages start here
    contentBottom = 26, -- room for the footer line
    inset = 16,
    cardW = 260,        -- the "about" card on the left of a module page
    rowH = 38,
}

function T.Hex(c)
    local function byte(v) return math.floor(v * 255 + 0.5) end
    return ("|cff%02x%02x%02x"):format(byte(c[1]), byte(c[2]), byte(c[3]))
end
