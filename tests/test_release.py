"""Tests the changelog text that tools/release.py uploads to CurseForge.

    .venv/bin/python -m unittest tests/test_release.py
"""
import os
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import release  # noqa: E402


class PlayerNotesTest(unittest.TestCase):
    def test_the_authors_group_is_left_out(self):
        section = ("### Window\n\n- **Macro buttons.** New buttons.\n\n"
                   "### For module authors\n\n- **Module API.** API 3.\n- **Module ids.** Reserved.\n\n"
                   "### Routes\n\n- **Routes.** New route.")
        self.assertEqual(release.player_notes(section),
                         "### Window\n\n- **Macro buttons.** New buttons.\n\n### Routes\n\n- **Routes.** New route.")

    def test_the_authors_group_at_the_end(self):
        self.assertEqual(release.player_notes("### Window\n\n- a\n\n### For module authors\n\n- b"),
                         "### Window\n\n- a")

    def test_a_section_without_the_group_stays(self):
        section = "- **Routes.** New route.\n- **Rows.** New breaks."
        self.assertEqual(release.player_notes(section), section)

    def test_only_the_authors_group_leaves_nothing(self):
        self.assertEqual(release.player_notes("### For module authors\n\n- b"), "")

    def test_the_changelog_of_this_repository(self):
        with open(os.path.join(ROOT, "CHANGELOG.md"), encoding="utf-8") as file:
            notes = release.changelog_section(file.read(), "1.1.0")
        shown = release.player_notes(notes)
        self.assertNotIn("For module authors", shown)
        self.assertIn("### Window", shown)


if __name__ == "__main__":
    unittest.main()
