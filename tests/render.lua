-- For tests\render.py: lists the visible pieces of a window in drawing order, each with where
-- it sits. Runs on top of tests\wowstub.lua.
--
-- The positions come from the stand-in's layout (WowStub.Rect: anchors to other regions, sizes
-- from two anchors, scroll children). Frame scale is ignored.

local S = WowStub
Render = {}

local LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4 }
local rectOf = S.Rect

-- A text anchored on its left and its right side is as wide as the room between.
local function widthFixed(region)
    if region._w ~= nil then return true end
    local left, right
    for point in pairs(region._points) do
        if point:find("LEFT") then left = true elseif point:find("RIGHT") then right = true end
    end
    return left and right or false
end

local function levelOf(frame)
    if frame._level then return frame._level end
    return frame._parent and levelOf(frame._parent) + 1 or 1
end

local function emit(frame, alpha, clip, out)
    if not frame._shown then return end
    alpha = alpha * (frame._alpha or 1)
    local regions = {}
    for i, region in ipairs(frame._regions) do
        if region._shown and LAYER[region._layer or "ARTWORK"] then regions[#regions + 1] = { region, i } end
    end
    table.sort(regions, function(a, b)
        local la, lb = LAYER[a[1]._layer or "ARTWORK"], LAYER[b[1]._layer or "ARTWORK"]
        if la ~= lb then return la < lb end
        local sa, sb = a[1]._sub or 0, b[1]._sub or 0
        if sa ~= sb then return sa < sb end
        return a[2] < b[2]
    end)
    for _, entry in ipairs(regions) do
        local region = entry[1]
        local left, bottom, w, h = rectOf(region)
        local item = { x = left, y = bottom, w = w, h = h, alpha = alpha * (region._alpha or 1), clip = clip }
        if region._type == "FontString" then
            if region._text and region._text ~= "" then
                item.kind, item.text, item.size = "text", region._text, region._fontSize or 12
                item.color = region._color or { 1, 1, 1, 1 }
                item.justify = region._justifyH or "LEFT"
                item.fixed = widthFixed(region)
                item.wrap = region._wrap ~= false and item.fixed
                item.nonspace = region._nonSpace or false
                out[#out + 1] = item
            end
        elseif region._texture and w > 0 and h > 0 then
            item.kind, item.texture = "tex", region._texture
            item.color = region._texture == "color" and region._colorTex or (region._vc or { 1, 1, 1, 1 })
            item.coords = region._coords or { 0, 1, 0, 1 }
            item.blend = region._blend or "BLEND"
            item.desat = region._desat or false
            item.rot = region._rot or 0
            out[#out + 1] = item
        end
    end
    -- a text box draws its text itself, over its own textures
    if frame._type == "EditBox" and (frame._text or "") ~= "" then
        local left, bottom, w, h = rectOf(frame)
        local inset = frame._insets or { 0, 0, 0, 0 }
        local size = frame._fontSize or 12
        out[#out + 1] = {
            kind = "text", text = frame._text, size = size, color = frame._color or { 1, 1, 1, 1 },
            justify = "LEFT", wrap = false, nonspace = false, fixed = true, alpha = alpha, clip = clip, box = true,
            x = left + inset[1], y = bottom + (h - size - 2) / 2, w = w - inset[1] - inset[2], h = size + 2,
        }
    end
    local children = {}
    for i, child in ipairs(frame._children) do children[i] = { child, i, levelOf(child) } end
    table.sort(children, function(a, b)
        if a[3] ~= b[3] then return a[3] < b[3] end
        return a[2] < b[2]
    end)
    local inner = clip
    if frame._type == "ScrollFrame" then
        local left, bottom, w, h = rectOf(frame)
        inner = { left, bottom, w, h }
    end
    for _, entry in ipairs(children) do emit(entry[1], alpha, inner, out) end
end

-- Everything visible in frame (and, for popups, in the frames listed after it), back to front.
function Render.Collect(frame, ...)
    local out = {}
    for _, f in ipairs({ frame, ... }) do emit(f, 1, nil, out) end
    local left, bottom, w, h = rectOf(frame)
    return out, left, bottom, w, h
end
