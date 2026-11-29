"""Draws pictures of the AllExtensions windows without the game.

    .venv/bin/pip install lupa pillow
    .venv/bin/python tests/render.py [output folder]      default: dist/preview

It loads the addon and its modules on the offline stand-in (tests/wowstub.lua, set up as in
run_tests.py), fakes the addons the modules are for, opens each page from the sidebar (one
card also with its commands shown) and
the Browse modules window (a chosen module, a search, a search without results, and a module
with several sources from tests/addons), and draws what was laid out: our own textures as they
are, the game's
icons as plain squares, text in Georgia. The game's font is wider than Georgia: the layout
measures Georgia times FONT_FACTOR (tests/wowstub.lua, measured in a screenshot of the game),
and the letters are drawn that far apart. So a text that is cut off or runs into another one
in the game does so here too. Good for catching layout mistakes (overlaps, things running
off an edge) before starting the game. It is not a screenshot: fonts and the game's own art
differ.
"""
import io
import os
import re
import sys

from lupa import lua51
from PIL import Image, ImageChops, ImageDraw, ImageFont

from run_tests import ROOT, TESTS, prepare, read

ADDON = os.path.join(ROOT, "AllExtensions")
FONT = "/System/Library/Fonts/Supplemental/Georgia.ttf"
MARGIN = 20

SETUP = r'''
local S = WowStub
for name, version in pairs({ RXPGuides = "v4.11.38", Almanac = "1.0.1", ShortestPathForever = "1.43.14", Questie = "12.12.0" }) do
    S.installed[name] = true
    S.meta[name] = { Version = version }
end
QuestieLoader = { ImportModule = function() return nil end }
SlashCmdList.SHORTESTPATHFOREVER = function() end
local frame = CreateFrame("Frame", "RXPFrame", UIParent, "BackdropTemplate")
frame:SetSize(250, 300)
frame.activeSteps = {}
RXP = {
    RXPFrame = frame, settings = { profile = { guideFontSize = 9 } },
    currentGuide = { name = "20-22 Test Zone", group = "RestedXP Test (A)", steps = {} },
    guideTextColors = {}, SetStep = function() end, UpdateStepCompletion = function() end, GetNpcName = function() end,
}
S.Login()
S.Advance(1500)
S.private.AllExtensions:Open("rxp")
'''

fonts = {}
FACTOR = 1.0  # the stand-in's FONT_FACTOR, read when the runtime starts


def font(size):
    size = round(size * 2) / 2
    if size not in fonts:
        fonts[size] = ImageFont.truetype(FONT, size)
    return fonts[size]


def length(f, text):
    """The width of text in the game's font."""
    return f.getlength(text) * FACTOR


CODE = re.compile(r"\|\||\|c[0-9a-fA-F]{8}|\|r|\|T.*?\|t")


def segments(text, base):
    """[(string, (r, g, b))] with the game's color codes applied. || is one |, as typed."""
    out, color, pos = [], base, 0
    for m in CODE.finditer(text):
        if m.start() > pos:
            out.append((text[pos:m.start()], color))
        code = m.group(0)
        if code == "||":
            out.append(("|", color))
        elif code.startswith("|c"):
            color = tuple(int(code[i:i + 2], 16) for i in (4, 6, 8))
        elif code == "|r":
            color = base
        pos = m.end()
    if pos < len(text):
        out.append((text[pos:], color))
    return out


def wrap(segs, f, width, nonspace=False):
    """Lines of [(string, color)], broken at spaces to fit width. With nonspace a word wider
    than a line is broken between letters, as the stand-in does."""
    lines, line, used = [], [], 0.0
    if width:
        width += 0.01  # a text measured as a whole fits its own width
    for text, color in segs:
        for part in re.split(r"(\n| )", text):
            if part == "":
                continue
            if part == "\n":
                lines.append(line)
                line, used = [], 0.0
                continue
            w = length(f, part)
            if width and used + w > width and line and part != " ":
                while line and line[-1][0] == " ":
                    line.pop()
                lines.append(line)
                line, used = [], 0.0
            if part == " " and not line:
                continue
            if width and nonspace and not line and w > width:
                piece = ""
                for ch in part:
                    if piece and length(f, piece + ch) > width:
                        lines.append([(piece, color)])
                        piece = ch
                    else:
                        piece += ch
                part, w = piece, length(f, piece)
            line.append((part, color))
            used += w
    lines.append(line)
    return lines


