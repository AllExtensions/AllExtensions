"""Draws a picture of the AllExtensions window without the game.

    py -3 -m pip install lupa pillow
    py -3 tests/render.py [output folder]      default: dist/preview

It loads the addon on the offline stand-in (tests/wowstub.lua), fakes the addons the tabs are
for, opens each tab and draws what the addon laid out: our own textures as they are, the game's
icons as plain squares, text in a Windows font. Good for catching layout mistakes (overlaps,
things running off an edge) before starting the game. It is not a screenshot: fonts and the
game's own art differ.
"""
import io
import os
import re
import sys

from lupa import lua51
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = os.path.join(ROOT, "AllExtensions")
TESTS = os.path.join(ROOT, "tests")
FONT = r"C:\Windows\Fonts\georgia.ttf"
MARGIN = 20

SETUP = r'''
local S = WowStub
for name, version in pairs({ RXPGuides = "v4.11.38", Almanac = "1.0.1", ShortestPathForever = "1.43.14", Questie = "12.12.0" }) do
    S.loaded[name] = true
    S.meta[name] = { Version = version }
end
S.meta.AllExtensions = { Version = "1.0.0", Author = "Oldkisik" }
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
LoadAddon()
S.Fire("ADDON_LOADED", "AllExtensions")
S.Fire("PLAYER_LOGIN")
S.Fire("PLAYER_ENTERING_WORLD", true, false)
S.Advance(1500)
AllExtensions:Open("rxp")
'''

fonts = {}


def font(size):
    size = round(size * 2) / 2
    if size not in fonts:
        fonts[size] = ImageFont.truetype(FONT, size)
    return fonts[size]


def read(path):
    with io.open(path, "r", encoding="utf-8") as f:
        return f.read()


def toc_files():
    return [l.strip() for l in read(os.path.join(ADDON, "AllExtensions.toc")).splitlines()
            if l.strip() and not l.startswith("#") and l.strip().lower().endswith(".lua")]


CODE = re.compile(r"\|c[0-9a-fA-F]{8}|\|r|\|T.-\|t")


def segments(text, base):
    """[(string, (r, g, b))] with the game's color codes applied."""
    out, color, pos = [], base, 0
    for m in CODE.finditer(text):
        if m.start() > pos:
            out.append((text[pos:m.start()], color))
        code = m.group(0)
        if code.startswith("|c"):
            color = tuple(int(code[i:i + 2], 16) for i in (4, 6, 8))
        elif code == "|r":
            color = base
        pos = m.end()
    if pos < len(text):
        out.append((text[pos:], color))
    return out


def wrap(segs, f, width):
    """Lines of [(string, color)], broken at spaces to fit width."""
    lines, line, used = [], [], 0.0
    for text, color in segs:
        for part in re.split(r"(\n| )", text):
            if part == "":
                continue
            if part == "\n":
                lines.append(line)
                line, used = [], 0.0
                continue
            w = f.getlength(part)
            if width and used + w > width and line and part != " ":
                lines.append(line)
                line, used = [], 0.0
            if part == " " and not line:
                continue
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
            if len(c) == 8:  # the fade turned by a quarter: strong at the top
                src = src.transpose(Image.Transpose.ROTATE_270)
                c = [0, 1, 0, 1]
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
        lines = wrap(segs, f, width if item["wrap"] else 0)
        layer = Image.new("RGBA", self.img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        y = y0
        for line in lines:
            total = sum(f.getlength(t) for t, _ in line)
            if not item["wrap"] and width and total > width:  # cut off, as the game does
                kept, used = [], 0.0
                for t, c in line:
                    if used + f.getlength(t) > width - f.getlength("..."):
                        break
                    kept.append((t, c))
                    used += f.getlength(t)
                line, total = kept + [("...", base)], used + f.getlength("...")
            x = x0
            if item["justify"] == "CENTER":
                x = x0 + ((x1 - x0) - total) / 2
            elif item["justify"] == "RIGHT":
                x = x1 - total
            for t, c in line:
                d.text((x, y), t, font=f, fill=c + (alpha,))
                x += f.getlength(t)
            y += item["size"] + 2
        self.img = Image.alpha_composite(self.img, self.clip_layer(layer, item))


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "dist", "preview")
    os.makedirs(out_dir, exist_ok=True)
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(read(os.path.join(TESTS, "wowstub.lua")))
    lua.execute(read(os.path.join(TESTS, "render.lua")))
    g = lua.globals()
    g.WowStub.Measure = lambda text, size: font(size).getlength(text)
    load_file = g.WowStub.LoadFile

    def load_addon():
        for rel in toc_files():
            load_file(rel, read(os.path.join(ADDON, rel.replace("\\", os.sep))))

    g.LoadAddon = load_addon
    lua.execute(SETUP)
    click = lua.eval("function(key) AllExtensions.UI.Peek().tabs[key]:Click() end")
    collect = lua.eval("function() return Render.Collect(AllExtensionsFrame) end")
    for key in ("rxp", "almanac", "qol", "settings"):
        click(key)
        items, left, bottom, w, h = collect()
        canvas = Canvas(left, bottom, w, h)
        for i in range(1, len(items) + 1):
            item = items[i]
            if item["kind"] == "tex":
                canvas.texture(item)
            else:
                canvas.text(item)
        path = os.path.join(out_dir, "tab-%s.png" % key)
        canvas.img.convert("RGB").save(path)
        print(path)


if __name__ == "__main__":
    main()
