"""Which folders next to the core count as module repositories.

    .venv/bin/python -m unittest tests/test_addons.py
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import addons  # noqa: E402


class ModuleRepos(unittest.TestCase):
    def setUp(self):
        self.beside = tempfile.mkdtemp()
        self.root = self.make("AllExtensions", "AllExtensions/AllExtensions.toc")

    def make(self, name, *files):
        path = os.path.join(self.beside, name)
        os.makedirs(path)
        for file in files:
            os.makedirs(os.path.dirname(os.path.join(path, file)), exist_ok=True)
            open(os.path.join(path, file), "w").close()
        return path

    def test_folder_of_pictures_is_no_module_repository(self):
        self.make("AllExtensions_Assets", "screenshot.png")
        copy = self.make("AllExtensions_Copy", "AllExtensions_Copy/AllExtensions_Copy.toc")
        self.assertEqual(addons.module_repos(self.root), [copy])
        self.assertEqual(addons.addon_places(self.root), [self.root, copy])

    def test_clone_without_addon_folder_stops_the_tools(self):
        self.make("AllExtensions_Empty", ".git/HEAD")
        with self.assertRaises(SystemExit):
            addons.addon_places(self.root)


if __name__ == "__main__":
    unittest.main()
