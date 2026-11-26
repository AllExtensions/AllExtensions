"""Draws the CurseForge logo of each module: the core's logo with a round badge in the corner.

Run:  .venv/bin/python tools/make_module_logos.py
      .venv/bin/python tools/make_module_logos.py --addons "/path/to/Interface/AddOns"

Writes docs/curseforge-logo.png, 400x400, in each module repository next to this one. Needs
Pillow, as tests/render.py does. The files are not part of the addons.

The badge shows the addon a module extends:

  RestedXP         the logo of RestedXP Guides, read from the game's AddOns folder
  ItemTree         the logo of ItemTree, read from the game's AddOns folder
  Almanac          the game icon Almanac has in the AddOns list. The game keeps its icons inside
                   its data files, so the script downloads a 56 px copy. The icon's frame cuts
                   the wings, so its edges fade into the badge.
  Quality of Life  the gear of make_assets.py: the module extends no addon

The two logos and the icon are their owners' artwork. Nothing drawn here goes into an addon.
"""
import argparse
import io
import math
import os
import sys
import urllib.request

from PIL import Image, ImageDraw, ImageFilter

import addons
import install
import make_assets

SIZE, BADGE, RING, MARGIN = 400, 164, 5, 14
ACCENT, PLATE = (255, 204, 102), (17, 15, 12)   # Theme.lua: color.accent, color.window
INSIDE = BADGE - 2 * RING
ALMANAC_ICON = "https://wow.zamimg.com/images/wow/icons/large/achievement_quests_completed_08.jpg"


def core_logo():
    pixel = make_assets.page_logo_pixel(SIZE)
    logo = Image.new("RGBA", (SIZE, SIZE))
    logo.putdata([tuple(make_assets.clamp8(v) for v in pixel(x, y)) for y in range(SIZE) for x in range(SIZE)])
    return logo


def badge():
    scale = 4
    big = Image.new("RGBA", (BADGE * scale, BADGE * scale), (0, 0, 0, 0))
    draw = ImageDraw.Draw(big)
    draw.ellipse((0, 0, BADGE * scale - 1, BADGE * scale - 1), fill=ACCENT)
    draw.ellipse((RING * scale, RING * scale, (BADGE - RING) * scale - 1, (BADGE - RING) * scale - 1), fill=PLATE)
    return big.resize((BADGE, BADGE), Image.LANCZOS)


def installed(game, path):
    full = os.path.join(game, path)
    if not os.path.isfile(full):
        sys.exit("%s is missing. Install the addon in the game first." % full)
    return Image.open(full).convert("RGBA")


def downloaded(url):
    with urllib.request.urlopen(url, timeout=30) as answer:
        return Image.open(io.BytesIO(answer.read())).convert("RGBA")


def square(art, side):
    return art.resize((side, side), Image.LANCZOS)


def whole(art, gap):
    """The picture as large as the inside of the badge allows, with no pixel cut."""
    art = art.crop(art.getbbox())
    cx, cy = art.width / 2, art.height / 2
    alpha = art.getchannel("A").load()
    far = max(math.hypot(x + 0.5 - cx, y + 0.5 - cy)
              for y in range(art.height) for x in range(art.width) if alpha[x, y] > 24)
    k = (INSIDE / 2 - gap) / far
    return art.resize((round(art.width * k), round(art.height * k)), Image.LANCZOS)


def faded(art, side, edge):
    art = square(art, side)
    mask = Image.new("L", (side, side), 0)
    ImageDraw.Draw(mask).ellipse((edge, edge, side - edge - 1, side - edge - 1), fill=255)
    art.putalpha(mask.filter(ImageFilter.GaussianBlur(edge * 0.6)))
    return art


def gear(side):
    alpha = make_assets.gear(side)
    art = Image.new("RGBA", (side, side))
    art.putdata([ACCENT + (make_assets.clamp8(alpha(x, y)),) for y in range(side) for x in range(side)])
    return art


ART = {
    "AllExtensions_RestedXP": lambda game: square(installed(game, "RXPGuides/Textures/rxp_logo-128.blp"), INSIDE - 36),
    "AllExtensions_ItemTree": lambda game: whole(installed(game, "ItemTree/Art/logo.tga"), 6),
    "AllExtensions_Almanac": lambda game: faded(downloaded(ALMANAC_ICON), 132, 16),
    "AllExtensions_QoL": lambda game: gear(INSIDE - 36),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--addons", default=install.ADDONS, metavar="FOLDER",
                        help="the game's AddOns folder (default: %(default)s)")
    args = parser.parse_args()

    repos = addons.module_repos()
    for repo in repos:
        if os.path.basename(repo) not in ART:
            sys.exit("No badge for %s. Add it to ART in tools/make_module_logos.py." % os.path.basename(repo))

    base, at = core_logo(), SIZE - BADGE - MARGIN
    for repo in repos:
        art = ART[os.path.basename(repo)](args.addons)
        logo = base.copy()
        logo.alpha_composite(badge(), (at, at))
        logo.alpha_composite(art, (at + (BADGE - art.width) // 2, at + (BADGE - art.height) // 2))
        path = os.path.join(repo, "docs", "curseforge-logo.png")
        logo.convert("RGB").save(path)
        print(path)


if __name__ == "__main__":
    main()
