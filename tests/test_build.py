"""Tests which files tools/build.py packs.

    .venv/bin/python -m unittest tests/test_build.py
"""
import os
import re
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import build  # noqa: E402

CORE = os.path.join(ROOT, "AllExtensions")


class PackedFilesTest(unittest.TestCase):
    def test_do_not_package_folder_is_left_out(self):
        packed = build.packed_files(CORE)
        self.assertTrue([file for file in build.files_in(CORE) if "/do-not-package/" in file], "the core has demo files")
        self.assertEqual([file for file in packed if "do-not-package" in file], [])
        self.assertIn("Assets/logo.tga", packed)

    def test_tooltip_demo_images_exist(self):
        with open(os.path.join(CORE, "UI", "Pages.lua"), encoding="utf-8") as f:
            calls = re.findall(r"Demo(?:Image|Pair)\(([^)]*)\)", f.read())
        names = [name for call in calls for name in re.findall(r'"([^"]+)"', call)]
        self.assertTrue(names, "Pages.lua names the demo images")
        for name in names:
            file = name if name.endswith(".png") else name + ".tga"
            self.assertTrue(os.path.isfile(os.path.join(CORE, "Assets", "do-not-package", file)), file)


if __name__ == "__main__":
    unittest.main()
