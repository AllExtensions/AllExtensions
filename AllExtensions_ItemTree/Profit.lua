-- ItemTree: what a recipe card's crafts earn or lose when you sell what they make.
--
-- It changes none of ItemTree's files. A recipe card in ItemTree's Professions tab (the
-- ItemTree_Professions folder) shows, on its hover, "To reach 100 (on its own):", the crafts,
-- and what their materials cost at auction prices. This adds the profit under it: what those
-- crafts make, sold on the auction house or to a vendor, less what ItemTree says they cost.
--
-- It reads ItemTree's own state, never its tooltip text:
--   ItemTree.Professions.pane.nodePool.used    the card frames on the canvas
--   card.alone                                 set where the hover shows that section
--   card.rect.node                             the recipe: out (the item made), n (how many one
--                                              craft makes, else 1), greyAt, cost (or costed)
--   cost                                       crafts, toRank, copper, priced, fee, pattern and
--                                              parts { item, count, copper }
--   ItemTree.Prices.Lowest, Auction, Vendor    the prices ItemTree uses itself
-- If an ItemTree update changes one of them, the lines are not added. Nothing else breaks.

local ADDON = ...
local M = AllExtensions:Module(ADDON)

M:Setting({
    id = "cut", kind = "number", label = "Auction house cut", min = 0, max = 15, step = 5, default = 5,
    desc = "The share of a sale the auction house keeps, in percent.",
    tip = "5 at your faction's auction house, 15 at a neutral one.",
})
M:Note("Hover a recipe card in ItemTree's Professions tab. Under \"To reach\" you see the profit per craft and the profit to reach that level, on the auction house and at a vendor.")
M:Note("Auction prices are the cheapest listing, as ItemTree prices the materials, less the cut. The deposit is not counted.")
M:Note("Profit per craft counts the materials only. The profit to reach a level also counts the pattern or the trainer fee, as ItemTree's price does.")

local WORDS = {
    each = "Profit per craft:",
    reach = "Profit to reach %d:",
    crafts = "Profit for %d crafts:",
    auction = "Auction house",
    vendor = "Vendor",
    unknown = "Profit unknown: no price for %s",
    material = "a material",
}
local UNKNOWN_MARK = "Profit unknown:"

-- ItemTree's own colours, by its Theme's keys; the RGB is for an ItemTree without its Theme.
local COLOURS = {
    head = { "ITEMTREE_COLOR_TEXT_BODY", "ffe8dcb8" },
    row = { "ITEMTREE_COLOR_QUALITY_COMMON", "ffffffff" },
    muted = { "ITEMTREE_COLOR_TEXT_MUTED", "ff9d9d9d" },
    gain = { "ITEMTREE_COLOR_KEEP_YES", "ff40ff40" },
    loss = { "ITEMTREE_COLOR_KEEP_NO", "ffff4040" },
}

local function Field(t, key)
    return type(t) == "table" and rawget(t, key) or nil
end

local function ItemTreeTable()
    local it = rawget(_G, "ItemTree")
    return type(it) == "table" and it or nil
end

