"""The addon folders of this repository and of its module repositories, for the other scripts.

An addon folder is a folder with a TOC of its own name: AllExtensions/AllExtensions.toc,
AllExtensions_RestedXP/AllExtensions_RestedXP.toc and so on. The core is at the top of this
repository. Each module has a repository of its own, cloned next to this one in a folder named
AllExtensions_<module>: the module's folder and the folders of its integrations are at its top.
AllExtensions_Template (the example module) and AllExtensions_Catalog (the list) are not modules.
These folders are what gets installed and packed. AllExtensions itself comes first.

A Lua file may hold lines that are installed but not packed: a demo, a test command. They
stand between a "--@do-not-package@" line and a "--@end-do-not-package@" line, the tags the
BigWigs packager uses for this. The files such lines need (the pictures of a demo) are in a
folder named "do-not-package", which tools/build.py leaves out of the zip.
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NOT_PACKED, NOT_PACKED_END = "--@do-not-package@", "--@end-do-not-package@"


def addon_folders(place):
    """The names of the addon folders in a folder, AllExtensions first."""
    names = sorted(name for name in os.listdir(place)
                   if os.path.isfile(os.path.join(place, name, name + ".toc")))
    return [n for n in names if n == "AllExtensions"] + [n for n in names if n != "AllExtensions"]


TEMPLATE, CATALOG = "AllExtensions_Template", "AllExtensions_Catalog"


def module_repos(root=ROOT):
    """The folders named AllExtensions_<module> next to this repository. The template and the
    catalog are not modules. Neither is a folder that is no clone and holds no addon folder,
    such as a folder of pictures."""
    beside = os.path.dirname(root)
    paths = [os.path.join(beside, name) for name in sorted(os.listdir(beside))
             if name.startswith("AllExtensions_") and name not in (TEMPLATE, CATALOG)]
    return [path for path in paths if path != root and os.path.isdir(path)
            and (os.path.exists(os.path.join(path, ".git")) or addon_folders(path))]


def template_repo(root=ROOT):
    """The template repository next to this one: the example module and integration. It may
    be missing. Its folders are installed only by tools/install.py --examples."""
    return os.path.join(os.path.dirname(root), TEMPLATE)


def addon_places(root=ROOT):
    """Where addon folders are taken from: this repository, then each module repository."""
    repos = module_repos(root)
    for repo in repos:
        if not addon_folders(repo):
            sys.exit("%s has no addon folder. Clone the module repository there again." % repo)
    return [root] + repos


def addons(root=ROOT):
    """Every addon folder as (name, path), the core first. The game knows a folder by its
    name, so a name may come up only once."""
    seen, found = {}, []
    for place in addon_places(root):
        for name in addon_folders(place):
            if name in seen:
                sys.exit("Two folders are named %s: in %s and in %s" % (name, seen[name], place))
            seen[name] = place
            found.append((name, os.path.join(place, name)))
    return found


def packed_lua(text, where):
    """The text of a Lua file as it is packed: the lines from a "--@do-not-package@" line to
    its "--@end-do-not-package@" line are empty. They are not taken out, so a line number in
    a player's error report is the line number in the source."""
    lines, opened = text.split("\n"), 0
    for at, line in enumerate(lines):
        tag = line.strip()
        if "do-not-package@" in line and tag not in (NOT_PACKED, NOT_PACKED_END):
            sys.exit("%s:%d: a do-not-package tag needs a line of its own." % (where, at + 1))
        if tag == NOT_PACKED and opened:
            sys.exit("%s:%d: '%s' again, before line %d is closed." % (where, at + 1, NOT_PACKED, opened))
        if tag == NOT_PACKED_END and not opened:
            sys.exit("%s:%d: '%s' without '%s' before it." % (where, at + 1, NOT_PACKED_END, NOT_PACKED))
        if tag == NOT_PACKED:
            opened = at + 1
        if opened:
            lines[at] = "\r" if line.endswith("\r") else ""
        if tag == NOT_PACKED_END:
            opened = 0
    if opened:
        sys.exit("%s:%d: '%s' is never closed." % (where, opened, NOT_PACKED))
    return "\n".join(lines)
