"""Draws every texture AllExtensions ships, as uncompressed 32-bit TGA files.

Run:  python3 tools/make_assets.py
Needs nothing but the standard library. All art is generated here, so the addon carries no
artwork taken from anywhere else. Shapes are white with an alpha edge and get their color in
Lua (SetVertexColor); only the logo and the header banner have their colors baked in.

Sizes are powers of two. 9-slice textures are 32x32 with 8 px corner slices, so a corner drawn
at 8 px maps one texture pixel to one screen pixel and 1 px lines stay crisp.

It also writes docs/curseforge-logo.png, the 400x400 project logo for the CurseForge page. That
file is not part of the addon.
"""
import math
import os
import random
import struct
import zlib

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "AllExtensions", "Assets")
DOCS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs")
SS = 4  # supersampling per axis


def write_tga(name, w, h, pixel):
    """pixel(x, y) -> (r, g, b, a) floats 0..1, y = 0 at the top."""
    rows = []
    for y in range(h - 1, -1, -1):  # TGA default: bottom row first
        row = bytearray()
        for x in range(w):
            r, g, b, a = pixel(x, y)
            row += bytes((clamp8(b), clamp8(g), clamp8(r), clamp8(a)))
        rows.append(bytes(row))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    path = os.path.join(OUT, name + ".tga")
    with open(path, "wb") as f:
        f.write(header)
        f.write(b"".join(rows))
    print("%-12s %3dx%-3d %7d bytes" % (name, w, h, os.path.getsize(path)))


def write_png(path, w, h, pixel):
    """pixel(x, y) -> (r, g, b, a) floats 0..1, y = 0 at the top. 8-bit RGBA, no filter."""
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw += bytes(clamp8(v) for v in pixel(x, y))

    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))

    with open(path, "wb") as f:
        f.write(bytes.fromhex("89504e470d0a1a0a"))  # PNG signature
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
        f.write(chunk(b"IEND", b""))
    print("%-12s %3dx%-3d %7d bytes" % (os.path.basename(path), w, h, os.path.getsize(path)))


def clamp8(v):
    return max(0, min(255, int(round(v * 255))))


def coverage(inside, x, y):
    """Share of the pixel (x, y) that lies inside the shape; inside(px, py) -> bool."""
    hit = 0
    for sy in range(SS):
        for sx in range(SS):
            if inside(x + (sx + 0.5) / SS, y + (sy + 0.5) / SS):
                hit += 1
    return hit / (SS * SS)


def white(alpha_fn, w, h):
    return lambda x, y: (1, 1, 1, alpha_fn(x, y))


def sd_round_box(px, py, cx, cy, hw, hh, r):
    """Signed distance to a rounded box (negative inside)."""
    qx, qy = abs(px - cx) - (hw - r), abs(py - cy) - (hh - r)
    return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r


def sd_circle(px, py, cx, cy, r):
    return math.hypot(px - cx, py - cy) - r


# --- 9-slice shapes -----------------------------------------------------------------------

def round_fill(size, radius):
    half = size / 2
    return lambda x, y: coverage(lambda px, py: sd_round_box(px, py, half, half, half, half, radius) <= 0, x, y)


def round_ring(size, radius, line):
    half = size / 2

    def inside(px, py):
        d = sd_round_box(px, py, half, half, half, half, radius)
        return -line <= d <= 0

    return lambda x, y: coverage(inside, x, y)


# --- small glyphs -------------------------------------------------------------------------

def disc(size, diameter):
    c = size / 2
    return lambda x, y: coverage(lambda px, py: sd_circle(px, py, c, c, diameter / 2) <= 0, x, y)


