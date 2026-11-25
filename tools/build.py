"""Tests AllExtensions and packs it for upload.

    python3 tools/build.py
    python3 tools/build.py --skip-tests

Runs the offline tests, checks every addon folder (the files its TOC lists exist, every Lua
file is listed) and writes dist/AllExtensions-<version>.zip. The version is read from the
core's TOC. The zip holds one folder per addon: AllExtensions from this repository, and each
module and integration from the module repositories next to this one. LICENSE.txt and
CHANGELOG.md go into the AllExtensions folder.

An addon folder is a folder with a TOC of its own name, at the top of this repository or of a
module repository (tools/addons.py). The folders under examples/ and tests/ are not packed.

The lines of a Lua file between "--@do-not-package@" and "--@end-do-not-package@" are packed
as empty lines (tools/addons.py). tools/install.py copies them as they are. The tests run on
the packed form: tests/run_tests.py --packed.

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

ROOT = addons.ROOT
SKIP = re.compile(r"\.(bak|orig|tmp|psd|xcf)$|(^|/)(\.|Thumbs\.db$|desktop\.ini$)", re.IGNORECASE)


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


def build(skip_tests=False):
    """Checks, tests and packs. Returns the path of the zip."""
    found = addons.addons()

    core_toc = os.path.join(ROOT, "AllExtensions", "AllExtensions.toc")
    version = re.search(r"(?m)^## Version:\s*(\S+)\s*$", read(core_toc))
    if not version:
        sys.exit("No '## Version:' line in %s" % core_toc)
    version = version.group(1)

    for name, folder in found:
        check_toc(name, folder)

    if not re.search(r"(?m)^## " + re.escape(version) + r"\s*$", read(os.path.join(ROOT, "CHANGELOG.md"))):
        sys.exit("CHANGELOG.md has no section '## %s'." % version)

    if not skip_tests:
        python = os.path.join(ROOT, ".venv", "bin", "python")
        if not os.path.isfile(python):
            python = sys.executable
        if subprocess.run([python, os.path.join(ROOT, "tests", "run_tests.py"), "--packed"]).returncode != 0:
            sys.exit("Tests failed; nothing was packed.")

    entries = []
    for name, folder in found:
        for file in files_in(folder):
            if not SKIP.search(file):
                entries.append((os.path.join(folder, file), name + "/" + file))
    entries.append((os.path.join(ROOT, "LICENSE"), "AllExtensions/LICENSE.txt"))
    entries.append((os.path.join(ROOT, "CHANGELOG.md"), "AllExtensions/CHANGELOG.md"))

    dist = os.path.join(ROOT, "dist")
    os.makedirs(dist, exist_ok=True)
    zip_path = os.path.join(dist, "AllExtensions-%s.zip" % version)
    if os.path.exists(zip_path):
        os.remove(zip_path)
    packed = [(path, entry, packed_lua(path) if entry.lower().endswith(".lua") else None) for path, entry in entries]
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path, entry, lua in packed:
            if lua is None:
                archive.write(path, entry)
            else:
                archive.writestr(zipfile.ZipInfo.from_file(path, entry), lua, zipfile.ZIP_DEFLATED, 9)

    print("AllExtensions %s: %d addon folders, %d files, %d KB"
          % (version, len(found), len(entries), round(os.path.getsize(zip_path) / 1024)))
    print(zip_path)
    return zip_path


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--skip-tests", action="store_true",
                        help="pack without running the tests (when lupa is not installed)")
    build(parser.parse_args().skip_tests)


if __name__ == "__main__":
    main()
