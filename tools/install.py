"""Copies AllExtensions and its modules into the game's AddOns folder.

    python3 tools/install.py
    python3 tools/install.py --examples
    python3 tools/install.py --addons "/path/to/Interface/AddOns"

Makes <AddOns>/<folder> an exact copy of each addon folder: AllExtensions from this
repository, its modules and integrations from the module repositories next to this one.
Changed files are replaced and files that no longer exist here are removed there. Other
folders in AddOns are left alone, so a module from somewhere else stays. Saved settings live
in the game's WTF folder and are not touched.

Changed Lua files are picked up by /reload. A first install, a new folder, a changed TOC or a
new file needs a full restart of the game.
"""
import argparse
import os
import re
import subprocess
import sys

import addons

ADDONS = "/Applications/World of Warcraft/_forever_/Interface/AddOns"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--addons", default=ADDONS, metavar="FOLDER",
                        help="the game's AddOns folder (default: %(default)s)")
    parser.add_argument("--examples", action="store_true",
                        help="also install the example module and integration from the AllExtensions_Template folder next to this repository")
    args = parser.parse_args()
    if not os.path.isdir(args.addons):
        sys.exit("No such folder: %s" % args.addons)

    places = addons.addon_places()
    if args.examples:
        template = addons.template_repo()
        if not os.path.isdir(template):
            sys.exit("No template repository at %s. Clone AllExtensions_Template there to use --examples." % template)
        places.append(template)

    count, installed = 0, []
    for place in places:
        for name in addons.addon_folders(place):
            target = os.path.join(args.addons, name)
            done = subprocess.run(["rsync", "-a", "--delete", "--exclude", "*.bak", "--exclude", ".DS_Store",
                                   os.path.join(place, name) + "/", target + "/"])
            if done.returncode != 0:
                sys.exit("rsync failed for %s with exit code %d" % (name, done.returncode))
            count += sum(len(files) for _, _, files in os.walk(target))
            installed.append(name)

    with open(os.path.join(args.addons, "AllExtensions", "AllExtensions.toc"), encoding="utf-8-sig") as toc:
        version = re.search(r"(?m)^## Version:\s*(\S+)", toc.read())
    print("AllExtensions %s installed: %d folders, %d files in %s"
          % (version.group(1) if version else "(no version)", len(installed), count, args.addons))
    for name in installed:
        print("  " + name)


if __name__ == "__main__":
    main()