def segment_dist(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    t = max(0, min(1, ((px - ax) * vx + (py - ay) * vy) / (vx * vx + vy * vy)))
    return math.hypot(px - (ax + t * vx), py - (ay + t * vy))


def strokes(lines, width):
    def inside(px, py):
        return any(segment_dist(px, py, *ln) <= width / 2 for ln in lines)
    return lambda x, y: coverage(inside, x, y)


def gear(size, teeth=8):
    c = size / 2
    outer, inner, hole = size * 0.47, size * 0.36, size * 0.16

    def inside(px, py):
        dx, dy = px - c, py - c
        d = math.hypot(dx, dy)
        if d < hole:
            return False
        if d <= inner:
            return True
        if d > outer:
            return False
        # a tooth: within a fixed half-width of one of the tooth axes
        ang = math.atan2(dy, dx)
        step = 2 * math.pi / teeth
        rel = (ang + step / 2) % step - step / 2
        return abs(math.sin(rel)) * d <= size * 0.085

    return lambda x, y: coverage(inside, x, y)


# --- gradients ----------------------------------------------------------------------------

def fade_lr(w, h):
    """Solid on the left, clear on the right (a smooth step)."""
    def a(x, y):
        t = (x + 0.5) / w
        return 1 - (t * t * (3 - 2 * t))
    return a


def glow_line(w, h):
    """A soft horizontal light: bright along the middle row, fading up, down and to both ends."""
    def a(x, y):
        v = abs((y + 0.5) - h / 2) / (h / 2)
        u = abs((x + 0.5) - w / 2) / (w / 2)
        return max(0.0, (1 - v) ** 2.2) * max(0.0, 1 - u ** 3)
    return a


# --- logo: a puzzle piece (the usual sign for an extension) ---------------------------------

def logo_pixel(size):
    c = size / 2
    body = size * 0.27       # half size of the square body
    knob = size * 0.115      # knob / notch radius
    cx, cy = c - size * 0.05, c + size * 0.05  # body sits low-left, its knobs point up and right
    line = size * 0.035

    def dist(px, py):
        d = sd_round_box(px, py, cx, cy, body, body, size * 0.06)
        d = min(d, sd_circle(px, py, cx, cy - body - knob * 0.55, knob))      # knob on top
        d = min(d, sd_circle(px, py, cx + body + knob * 0.55, cy, knob))      # knob on the right
        d = max(d, -sd_circle(px, py, cx - body + knob * 0.45, cy, knob))     # notch on the left
        d = max(d, -sd_circle(px, py, cx, cy + body - knob * 0.45, knob))     # notch at the bottom
        return d

    top, bottom = (1.00, 0.88, 0.56), (0.80, 0.55, 0.20)
    edge = (0.36, 0.24, 0.08)

    def pixel(x, y):
        fill = coverage(lambda px, py: dist(px, py) <= -line, x, y)
        shape = coverage(lambda px, py: dist(px, py) <= 0, x, y)
        t = max(0.0, min(1.0, (y - (cy - body - knob * 1.5)) / (2 * body + knob * 1.5)))
        col = tuple(top[i] + (bottom[i] - top[i]) * t for i in range(3))
        if shape <= 0:
            return (col[0], col[1], col[2], 0)
        k = fill / shape  # share of the covered part that is fill, the rest is the dark edge
        return tuple(edge[i] + (col[i] - edge[i]) * k for i in range(3)) + (shape,)

    return pixel


# --- CurseForge logo: the puzzle piece on the window's dark plate, with a soft glow ----------

def page_logo_pixel(size):
    plate = (0.065, 0.058, 0.048)   # Theme.lua: color.window
    glow = (1.00, 0.80, 0.40)       # Theme.lua: color.accent
    inset = round(size * 0.075)
    piece = logo_pixel(size - 2 * inset)
    c = size / 2

    def pixel(x, y):
        d = math.hypot(x + 0.5 - c, y + 0.5 - c) / c
        g = 0.16 * max(0.0, 1 - d) ** 2
        bg = tuple(plate[i] + (glow[i] - plate[i]) * g for i in range(3))
        fg = piece(x - inset, y - inset)
        return tuple(bg[i] + (fg[i] - bg[i]) * fg[3] for i in range(3)) + (1,)

    return pixel


# --- header banner: rows of small tiles fading in from the left -----------------------------

def banner_pixel(w, h):
    rnd = random.Random(7)
    pitch, tile, radius = 16, 12, 3
    cols, rows = w // pitch + 1, h // pitch + 1
    level = [[rnd.random() for _ in range(cols)] for _ in range(rows)]
    gold = (1.00, 0.78, 0.38)

    def pixel(x, y):
        gx, gy = x // pitch, y // pitch
        cx, cy = gx * pitch + pitch / 2, gy * pitch + pitch / 2
        cov = coverage(lambda px, py: sd_round_box(px, py, cx, cy, tile / 2, tile / 2, radius) <= 0, x, y)
        v = level[gy][gx]
        strength = 0.05 + 0.10 * v + (0.22 if v > 0.93 else 0)   # a few tiles catch the light
        ramp = max(0.0, min(1.0, (x - w * 0.22) / (w * 0.55)))   # nothing behind the logo and name
        ramp = ramp * ramp * (3 - 2 * ramp)
        sheen = 0.75 + 0.25 * math.sin((x - y * 1.6) / 46.0)     # slow diagonal change
        bottom = max(0.0, min(1.0, (h - y) / 14.0))              # fades into the window below
        return (gold[0], gold[1], gold[2], cov * strength * ramp * sheen * bottom)

    return pixel


def main():
    os.makedirs(OUT, exist_ok=True)
    write_tga("fill4", 32, 32, white(round_fill(32, 4), 32, 32))
    write_tga("ring4", 32, 32, white(round_ring(32, 4, 1), 32, 32))
    write_tga("fill8", 32, 32, white(round_fill(32, 8), 32, 32))
    write_tga("knob", 16, 16, white(disc(16, 14), 16, 16))
    write_tga("close", 16, 16, white(strokes([(4, 4, 12, 12), (12, 4, 4, 12)], 1.8), 16, 16))
    write_tga("chevron", 16, 16, white(strokes([(4, 6, 8, 10.5), (8, 10.5, 12, 6)], 1.7), 16, 16))
    write_tga("gear", 32, 32, white(gear(32), 32, 32))
    write_tga("fade", 64, 8, white(fade_lr(64, 8), 64, 8))
    write_tga("glow", 64, 16, white(glow_line(64, 16), 64, 16))
    write_tga("logo", 64, 64, logo_pixel(64))
    write_tga("banner", 512, 64, banner_pixel(512, 64))
    write_png(os.path.join(DOCS, "curseforge-logo.png"), 400, 400, page_logo_pixel(400))


if __name__ == "__main__":
    main()
