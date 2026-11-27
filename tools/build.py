"""Tests AllExtensions and packs it for upload.

    python3 tools/build.py
    python3 tools/build.py --skip-tests

Runs the offline tests, checks every addon folder (the files its TOC lists exist, every Lua
file is listed) and writes one zip per repository into dist/. AllExtensions-<version>.zip
holds the core, the AllExtensions folder of this repository. Each module repository next to
this one gets AllExtensions_<module>-<version>.zip, with the module's folder and the folders
of its integrations.

Each repository has a version of its own. It is read from the TOC of the folder the
repository is named after, and every TOC of the repository has to name the same version.
LICENSE.txt and CHANGELOG.md go into that folder. A module repository gets its CHANGELOG.md
at its first release (tools/release.py); until then its zip has none.

An addon folder is a folder with a TOC of its own name, at the top of this repository or of a
module repository (tools/addons.py). The template and catalog repositories and the folders under tests/ are not packed.

The lines of a Lua file between "--@do-not-package@" and "--@end-do-not-package@" are packed
as empty lines (tools/addons.py). tools/install.py copies them as they are. The tests run on
the packed form: tests/run_tests.py --packed. A folder named "do-not-package" inside an addon
folder holds the files of such lines (the pictures of a demo): it is installed and not packed.

The tests run with .venv/bin/python when this repository has a .venv folder, and with the
Python that runs this script when it has none. They need lupa.
"""
import argparse
import os
import re
import subprocess
import sys
import zipfile

import addons
import catalog

ROOT = addons.ROOT
SKIP = re.compile(r"\.(bak|orig|tmp|psd|xcf)$|(^|/)(\.|Thumbs\.db$|desktop\.ini$|do-not-package/)", re.IGNORECASE)


def read(path):
    with open(path, encoding="utf-8-sig") as f:
        return f.read()


def packed_lua(path):
    """The bytes of a Lua file for the zip. Nothing but its do-not-package lines changes."""
    with open(path, encoding="utf-8", newline="") as f:
        return addons.packed_lua(f.read(), path).encode("utf-8")


def files_in(folder):
    """Every file under a folder, as a path from that folder with forward slashes, sorted."""
    found = []
    for here, folders, files in os.walk(folder):
        folders.sort()
        for name in sorted(files):
            found.append(os.path.relpath(os.path.join(here, name), folder).replace(os.sep, "/"))
    return found


def packed_files(folder):
    """The files of an addon folder that go into its zip."""
    return [file for file in files_in(folder) if not SKIP.search(file)]


def check_toc(name, folder):
    lines = [line.strip() for line in read(os.path.join(folder, name + ".toc")).splitlines()]
    # A TOC writes its paths with backslashes.
    listed = [line.replace("\\", "/") for line in lines if line and not line.startswith("#")]

    # Every file the TOC lists must be there: a missing one only shows in game as a silent gap.
    missing = [file for file in listed if not os.path.isfile(os.path.join(folder, file))]
    if missing:
        sys.exit("The TOC of %s lists files that do not exist: %s" % (name, ", ".join(missing)))

    # ...and every Lua file in the folder should be listed, or it never loads.
    known = set(file.lower() for file in listed)
    unlisted = [file for file in files_in(folder) if file.lower().endswith(".lua") and file.lower() not in known]
    if unlisted:
        sys.exit("Lua files the TOC of %s does not list: %s" % (name, ", ".join(unlisted)))

    # A module is loaded by the core, never by the game itself.
    if name != "AllExtensions" and not any(re.fullmatch(r"## LoadOnDemand:\s*1", line) for line in lines):
        sys.exit("The TOC of %s needs '## LoadOnDemand: 1'." % name)


def main_folder(repo):
    """The addon folder a repository is named after: AllExtensions in this repository,
    AllExtensions_<module> in a module repository. Its TOC holds the repository's version and
    its CurseForge project."""
    name = "AllExtensions" if repo == ROOT else os.path.basename(repo)
    if not os.path.isfile(os.path.join(repo, name, name + ".toc")):
        sys.exit("%s has no addon folder named %s." % (repo, name))
    return name


def toc_version(toc_path):
    version = re.search(r"(?m)^## Version:\s*(\S+)\s*$", read(toc_path))
    if not version:
        sys.exit("No '## Version:' line in %s" % toc_path)
    return version.group(1)


def build(repo=ROOT, skip_tests=False):
    """Checks, tests and packs one repository: this one, or a module repository. Returns the
    path of its zip. The tests always cover the core and every module."""
    main = main_folder(repo)
    found = [(name, os.path.join(repo, name)) for name in addons.addon_folders(repo)]

    version = toc_version(os.path.join(repo, main, main + ".toc"))
    for name, folder in found:
        check_toc(name, folder)
        other = toc_version(os.path.join(folder, name + ".toc"))
        if other != version:
            sys.exit("The TOC of %s has version %s, the TOC of %s has %s." % (name, other, main, version))

    changelog = os.path.join(repo, "CHANGELOG.md")
    # A module repository that was never released has no CHANGELOG.md yet.
    has_changelog = repo == ROOT or os.path.isfile(changelog)
    if has_changelog and not re.search(r"(?m)^## " + re.escape(version) + r"\s*$", read(changelog)):
        sys.exit("CHANGELOG.md of %s has no section '## %s'." % (main, version))

    if not skip_tests:
        python = os.path.join(ROOT, ".venv", "bin", "python")
        if not os.path.isfile(python):
            python = sys.executable
        if subprocess.run([python, os.path.join(ROOT, "tests", "run_tests.py"), "--packed"]).returncode != 0:
            sys.exit("Tests failed; nothing was packed.")

    entries = []
    for name, folder in found:
        for file in packed_files(folder):
            entries.append((os.path.join(folder, file), name + "/" + file))
    entries.append((os.path.join(repo, "LICENSE"), main + "/LICENSE.txt"))
    if has_changelog:
        entries.append((changelog, main + "/CHANGELOG.md"))

    dist = os.path.join(ROOT, "dist")
    os.makedirs(dist, exist_ok=True)
    zip_path = os.path.join(dist, "%s-%s.zip" % (main, version))
    if os.path.exists(zip_path):
        os.remove(zip_path)
    packed = [(path, entry, packed_lua(path) if entry.lower().endswith(".lua") else None) for path, entry in entries]
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path, entry, lua in packed:
            if lua is None:
                archive.write(path, entry)
            else:
                archive.writestr(zipfile.ZipInfo.from_file(path, entry), lua, zipfile.ZIP_DEFLATED, 9)

    print("%s %s: %d addon folder(s), %d files, %d KB"
          % (main, version, len(found), len(entries), round(os.path.getsize(zip_path) / 1024)))
    if repo == ROOT:
        print("Catalog data: %s, %d module(s)" % catalog.data_summary(os.path.join(ROOT, "AllExtensions", "Core", "CatalogData.lua")))
    print(zip_path)
    return zip_path


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--skip-tests", action="store_true",
                        help="pack without running the tests (when lupa is not installed)")
    skip_tests = parser.parse_args().skip_tests
    # One run of the tests covers every repository.
    for at, repo in enumerate(addons.addon_places()):
        build(repo, skip_tests or at > 0)


if __name__ == "__main__":
    main()