class Canvas:
    def __init__(self, left, bottom, w, h):
        self.left, self.top = left - MARGIN, bottom + h + MARGIN
        self.img = Image.new("RGBA", (int(w) + 2 * MARGIN, int(h) + 2 * MARGIN), (38, 42, 40, 255))
        self.textures = {}

    def box(self, item):
        x0 = item["x"] - self.left
        y0 = self.top - (item["y"] + item["h"])
        return x0, y0, x0 + item["w"], y0 + item["h"]

    def clip_layer(self, layer, item):
        clip = item["clip"]
        if not clip:
            return layer
        cx0 = clip[1] - self.left
        cy0 = self.top - (clip[2] + clip[4])
        mask = Image.new("L", layer.size, 0)
        ImageDraw.Draw(mask).rectangle([cx0, cy0, cx0 + clip[3], cy0 + clip[4]], fill=255)
        layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
        return layer

    def source(self, path):
        if path in self.textures:
            return self.textures[path]
        img = None
        marker = "\\AddOns\\AllExtensions\\"
        if marker in path:
            file = os.path.join(ADDON, path.split(marker, 1)[1].replace("\\", os.sep)) + ".tga"
            if os.path.exists(file):
                img = Image.open(file).convert("RGBA")
        if img is None:  # the game's art: a plain plate stands in for it
            img = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
            d = ImageDraw.Draw(img)
            d.rounded_rectangle([0, 0, 31, 31], 5, fill=(120, 96, 62, 255), outline=(60, 46, 28, 255))
            d.ellipse([10, 10, 21, 21], fill=(190, 160, 110, 255))
        self.textures[path] = img
        return img

    def texture(self, item):
        x0, y0, x1, y1 = self.box(item)
        w, h = max(1, int(round(x1 - x0))), max(1, int(round(y1 - y0)))
        r, g, b, a = [item["color"][i] for i in (1, 2, 3, 4)]
        a *= item["alpha"]
        if item["texture"] == "color":
            tile = Image.new("RGBA", (w, h), (int(r * 255), int(g * 255), int(b * 255), int(a * 255)))
        else:
            src = self.source(str(item["texture"]))
            c = [item["coords"][i] for i in range(1, len(item["coords"]) + 1)]
            sw, sh = src.size
            l, rr, t, bb = c[0] * sw, c[1] * sw, c[2] * sh, c[3] * sh
            flip_h, flip_v = l > rr, t > bb
            crop = src.crop((int(round(min(l, rr))), int(round(min(t, bb))), int(round(max(l, rr))), int(round(max(t, bb)))))
            if flip_h:
                crop = crop.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
            if flip_v:
                crop = crop.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
            if crop.size[0] == 0 or crop.size[1] == 0:
                return
            tile = crop.resize((w, h), Image.Resampling.BILINEAR)
            if item["rot"]:
                tile = tile.rotate(item["rot"] * 180 / 3.141592653589793, resample=Image.Resampling.BILINEAR)
            if item["desat"]:
                grey = tile.convert("L")
                tile = Image.merge("RGBA", (grey, grey, grey, tile.getchannel("A")))
            cr, cg, cb, ca = tile.split()
            tile = Image.merge("RGBA", (cr.point(lambda v: int(v * r)), cg.point(lambda v: int(v * g)),
                                        cb.point(lambda v: int(v * b)), ca.point(lambda v: int(v * a))))
        layer = Image.new("RGBA", self.img.size, (0, 0, 0, 0))
        layer.paste(tile, (int(round(x0)), int(round(y0))))
        layer = self.clip_layer(layer, item)
        if item["blend"] == "ADD":
            lit = Image.composite(layer, Image.new("RGBA", layer.size, (0, 0, 0, 255)), layer.getchannel("A")).convert("RGB")
            base = self.img.convert("RGB")
            self.img = ImageChops.add(base, lit).convert("RGBA")
        else:
            self.img = Image.alpha_composite(self.img, layer)

    def text(self, item):
        x0, y0, x1, _ = self.box(item)
        f = font(item["size"])
        base = tuple(int(item["color"][i] * 255) for i in (1, 2, 3))
        alpha = int(item["color"][4] * item["alpha"] * 255)
        segs = segments(item["text"], base)
        width = (x1 - x0) if item["fixed"] else 0
        lines = wrap(segs, f, width if item["wrap"] else 0, item["nonspace"])
        layer = Image.new("RGBA", self.img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        y = y0
        def fit(line, room):
            """The start of the line that fits into room, cut between letters."""
            kept, used = [], 0.0
            for t, c in line:
                while t and used + length(f, t) > room:
                    t = t[:-1]
                kept.append((t, c))
                used += length(f, t)
            return kept, used

        for line in lines:
            total = sum(length(f, t) for t, _ in line)
            if item["box"] and width and total > width:  # a text box shows the start of its text
                line, total = fit(line, width)
            elif width and total > width + 0.01:  # cut off, as the game does
                line, total = fit(line, width - length(f, "..."))
                line, total = line + [("...", base)], total + length(f, "...")
            x = x0
            if item["justify"] == "CENTER":
                x = x0 + ((x1 - x0) - total) / 2
            elif item["justify"] == "RIGHT":
                x = x1 - total
            for t, c in line:  # Georgia's letters, as far apart as the game's
                for ch in t:
                    d.text((x, y), ch, font=f, fill=c + (alpha,))
                    x += length(f, ch)
            y += item["size"] + 2
        self.img = Image.alpha_composite(self.img, self.clip_layer(layer, item))


# Browse modules: open it from the sidebar; search(text) types into its box.
BROWSE = r'''
local S = WowStub
local AE = S.private.AllExtensions
Browse = {
    open = function() AE.UI.Sidebar.Peek().browse:Click() end,
    choose = function(key) AE.UI.Browse.Peek().rows[key]:Click() end,
    search = function(text)
        local box = AE.UI.Browse.Peek().search
        box:SetFocus()
        S.Type(box, text)
        box:ClearFocus()
    end,
}
'''

# Opens the Status dropdown of Browse modules; its menu becomes RenderMenu.
MENU = r'''
WowStub.private.AllExtensions.UI.Browse.Peek().statusDrop:Click()
for _, f in ipairs(WowStub.frames) do
    if f._strata == "FULLSCREEN_DIALOG" and f._level == 20 and f._shown then RenderMenu = f end
end
'''

# A module with a fork and an integration with a fork; the chosen fork runs after a reload.
SOURCES = r'''
local S = WowStub
for _, name in ipairs({ "AllExtensions_TestKit", "AllExtensions_TestKit_Fork", "AllExtensions_TestKit_Other",
    "AllExtensions_TestKit_Other_Fork" }) do
    S.Install(name)
end
S.installed.Other, S.meta.Other = true, { Version = "2.0" }
S.Login()
local AE = S.private.AllExtensions
AE:Open("kit")
AE.Units.SetSource(AE.modules.kit, "AllExtensions_TestKit_Fork")
'''


def draw(lua, frames, path):
    """Draws the frames (by global name; the first one sets the picture's bounds) into path."""
    collect = lua.eval("function(...) local f = {} for i, n in ipairs({ ... }) do f[i] = _G[n] end "
                       "return Render.Collect(unpack(f)) end")
    items, left, bottom, w, h = collect(*frames)
    canvas = Canvas(left, bottom, w, h)
    for i in range(1, len(items) + 1):
        item = items[i]
        if item["kind"] == "tex":
            canvas.texture(item)
        else:
            canvas.text(item)
    canvas.img.convert("RGB").save(path)
    print(path)


def runtime(setup):
    global FACTOR
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    stub = prepare(lua)
    lua.execute(read(os.path.join(TESTS, "render.lua")))
    FACTOR = stub.FONT_FACTOR
    stub.Measure = lambda text, size: length(font(size), text)
    lua.execute(setup)
    lua.execute(BROWSE)
    return lua


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "dist", "preview")
    os.makedirs(out_dir, exist_ok=True)
    lua = runtime(SETUP)
    click = lua.eval("function(key) WowStub.private.AllExtensions.UI.Peek().entries[key]:Click() end")
    for key in ("rxp", "almanac", "qol", "settings"):
        click(key)
        draw(lua, ["AllExtensionsFrame"], os.path.join(out_dir, "page-%s.png" % key))

    # a card's useful commands, shown after a click on their caption
    commands = lua.eval("function() WowStub.private.AllExtensions.UI.Peek().pages.rxp.commands.hit:Click() end")
    click("rxp")
    commands()
    draw(lua, ["AllExtensionsFrame"], os.path.join(out_dir, "page-rxp-commands.png"))
    commands()

    browse = lua.globals().Browse
    browse.open()
    draw(lua, ["AllExtensionsFrame", "AllExtensionsBrowseFrame"], os.path.join(out_dir, "browse-over-window.png"))
    browse.choose("rxp")
    draw(lua, ["AllExtensionsBrowseFrame"], os.path.join(out_dir, "browse-chosen.png"))
    browse.search("quest")
    draw(lua, ["AllExtensionsBrowseFrame"], os.path.join(out_dir, "browse-search.png"))
    browse.search("zzz")
    draw(lua, ["AllExtensionsBrowseFrame"], os.path.join(out_dir, "browse-empty.png"))

    lua = runtime(SOURCES)
    browse = lua.globals().Browse
    browse.open()
    browse.choose("kit")
    draw(lua, ["AllExtensionsBrowseFrame"], os.path.join(out_dir, "browse-sources.png"))

    # the demo catalog (/ae browse demo): modules that are not installed
    lua = runtime(SETUP)
    lua.execute('SlashCmdList.ALLEXTENSIONS("browse demo")')
    browse = lua.globals().Browse
    draw(lua, ["AllExtensionsBrowseFrame"], os.path.join(out_dir, "catalog-list.png"))
    for key, name in (("herb-routes", "catalog-not-installed"), ("combat-timer", "catalog-link"),
                      ("qol", "catalog-installed"), ("cooldowns", "catalog-long"), ("text-check", "catalog-text")):
        browse.choose(key)
        draw(lua, ["AllExtensionsBrowseFrame"], os.path.join(out_dir, name + ".png"))
    lua.execute(MENU)
    draw(lua, ["AllExtensionsBrowseFrame", "RenderMenu"], os.path.join(out_dir, "catalog-status-open.png"))

    # the sidebar demo (/ae sidebar demo), scrolled to its long name
    lua = runtime(SETUP)
    lua.execute('SlashCmdList.ALLEXTENSIONS("sidebar demo on") '
                'WowStub.private.AllExtensions.UI.Sidebar.Peek().scroll:ScrollTo(260)')
    draw(lua, ["AllExtensionsFrame"], os.path.join(out_dir, "sidebar-demo.png"))


if __name__ == "__main__":
    main()
