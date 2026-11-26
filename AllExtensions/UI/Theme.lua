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
    line       = { 0.50, 0.38, 0.19, 1 },     -- window edge, the line under the header
    lineSoft   = { 0.42, 0.33, 0.20, 0.90 },  -- cards, buttons
    lineQuiet  = { 0.40, 0.32, 0.20, 0.35 },  -- separators
    accent     = { 1.00, 0.80, 0.40, 1 },     -- the chosen entry's mark, glyphs
    gold       = { 1.00, 0.82, 0.20 },        -- headings
    goldSoft   = { 0.95, 0.82, 0.50 },        -- button text
    cream      = { 1.00, 0.93, 0.80 },        -- the addon's name
    brass      = { 0.90, 0.68, 0.30 },        -- small capitals under it
    text       = { 0.92, 0.89, 0.83 },
    textSoft   = { 0.80, 0.77, 0.70 },
    textDim    = { 0.58, 0.55, 0.50 },
    chosen     = { 0.21, 0.15, 0.08, 1 },     -- behind the chosen sidebar entry
    sideText   = { 0.84, 0.80, 0.72 },        -- sidebar entries
    chosenText = { 1.00, 0.90, 0.62 },        -- the chosen sidebar entry and menu option
    button     = { 0.135, 0.108, 0.070, 1 },
    buttonDown = { 0.19, 0.145, 0.085, 1 },
    hover      = { 0.90, 0.66, 0.22, 0.07 },  -- row highlight
    sectionFill = { 1.00, 0.88, 0.62, 0.045 }, -- inside the box of a section
    sectionRule = { 0.40, 0.32, 0.20, 0.30 }, -- between two rows of a section box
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
    width = 1100, height = 640,
    header = 72,        -- logo, name, banner
    headerLine = 82,    -- the line under the header
    contentTop = 92,    -- the sidebar and the pages start here
    contentBottom = 26, -- room for the footer line
    inset = 16,
    sidebarW = 188, sidebarGap = 12,
    cardW = 260,        -- the "about" card on the left of a module page
    rowH = 38,
    -- the Browse modules window (UI\Browse.lua)
    browseW = 860, browseH = 560,
    browseLine = 48,    -- the line under its title
    browseTop = 58,     -- the search box and the card start here
    browseCardW = 300,  -- the card of the chosen module, on the right
    inputH = 26,
    browseRowH = 46,
}

function T.Hex(c)
    local function byte(v) return math.floor(v * 255 + 0.5) end
    return ("|cff%02x%02x%02x"):format(byte(c[1]), byte(c[2]), byte(c[3]))
end
