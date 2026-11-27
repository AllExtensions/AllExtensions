"""Tests tools/catalog.py without the network.

    .venv/bin/python -m unittest tests/test_catalog.py

The repositories are built in memory (a zip) or in a temporary folder. The data file is loaded
in Lua 5.1 with lupa.
"""
import io
import os
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools"))
import catalog  # noqa: E402

TOC = {
    "Interface": "16001", "Title": "AllExtensions: Example", "Notes": "A note.", "Author": "Someone",
    "Version": "1.0.0", "IconTexture": "Interface\\Icons\\INV_Misc_Note_01", "LoadOnDemand": "1",
    "Dependencies": "AllExtensions", "X-AllExtensions-API": "1", "X-AllExtensions-Module": "example",
    "X-AllExtensions-Name": "Example",
}


def toc(**changes):
    fields = dict(TOC)
    for key, value in changes.items():
        key = key.replace("_", "-")
        if value is None:
            fields.pop(key, None)
        else:
            fields[key] = value
    return "".join("## %s: %s\n" % item for item in fields.items()) + "\nExample.lua\n"


def make_zip(files, top="Example-main", extra=()):
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as z:
        for path, content in files.items():
            z.writestr(top + "/" + path if top else path, content)
        for name, content in extra:
            z.writestr(name, content)
    return buffer.getvalue()


def repo(files):
    return catalog.ZipSource(make_zip(files))


def one(**changes):
    return {"AllExtensions_Example/AllExtensions_Example.toc": toc(**changes)}


def problems(files):
    return catalog.check("https://github.com/o/Example", repo(files)).problems


