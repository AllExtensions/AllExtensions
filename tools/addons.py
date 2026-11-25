"""The addon folders of this repository and of its module repositories, for the other scripts.

An addon folder is a folder with a TOC of its own name: AllExtensions/AllExtensions.toc,
AllExtensions_RestedXP/AllExtensions_RestedXP.toc and so on. The core is at the top of this
repository. Each module has a repository of its own, cloned next to this one in a folder named
AllExtensions_<module>: the module's folder and the folders of its integrations are at its top.
These folders are what gets installed and packed. AllExtensions itself comes first.
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def addon_folders(place):
    """The names of the addon folders in a folder, AllExtensions first."""
    names = sorted(name for name in os.listdir(place)
                   if os.path.isfile(os.path.join(place, name, name + ".toc")))
    return [n for n in names if n == "AllExtensions"] + [n for n in names if n != "AllExtensions"]


def module_repos(root=ROOT):
    """The folders named AllExtensions_<module> next to this repository."""
    beside = os.path.dirname(root)
    return [os.path.join(beside, name) for name in sorted(os.listdir(beside))
            if name.startswith("AllExtensions_") and os.path.join(beside, name) != root
            and os.path.isdir(os.path.join(beside, name))]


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