-- A function of ItemTree's, called safely: its first answer, or nil.
local function Ask(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if ok then
        return value
    end
    return nil
end

local function Paint(colour, text)
    local theme = Field(ItemTreeTable(), "Theme")
    local painted = Ask(Field(theme, "Colorise"), colour[1], text)
    if type(painted) == "string" and painted ~= "" then
        return painted
    end
    return "|c" .. colour[2] .. text .. "|r"
end

-- Money as ItemTree writes it, else "1g 2s 3c".
local function Coins(pane, copper)
    local text = Ask(Field(pane, "CoinText"), copper)
    if type(text) == "string" and text ~= "" then
        return text
    end
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if rest > 0 or #parts == 0 then parts[#parts + 1] = rest .. "c" end
    return table.concat(parts, " ")
end

local function Signed(pane, copper)
    copper = math.floor(copper + 0.5)
    if copper < 0 then
        return Paint(COLOURS.loss, "-" .. Coins(pane, -copper))
    end
    return Paint(COLOURS.gain, "+" .. Coins(pane, copper))
end

local function Indent(pane)
    local text = Ask(Field(pane, "SectionIndent"))
    return type(text) == "string" and text or "   "
end

local function ItemName(pane, id)
    local name = Ask(Field(pane, "ItemName"), Field(pane, "names"), id, false)
    return type(name) == "string" and name ~= "" and name or WORDS.material
end

-- The recipe of a card in ItemTree's Professions tab whose hover shows the crafts section, and
-- the pane; nil for any other frame.
local function Card(owner)
    if type(owner) ~= "table" or type(rawget(owner, "alone")) ~= "table" then
        return nil
    end
    local node = Field(rawget(owner, "rect"), "node")
    if type(node) ~= "table" then
        return nil
    end
    local pane = Field(Field(ItemTreeTable(), "Professions"), "pane")
    local used = Field(Field(pane, "nodePool"), "used")
    if type(used) ~= "table" then
        return nil
    end
    for _, frame in ipairs(used) do
        if frame == owner then
            return node, pane
        end
    end
    return nil
end

-- The climb the card's section describes, as ItemTree's own section reads it: its cost, the
-- crafts and the level they reach (nil where ItemTree names none).
local function Climb(node)
    local cost = Field(node, "cost") or Field(node, "costed")
    local crafts = tonumber(Field(cost, "crafts"))
    if not crafts or crafts <= 0 or type(Field(cost, "parts")) ~= "table" then
        return nil
    end
    local hi = tonumber(Field(cost, "toRank"))
    local grey = tonumber(Field(node, "greyAt"))
    if grey and hi and grey < hi then
        hi = grey
    end
    return cost, crafts, hi
end

-- The materials' copper over the whole climb, and the first material with no price.
local function Materials(cost)
    local copper, missing = 0, nil
    for _, part in ipairs(cost.parts) do
        local price = tonumber(Field(part, "copper"))
        if price then
            copper = copper + price
        elseif not missing then
            missing = tonumber(Field(part, "item")) or 0
        end
    end
    if cost.priced ~= true and not missing then
        missing = 0
    end
    return copper, missing
end

-- What one of the made item sells for: on the auction house after the cut, and at a vendor.
local function SalePrices(item)
    local prices = Field(ItemTreeTable(), "Prices")
    local auction = tonumber(Ask(Field(prices, "Lowest"), item)) or tonumber(Ask(Field(prices, "Auction"), item))
    if auction and auction > 0 then
        auction = math.floor(auction * (100 - M.settings.cut) / 100)
    else
        auction = nil
    end
    local vendor = tonumber(Ask(Field(prices, "Vendor"), item))
    if vendor and vendor <= 0 then
        vendor = nil
    end
    return auction, vendor
end

-- The lines under the card's hover, each { text, right }; nil where there is nothing to say.
local function Lines(node, pane)
    local cost, crafts, hi = Climb(node)
    local item = tonumber(Field(node, "out"))
    if not cost or not item then
        return nil
    end
    local indent = Indent(pane)
    local materials, missing = Materials(cost)
    local auction, vendor = SalePrices(item)
    if missing or (not auction and not vendor) then
        local what = missing and missing > 0 and ItemName(pane, missing) or (missing and WORDS.material) or ItemName(pane, item)
        return { { text = Paint(COLOURS.muted, WORDS.unknown:format(what)) } }
    end
    local each = tonumber(Field(node, "n")) or 1
    local total = tonumber(cost.copper) or materials
    local sales = {}
    if auction then sales[#sales + 1] = { WORDS.auction, auction } end
    if vendor then sales[#sales + 1] = { WORDS.vendor, vendor } end

    local lines = { { text = Paint(COLOURS.head, WORDS.each) } }
    for _, sale in ipairs(sales) do
        lines[#lines + 1] = {
            text = indent .. Paint(COLOURS.row, sale[1]),
            right = Signed(pane, each * sale[2] - materials / crafts),
        }
    end
    local head = hi and WORDS.reach:format(hi) or WORDS.crafts:format(crafts)
    lines[#lines + 1] = { text = Paint(COLOURS.head, head) }
    for _, sale in ipairs(sales) do
        lines[#lines + 1] = {
            text = indent .. Paint(COLOURS.row, sale[1]),
            right = Signed(pane, crafts * each * sale[2] - total),
        }
    end
    return lines
end

-- Our lines are already in this tooltip: its Show ran again.
local function HasOurLines(tooltip)
    local prefix = tooltip:GetName()
    for i = 1, tooltip:NumLines() do
        local left = _G[prefix .. "TextLeft" .. i]
        local text = left and left:GetText()
        if text and (text:find(WORDS.each, 1, true) or text:find(UNKNOWN_MARK, 1, true)) then
            return true
        end
    end
    return false
end

local function OnTooltipShown(tooltip)
    local node, pane = Card(tooltip:GetOwner())
    if not node or HasOurLines(tooltip) then
        return
    end
    local lines = Lines(node, pane)
    if not lines then
        return
    end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        if line.right then
            tooltip:AddDoubleLine(line.text, line.right)
        else
            tooltip:AddLine(line.text, nil, nil, nil, true)
        end
    end
    tooltip:Show()
end

-- The profit lines are all the module does, so its one feature has no switch of its own.
M:Feature({
    id = "profit",
    base = true,
    start = function(f)
        f:Hook(GameTooltip, "Show", OnTooltipShown)
    end,
})