class RuleTests(unittest.TestCase):
    def test_a_good_module_passes(self):
        result = catalog.check("a", repo(one()))
        self.assertEqual(result.problems, [])
        self.assertEqual(result.units[0]["id"], "example")

    def test_no_module_fails(self):
        files = {"README.md": "x", "AllExtensions_Example/AllExtensions_Example.toc": toc(X_AllExtensions_Module=None)}
        self.assertEqual(problems(files), [catalog.say("no_unit")])
        self.assertEqual(problems({"README.md": "x"}), [catalog.say("no_unit")])

    def test_each_rule_has_its_message(self):
        folder = "AllExtensions_Example"
        cases = [
            (dict(X_AllExtensions_Module="Bad_Id"), catalog.say("id_form", folder, "module", "`Bad_Id`")),
            (dict(X_AllExtensions_Module="reset"), catalog.say("id_reserved", folder, "reset")),
            (dict(X_AllExtensions_Module="browse"), catalog.say("id_reserved", folder, "browse")),
            (dict(X_AllExtensions_Module="sidebar"), catalog.say("id_reserved", folder, "sidebar")),
            (dict(X_AllExtensions_API=None), catalog.say("api_missing", folder)),
            (dict(X_AllExtensions_API="one"), catalog.say("api_missing", folder)),
            (dict(X_AllExtensions_API=str(catalog.core_api() + 1)),
             catalog.say("api_new", folder, str(catalog.core_api() + 1), catalog.core_api())),
            (dict(LoadOnDemand=None), catalog.say("lod", folder)),
            (dict(LoadOnDemand="0"), catalog.say("lod", folder)),
            (dict(IconTexture=None), catalog.say("icon_missing", folder)),
            (dict(IconTexture="INV_Misc_Note_01"), catalog.say("icon_form", folder, folder)),
            (dict(X_AllExtensions_Uses="route, nothing"), catalog.say("job", folder, "`nothing`")),
            (dict(X_Curse_Project_ID="abc"), catalog.say("curse", folder)),
            (dict(Notes="x" * 1001), catalog.say("long", folder, "`Notes`", catalog.MAX_VALUE)),
        ]
        for changes, message in cases:
            with self.subTest(changes=changes):
                self.assertEqual(problems(one(**changes)), [message])

    def test_known_jobs_and_a_curse_id_pass(self):
        self.assertEqual(problems(one(X_AllExtensions_Uses="route, questdata", X_Curse_Project_ID="123")), [])

    def test_integration_rules(self):
        files = one()
        files["AllExtensions_Example_Other/AllExtensions_Example_Other.toc"] = toc(
            X_AllExtensions_Integration="other", IconTexture=None, X_AllExtensions_Addon="Other")
        self.assertEqual(problems(files), [])
        files["AllExtensions_Example_Other/AllExtensions_Example_Other.toc"] = toc(
            X_AllExtensions_Integration="Other!", X_AllExtensions_Addon=None)
        self.assertEqual(problems(files), [
            catalog.say("id_form", "AllExtensions_Example_Other", "integration", "`Other!`"),
            catalog.say("integration_addon", "AllExtensions_Example_Other")])

    def test_two_folders_with_one_id(self):
        files = one()
        files["AllExtensions_Example_Fork/AllExtensions_Example_Fork.toc"] = toc()
        self.assertEqual(problems(files), [catalog.say(
            "twice", "AllExtensions_Example", "AllExtensions_Example_Fork", "module", "`example`")])

    def test_toc_that_is_too_large(self):
        files = one()
        files["AllExtensions_Example/AllExtensions_Example.toc"] += "# x\n" * catalog.MAX_TOC
        self.assertEqual(problems(files), [catalog.say("toc_big", "AllExtensions_Example", catalog.MAX_TOC // 1024)])


class IconTests(unittest.TestCase):
    folder = "AllExtensions_Example"

    def icon(self, value, files=()):
        data = one(IconTexture=value)
        for path in files:
            data[path] = "x"
        return problems(data)

    def test_a_game_icon_passes(self):
        self.assertEqual(self.icon("Interface\\Icons\\Anything"), [])
        self.assertEqual(self.icon("interface/icons/Anything"), [])

    def test_a_file_in_the_modules_folder_passes_with_or_without_extension(self):
        base = "Interface\\AddOns\\AllExtensions_Example\\Art\\icon"
        self.assertEqual(self.icon(base, ["AllExtensions_Example/Art/icon.tga"]), [])
        self.assertEqual(self.icon(base, ["AllExtensions_Example/Art/icon.blp"]), [])
        self.assertEqual(self.icon(base + ".tga", ["AllExtensions_Example/Art/icon.tga"]), [])

    def test_picture_formats(self):
        base = "Interface\\AddOns\\AllExtensions_Example\\icon"
        for ext in (".jpg", ".jpeg", ".JPG"):
            self.assertEqual(self.icon(base, ["AllExtensions_Example/icon" + ext]), [], ext)
        self.assertEqual(self.icon(base + ".png", ["AllExtensions_Example/icon.png"]), [])
        self.assertEqual(self.icon(base + ".PNG", ["AllExtensions_Example/icon.png"]), [])
        self.assertEqual(len(self.icon(base, ["AllExtensions_Example/icon.png"])), 1)
        self.assertEqual(len(self.icon(base + ".gif", ["AllExtensions_Example/icon.gif"])), 1)

    def test_a_file_that_is_not_there_fails(self):
        value = "Interface\\AddOns\\AllExtensions_Example\\Art\\icon"
        self.assertEqual(self.icon(value), [catalog.say("icon_file", self.folder, "`%s`" % value)])
        self.assertEqual(len(self.icon(value, ["AllExtensions_Example/Art/icon.png"])), 1)

    def test_a_file_outside_the_modules_folder_fails(self):
        other = "Interface\\AddOns\\Other\\icon"
        self.assertEqual(self.icon(other, ["Other/icon.tga"]), [catalog.say("icon_other", self.folder, self.folder)])
        up = "Interface\\AddOns\\AllExtensions_Example\\..\\Other\\icon"
        self.assertEqual(self.icon(up, ["Other/icon.tga"]), [catalog.say("icon_form", self.folder, self.folder)])


class AddressTests(unittest.TestCase):
    def test_links_to_files_fail(self):
        base = "https://github.com/o/r"
        for address in (base + "/blob/main/modules.txt", base + "/raw/main/x", base + "/releases/download/1/x.zip",
                        base + "/archive/refs/heads/main.zip", base + ".zip"):
            with self.subTest(address=address):
                self.assertEqual(catalog.check_address(address).problems, [catalog.say("file_link")])

    def test_other_addresses_fail(self):
        for address in ("http://github.com/o/r", "https://gitlab.com/o/r", "https://github.com/o", "o/r",
                        "https://github.com/o/r/", "https://github.com/o/r/tree/main"):
            with self.subTest(address=address):
                self.assertEqual(catalog.check_address(address).problems, [catalog.say("address")])


class ZipTests(unittest.TestCase):
    def test_the_top_folder_is_dropped(self):
        source = catalog.ZipSource(make_zip({"A/b.toc": "x", "c.txt": "y"}, top="Repo-main"))
        self.assertEqual(source.paths(), ["A/b.toc", "c.txt"])
        self.assertEqual(source.read("c.txt"), b"y")

    def test_a_path_that_leaves_the_folder_fails(self):
        for name in ("Example-main/../evil.txt", "/etc/passwd", "Example-main\\..\\x", "Example-main/a/../../x"):
            with self.subTest(name=name):
                data = make_zip({"a.txt": "x"}, extra=[(name, "x")])
                with self.assertRaises(catalog.RepositoryError) as caught:
                    catalog.ZipSource(data)
                self.assertEqual(str(caught.exception), catalog.say("zip_path"))

    def test_two_top_folders_and_a_bad_zip_fail(self):
        with self.assertRaises(catalog.RepositoryError):
            catalog.ZipSource(make_zip({"a.txt": "x"}, extra=[("Other/b.txt", "x")]))
        with self.assertRaises(catalog.RepositoryError) as caught:
            catalog.ZipSource(b"not a zip")
        self.assertEqual(str(caught.exception), catalog.say("zip_bad"))

    def test_a_file_that_is_too_large_is_not_read(self):
        source = catalog.ZipSource(make_zip({"big.toc": "x" * 1000}))
        with self.assertRaises(catalog.RepositoryError):
            source.read("big.toc", 100)

    def test_a_zip_with_too_many_files_fails(self):
        old = catalog.MAX_FILES
        catalog.MAX_FILES = 3
        try:
            with self.assertRaises(catalog.RepositoryError) as caught:
                catalog.ZipSource(make_zip({"f%d" % i: "x" for i in range(5)}))
            self.assertEqual(str(caught.exception), catalog.say("zip_many", 3))
        finally:
            catalog.MAX_FILES = old

    def test_a_symbolic_link_is_not_a_file(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as z:
            z.writestr("Example-main/real.txt", "x")
            link = zipfile.ZipInfo("Example-main/link.tga")
            link.external_attr = 0o120777 << 16
            z.writestr(link, "real.txt")
        self.assertEqual(catalog.ZipSource(buffer.getvalue()).paths(), ["real.txt"])

    def test_a_download_that_is_too_large_is_refused(self):
        class Answer(io.BytesIO):
            headers = {"Content-Length": str(catalog.MAX_ZIP + 1)}

            def __enter__(self):
                return self

        class Opener:
            def open(self, request, timeout):
                return Answer()

        old = catalog.urllib.request.build_opener
        catalog.urllib.request.build_opener = lambda *handlers: Opener()
        try:
            with self.assertRaises(catalog.RepositoryError) as caught:
                catalog.download("o", "r")
            self.assertEqual(str(caught.exception), catalog.say("zip_big", catalog.MAX_ZIP // 1024 // 1024))
        finally:
            catalog.urllib.request.build_opener = old


class NetworkTests(unittest.TestCase):
    def fake(self, error):
        class Opener:
            def open(self, request, timeout):
                raise error

        self.old = catalog.urllib.request.build_opener
        catalog.urllib.request.build_opener = lambda *handlers: Opener()
        self.addCleanup(setattr, catalog.urllib.request, "build_opener", self.old)

    def http(self, code):
        return catalog.urllib.error.HTTPError("https://github.com/o/r", code, "x", {}, None)

    def test_network_reasons_are_not_rule_failures(self):
        for error in (self.http(500), self.http(503), self.http(429), catalog.urllib.error.URLError("x"),
                      TimeoutError()):
            with self.subTest(error=error):
                self.fake(error)
                with self.assertRaises(catalog.NetworkError):
                    catalog.download("o", "r")
                result = catalog.check_address("https://github.com/o/r")
                self.assertEqual((result.problems, result.passed), ([], False))
                self.assertTrue(result.unread)

    def test_not_found_is_a_rule_failure(self):
        self.fake(self.http(404))
        result = catalog.check_address("https://github.com/o/r")
        self.assertEqual(result.problems, [catalog.say("fetch", "GitHub answered 404")])
        self.assertIsNone(result.unread)

    def lines(self, tmp, *names):
        listing = os.path.join(tmp, "modules.txt")
        with open(listing, "w") as f:
            f.write("".join("https://github.com/o/%s\n" % n for n in names))
        return listing

    def test_write_leaves_the_data_file_when_a_line_is_unread(self):
        good = repo(one())
        old = catalog.open_repository

        def fake_open(address, local=False):
            if address.endswith("Down"):
                raise catalog.NetworkError(catalog.say("unread", "no answer from GitHub"))
            return good

        catalog.open_repository = fake_open
        self.addCleanup(setattr, catalog, "open_repository", old)
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "data.lua")
            with open(out, "w") as f:
                f.write("old")
            listing = self.lines(tmp, "Up", "Down")
            self.assertEqual(catalog.write(listing, out), catalog.UNREAD)
            with open(out) as f:
                self.assertEqual(f.read(), "old")
            with self.assertRaises(SystemExit) as code:
                sys.argv = ["catalog.py", "write", "--list", listing, "--out", out]
                catalog.main()
            self.assertEqual(code.exception.code, 1)

    def test_check_reports_unread_lines_with_exit_code_2_or_1(self):
        good = repo(one())
        old = catalog.open_repository

        def fake_open(address, local=False):
            if address.endswith("Down"):
                raise catalog.NetworkError(catalog.say("unread", "GitHub answered 503"))
            if address.endswith("Bad"):
                return repo(one(LoadOnDemand=None))
            return good

        catalog.open_repository = fake_open
        self.addCleanup(setattr, catalog, "open_repository", old)
        with tempfile.TemporaryDirectory() as tmp:
            for names, expected in ((("Up", "Down"), 2), (("Up", "Down", "Bad"), 1), (("Up",), 0)):
                listing = self.lines(tmp, *names)
                results = catalog.evaluate(catalog.read_list(listing))
                text = catalog.report(results)
                self.assertEqual(catalog.say("unread_heading") in text, "Down" in names)
                self.assertEqual(catalog.say("unread_again") in text, "Down" in names)
                sys.argv = ["catalog.py", "check", listing]
                with self.assertRaises(SystemExit) as code:
                    catalog.main()
                self.assertEqual(code.exception.code, expected, names)


class FolderTests(unittest.TestCase):
    def test_a_folder_reads_like_a_zip(self):
        with tempfile.TemporaryDirectory() as tmp:
            for path, text in one().items():
                os.makedirs(os.path.dirname(os.path.join(tmp, path)), exist_ok=True)
                with open(os.path.join(tmp, path), "w") as f:
                    f.write(text)
            os.makedirs(os.path.join(tmp, ".git"))
            with open(os.path.join(tmp, ".git", "config"), "w") as f:
                f.write("x")
            source = catalog.FolderSource(tmp)
            self.assertEqual(source.paths(), ["AllExtensions_Example/AllExtensions_Example.toc"])
            self.assertEqual(catalog.check("a", source).problems, [])


class ListTests(unittest.TestCase):
    def setUp(self):
        self.sources = {}
        self.old = catalog.open_repository
        catalog.open_repository = lambda address, local=False: self.sources[address]

    def tearDown(self):
        catalog.open_repository = self.old

    def add(self, name, files):
        address = "https://github.com/o/" + name
        self.sources[address] = repo(files)
        return address

    def test_a_taken_module_id_is_a_note_and_a_source(self):
        first = self.add("One", one(Author="First", X_Curse_Project_ID="42"))
        second = self.add("Two", one(Author="Second"))
        results = catalog.evaluate([first, second])
        self.assertEqual([r.passed for r in results], [True, True])
        self.assertEqual(results[0].notes, [])
        self.assertEqual(results[1].notes, [catalog.say("note_taken", "`example`", "`%s`" % first)])
        module, = catalog.entries(results)
        self.assertEqual(module["author"], "First")
        self.assertEqual(module["link"], "https://www.curseforge.com/projects/42")
        self.assertEqual(module["sources"], [{"folder": "AllExtensions_Example", "author": "Second", "link": second}])

    def test_the_same_address_twice_is_a_note(self):
        first = self.add("One", one())
        results = catalog.evaluate([first, first])
        self.assertEqual(results[1].notes[0], catalog.say("note_twice"))

    def test_an_integration_without_its_module_is_a_note(self):
        files = {"AllExtensions_Example_Other/AllExtensions_Example_Other.toc":
                 toc(X_AllExtensions_Integration="other", X_AllExtensions_Addon="Other")}
        address = self.add("Other", files)
        results = catalog.evaluate([address])
        self.assertTrue(results[0].passed)
        self.assertEqual(results[0].notes, [catalog.say("note_parent", "`example`", "`other`")])
        self.assertEqual(catalog.entries(results), [])

    def test_a_folder_without_a_project_takes_the_one_of_its_repository(self):
        files = one(X_Curse_Project_ID="42")
        files["AllExtensions_Example_Other/AllExtensions_Example_Other.toc"] = toc(
            X_AllExtensions_Integration="other", X_AllExtensions_Addon="Other", IconTexture=None)
        module, = catalog.entries(catalog.evaluate([self.add("One", files)]))
        self.assertEqual(module["integrations"][0]["link"], "https://www.curseforge.com/projects/42")

    def test_two_projects_in_a_repository_leave_the_repository_as_the_link(self):
        files = one(X_Curse_Project_ID="42")
        files["AllExtensions_Second/AllExtensions_Second.toc"] = toc(
            X_AllExtensions_Module="second", X_Curse_Project_ID="43")
        files["AllExtensions_Example_Other/AllExtensions_Example_Other.toc"] = toc(
            X_AllExtensions_Integration="other", X_AllExtensions_Addon="Other", IconTexture=None)
        address = self.add("One", files)
        module = next(m for m in catalog.entries(catalog.evaluate([address])) if m["id"] == "example")
        self.assertEqual(module["link"], "https://www.curseforge.com/projects/42")
        self.assertEqual(module["integrations"][0]["link"], address)

    def test_a_failing_line_is_left_out_and_the_run_goes_on(self):
        bad = self.add("Bad", one(LoadOnDemand=None))
        good = self.add("Good", one())
        results = catalog.evaluate([bad, good])
        self.assertEqual([r.passed for r in results], [False, True])
        self.assertEqual(len(catalog.entries(results)), 1)
        self.assertIn("Failed:", catalog.report(results))

    def test_read_list_skips_comments_and_empty_lines(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "modules.txt")
            with open(path, "w") as f:
                f.write("# list\n\nhttps://github.com/o/a\n  https://github.com/o/b  \n")
            self.assertEqual(catalog.read_list(path), ["https://github.com/o/a", "https://github.com/o/b"])

    def test_a_missing_list_leaves_the_data_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "data.lua")
            with open(out, "w") as f:
                f.write("old")
            self.assertEqual(catalog.write(os.path.join(tmp, "none.txt"), out), catalog.NO_LIST)
            with open(out) as f:
                self.assertEqual(f.read(), "old")


class DataFileTests(unittest.TestCase):
    def lua(self, text):
        from lupa import lua51
        runtime = lua51.LuaRuntime(unpack_returned_tuples=True)
        AE = runtime.table()
        runtime.execute("local text, AE = ... ; assert(loadstring(text))('x', AE)", text, AE)
        return AE.Catalog

    def results(self, **changes):
        sources = {"https://github.com/o/One": repo(one(**changes))}
        old = catalog.open_repository
        catalog.open_repository = lambda address, local=False: sources[address]
        try:
            return catalog.evaluate(list(sources))
        finally:
            catalog.open_repository = old

    def test_the_file_loads_and_holds_the_fields(self):
        data = self.lua(catalog.data_file(self.results(X_AllExtensions_Addon="Addon", X_AllExtensions_AddonTitle="An Addon"),
                                          "2026-11-27"))
        self.assertEqual((data.format, data.date), (1, "2026-11-27"))
        module = data.modules[1]
        self.assertEqual([module[k] for k in ("id", "folder", "name", "desc", "author", "version", "addon", "addonTitle")],
                         ["example", "AllExtensions_Example", "Example", "A note.", "Someone", "1.0.0", "Addon", "An Addon"])
        self.assertEqual(module.icon, "Interface\\Icons\\INV_Misc_Note_01")
        self.assertEqual(module.link, "https://github.com/o/One")
        self.assertEqual(len(module.integrations), 0)
        self.assertEqual(len(module.sources), 0)

    def test_an_integration_names_its_addon(self):
        files = one()
        files["AllExtensions_Example_Other/AllExtensions_Example_Other.toc"] = toc(
            X_AllExtensions_Integration="other", X_AllExtensions_Addon="Other", X_AllExtensions_AddonTitle="Other Addon",
            IconTexture=None)
        old = catalog.open_repository
        catalog.open_repository = lambda address, local=False: repo(files)
        try:
            results = catalog.evaluate(["https://github.com/o/One"])
        finally:
            catalog.open_repository = old
        integration = self.lua(catalog.data_file(results, "2026-11-27")).modules[1].integrations[1]
        self.assertEqual([integration[k] for k in ("id", "folder", "addon", "addonTitle", "link")],
                         ["other", "AllExtensions_Example_Other", "Other", "Other Addon", "https://github.com/o/One"])

    def test_a_file_icon_is_not_passed_on(self):
        files = one(IconTexture="Interface\\AddOns\\AllExtensions_Example\\icon")
        files["AllExtensions_Example/icon.tga"] = "x"
        old = catalog.open_repository
        catalog.open_repository = lambda address, local=False: repo(files)
        try:
            results = catalog.evaluate(["https://github.com/o/One"])
        finally:
            catalog.open_repository = old
        self.assertTrue(results[0].passed)
        self.assertIsNone(self.lua(catalog.data_file(results, "2026-11-27")).modules[1].icon)

    def test_text_from_a_toc_cannot_leave_its_string(self):
        evil = 'x"]]; os.exit(); --\\'
        data = self.lua(catalog.data_file(self.results(Notes=evil, Author="a\x01b"), "2026-11-27"))
        self.assertEqual(data.modules[1].desc, evil)
        self.assertEqual(data.modules[1].author, "a\x01b")

    def test_the_same_list_gives_the_same_bytes(self):
        results = self.results()
        self.assertEqual(catalog.data_file(results, "2026-11-27"), catalog.data_file(results, "2026-11-27"))

    def test_the_summary_counts_modules_and_not_integrations(self):
        files = one()
        files["AllExtensions_Example_Other/AllExtensions_Example_Other.toc"] = toc(
            X_AllExtensions_Integration="other", X_AllExtensions_Addon="Other", IconTexture=None)
        old = catalog.open_repository
        catalog.open_repository = lambda address, local=False: repo(files)
        try:
            results = catalog.evaluate(["https://github.com/o/One"])
        finally:
            catalog.open_repository = old
        with tempfile.TemporaryDirectory() as tmp:
            full, empty = os.path.join(tmp, "full.lua"), os.path.join(tmp, "empty.lua")
            with open(full, "w") as f:
                f.write(catalog.data_file(results, "2026-11-27"))
            with open(empty, "w") as f:
                f.write(catalog.data_file([], "2026-11-26"))
            self.assertEqual(catalog.data_summary(full), ("2026-11-27", 1))
            self.assertEqual(catalog.data_summary(empty), ("2026-11-26", 0))

    def test_write_makes_the_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            listing, out = os.path.join(tmp, "modules.txt"), os.path.join(tmp, "out", "data.lua")
            with open(listing, "w") as f:
                f.write("https://github.com/o/One\n")
            sources = {"https://github.com/o/One": repo(one())}
            old = catalog.open_repository
            catalog.open_repository = lambda address, local=False: sources[address]
            try:
                catalog.write(listing, out, date="2026-11-27")
            finally:
                catalog.open_repository = old
            with open(out) as f:
                self.assertEqual(self.lua(f.read()).modules[1].id, "example")


TEMPLATE = catalog.addons.template_repo()


@unittest.skipUnless(os.path.isdir(TEMPLATE), "no AllExtensions_Template folder next to this repository")
class TemplateTests(unittest.TestCase):
    def test_the_template_passes_the_check(self):
        result = catalog.check("template", catalog.FolderSource(TEMPLATE))
        self.assertEqual(result.problems, [])
        self.assertEqual([(u["kind"], u["id"], u["module"]) for u in result.units],
                         [("module", "example", "example"), ("integration", "rxp", "example")])


if __name__ == "__main__":
    unittest.main()
