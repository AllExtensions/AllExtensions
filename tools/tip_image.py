"""Turns a picture into a texture for a tooltip image (`image = { ... }` in a declaration).

Run:  .venv/bin/python tools/tip_image.py <picture> <out.tga|out.png> [--width N]
      .venv/bin/python tools/tip_image.py <on picture> <on out> --off <off picture> <off out> [--width N]
Needs Pillow. The picture may be any format Pillow opens. The shown size is the picture's own
size, or with --width the picture scaled to that width. The game needs sides that are powers
of two, so the file is stretched to the next power of two on each side and the game stretches
it back to the shown size. A .tga is written uncompressed, 32 bit; a .png is optimized.
Both shown sides must be from 16 to 512. It prints the line to paste into the declaration.
With --off it writes the two pictures of a switch (`image = { on = ..., off = ... }`); they
must have the same shown size.
"""
import argparse
import os
import struct
import sys

from PIL import Image

MIN_SIDE, MAX_SIDE = 16, 512


def power_of_two(n):
    p = 1
    while p < n:
        p *= 2
    return p


def shown_size(size, width=None):
    w, h = size
    if width is not None:
        h = round(h * width / w)
        w = width
    for side in (w, h):
        if not MIN_SIDE <= side <= MAX_SIDE:
            raise ValueError("the shown size %dx%d is outside %d to %d on a side" % (w, h, MIN_SIDE, MAX_SIDE))
    return w, h


def write_tga(path, image):
    """Uncompressed 32-bit TGA, bottom row first (the header of tools/make_assets.py)."""
    w, h = image.size
    pixels = image.convert("RGBA").tobytes()
    rows = []
    for y in range(h - 1, -1, -1):
        row = pixels[y * w * 4:(y + 1) * w * 4]
        rows.append(b"".join(bytes((row[i + 2], row[i + 1], row[i], row[i + 3])) for i in range(0, len(row), 4)))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    with open(path, "wb") as f:
        f.write(header)
        f.write(b"".join(rows))


def load(picture, out, width=None):
    """The picture and its shown size, after the checks that need no file written."""
    if os.path.splitext(out)[1].lower() not in (".tga", ".png"):
        raise ValueError("the out file must end in .tga or .png")
    with Image.open(picture) as source:
        image = source.convert("RGBA")
    return image, shown_size(image.size, width)


def write(image, shown, out):
    """Writes out and returns (shown width, shown height, file width, file height)."""
    file_w, file_h = power_of_two(shown[0]), power_of_two(shown[1])
    image = image.resize((file_w, file_h), Image.LANCZOS)
    if os.path.splitext(out)[1].lower() == ".tga":
        write_tga(out, image)
    else:
        image.save(out, "PNG", optimize=True)
    return shown[0], shown[1], file_w, file_h


def convert(picture, out, width=None):
    """Writes out and returns (shown width, shown height, file width, file height)."""
    image, shown = load(picture, out, width)
    return write(image, shown, out)


def convert_pair(on, off, width=None):
    """on, off: (picture, out). Writes both outs, or none if one picture is refused. Returns
    what convert returns: the two files have the same sizes."""
    if os.path.abspath(on[1]) == os.path.abspath(off[1]):
        raise ValueError("the two out files must differ")
    (on_image, on_shown), (off_image, off_shown) = (load(picture, out, width) for picture, out in (on, off))
    if on_shown != off_shown:
        raise ValueError("the two pictures must have the same shown size, not %dx%d and %dx%d" % (on_shown + off_shown))
    write(off_image, off_shown, off[1])
    return write(on_image, on_shown, on[1])


def report(out, sizes):
    shown_w, shown_h, file_w, file_h = sizes
    print("%s: %dx%d, %d bytes, shown at %dx%d" % (os.path.basename(out), file_w, file_h, os.path.getsize(out), shown_w, shown_h))


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("picture")
    parser.add_argument("out")
    parser.add_argument("--off", nargs=2, metavar=("PICTURE", "OUT"),
                        help="the picture for the switch turned off; the first picture is then the one for on")
    parser.add_argument("--width", type=int)
    args = parser.parse_args(argv)
    try:
        if args.off:
            sizes = convert_pair((args.picture, args.out), args.off, args.width)
        else:
            sizes = convert(args.picture, args.out, args.width)
    except ValueError as error:
        print("tip_image: %s" % error)
        return 1
    report(args.out, sizes)
    if args.off:
        report(args.off[1], sizes)
        print('image = { on = "%s", off = "%s", width = %d, height = %d },' % (
            os.path.basename(args.out), os.path.basename(args.off[1]), sizes[0], sizes[1]))
    else:
        print('image = { file = "%s", width = %d, height = %d },' % (os.path.basename(args.out), sizes[0], sizes[1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
