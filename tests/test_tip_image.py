"""Tests tools/tip_image.py.

    .venv/bin/python -m unittest tests/test_tip_image.py

The pictures are made in a temporary folder.
"""
import contextlib
import io
import os
import struct
import sys
import tempfile
import unittest

from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import tip_image  # noqa: E402


class TipImageTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def path(self, name):
        return os.path.join(self.dir.name, name)

    def picture(self, w, h, name="in.png"):
        image = Image.new("RGBA", (w, h), (0, 0, 255, 255))
        image.putpixel((0, 0), (255, 0, 0, 255))  # top left: red
        image.save(self.path(name))
        return self.path(name)

    def run_tool(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = tip_image.main(list(args))
        return code, out.getvalue()

    def test_tga_header_and_row_order(self):
        out = self.path("a.tga")
        code, text = self.run_tool(self.picture(100, 50), out)
        self.assertEqual(code, 0)
        with open(out, "rb") as f:
            data = f.read()
        header = struct.unpack("<BBBHHBHHHHBB", data[:18])
        self.assertEqual(header[2], 2)
        self.assertEqual((header[8], header[9], header[10]), (128, 64, 32))
        self.assertEqual(len(data), 18 + 128 * 64 * 4)
        # the first stored row is the bottom one: blue (B, G, R, A), the red corner is in the last row
        self.assertEqual(data[18:22], bytes((255, 0, 0, 255)))
        self.assertEqual(data[-128 * 4:-128 * 4 + 4], bytes((0, 0, 255, 255)))
        self.assertIn('image = { file = "a.tga", width = 100, height = 50 },', text)
        self.assertIn("128x64", text)

    def test_png(self):
        out = self.path("a.png")
        code, text = self.run_tool(self.picture(100, 50), out)
        self.assertEqual(code, 0)
        with Image.open(out) as image:
            self.assertEqual(image.size, (128, 64))
            self.assertEqual(image.convert("RGBA").getpixel((127, 63)), (0, 0, 255, 255))
        self.assertIn('image = { file = "a.png", width = 100, height = 50 },', text)

    def test_width_keeps_proportions(self):
        for name in ("w.tga", "w.png"):
            code, text = self.run_tool(self.picture(400, 100), self.path(name), "--width", "256")
            self.assertEqual(code, 0)
            self.assertIn('file = "%s", width = 256, height = 64 }' % name, text)

    def test_power_of_two_picture_is_not_stretched(self):
        self.assertEqual(tip_image.convert(self.picture(64, 32), self.path("p.tga")), (64, 32, 64, 32))

    def test_sides_outside_the_limits(self):
        for w, h in ((600, 100), (100, 10), (10, 100), (100, 513)):
            code, text = self.run_tool(self.picture(w, h), self.path("x.tga"))
            self.assertEqual(code, 1)
            self.assertIn("outside 16 to 512", text)
        code, text = self.run_tool(self.picture(400, 100), self.path("x.tga"), "--width", "800")
        self.assertEqual(code, 1)
        self.assertFalse(os.path.exists(self.path("x.tga")))

    def test_other_extension(self):
        code, text = self.run_tool(self.picture(64, 64), self.path("x.jpg"))
        self.assertEqual(code, 1)
        self.assertIn(".tga or .png", text)

    def test_pair(self):
        on, off = self.path("on.tga"), self.path("off.png")
        code, text = self.run_tool(self.picture(100, 50, "on.png"), on, "--off", self.picture(200, 100, "off-in.png"), off, "--width", "100")
        self.assertEqual(code, 0)
        self.assertEqual(os.path.getsize(on), 18 + 128 * 64 * 4)
        with Image.open(off) as image:
            self.assertEqual(image.size, (128, 64))
        self.assertIn('image = { on = "on.tga", off = "off.png", width = 100, height = 50 },', text)
        self.assertIn("on.tga: 128x64", text)
        self.assertIn("off.png: 128x64", text)

    def test_pair_of_two_sizes_writes_nothing(self):
        on, off = self.path("on.tga"), self.path("off.tga")
        code, text = self.run_tool(self.picture(100, 50, "on.png"), on, "--off", self.picture(100, 60, "off-in.png"), off)
        self.assertEqual(code, 1)
        self.assertIn("the same shown size, not 100x50 and 100x60", text)
        self.assertFalse(os.path.exists(on) or os.path.exists(off))

    def test_pair_with_one_out_file(self):
        out = self.path("a.tga")
        code, text = self.run_tool(self.picture(64, 32, "on.png"), out, "--off", self.picture(64, 32, "off-in.png"), out)
        self.assertEqual(code, 1)
        self.assertIn("the two out files must differ", text)
        self.assertFalse(os.path.exists(out))


if __name__ == "__main__":
    unittest.main()
