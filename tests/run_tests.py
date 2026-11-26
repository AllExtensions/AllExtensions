"""Loads AllExtensions and its modules outside the game and walks through them.

    python3 -m venv .venv
    .venv/bin/pip install lupa
    .venv/bin/python tests/run_tests.py            all scenarios
    .venv/bin/python tests/run_tests.py almanac    scenarios whose name contains "almanac"
    .venv/bin/python tests/run_tests.py --packed   the Lua files as tools/build.py packs them

With --packed the Lua files and the scenarios are read without the lines between
"--@do-not-package@" and "--@end-do-not-package@" (tools/addons.py). A scenario that tests
such lines stands between the same tags.

Each scenario gets a fresh Lua 5.1 (the game's Lua version) with tests/wowstub.lua standing in
for the game. The stand-in knows every addon folder of this repository and of the module
repositories: the clones next to this repository, in folders named AllExtensions_<module>.
AllExtensions and its modules are "installed",
the template repository next to this one (AllExtensions_Template) and the folders under
tests/addons/ only when a scenario installs them. Folders are
loaded from their own TOC, in TOC order, when the game would load them: AllExtensions at
login, a module when AllExtensions asks for it. The
stand-in is strict about widget methods and argument types, so typos and nil arguments fail
here. It also writes down every hook, timer and event a module sets up directly instead of
through its feature's handle, and the run fails on those: the core could not cut them when
the feature is turned off.

It cannot check how the window looks or whether another addon's internals still match what a
module expects. That needs the game.
"""
import argparse
import io
import os
import sys

from lupa import lua51

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TESTS = os.path.join(ROOT, "tests")
sys.path.insert(0, os.path.join(ROOT, "tools"))
from addons import module_repos, packed_lua, template_repo  # noqa: E402

BESIDE = os.path.dirname(ROOT)
MODULE_REPOS = module_repos(ROOT)
TEMPLATE = template_repo(ROOT)
# Where addon folders are, and whether they count as installed without a scenario saying so:
# this repository, each module repository next to it, the template and the test modules.
PLACES = ([(ROOT, True)]
          + [(repo, True) for repo in MODULE_REPOS]
          + [(TEMPLATE, False), (os.path.join(TESTS, "addons"), False)])

# Globals the addons may read although the stand-in does not define them: optional API they
# test for before use. Anything else that turns up undefined is reported, because it may be a typo.
OPTIONAL_GLOBALS = {
    "AllExtensionsDB", "AllExtensionsCharDB",           # saved settings, absent on a first start
    "RXP", "Questie", "QuestieLoader", "TomTom", "ShortestPathForever", "ShortestPathForeverDB", "AlmanacFrame",
    "LFGBrowseFrame", "LFGBrowseSearchEntryTooltip", "C_LFGListRoles", "C_UI", "ScrollUtil",
    "issecretvalue", "GetAddOnMetadata", "IsAddOnLoaded", "GetAddOnInfo", "UnitGroupRolesAssigned",
    "GetQuestUiMapID", "LibStub", "QuestMapFrame_GetDetailQuestID",
    "GossipFrame", "QuestFrame", "QuestFrameGreetingPanel", "QuestMapFrame",  # game windows the stand-in lacks
    "RXPCData",                                                               # RestedXP's saved data
    "UiMapPoint", "C_SuperTrack", "GetItemInfo",                              # the game's map pin, item names
    "WorldMapFrame", "GetQuestID", "QuestFrameDetailPanel",
}


def read(path):
    with io.open(path, "r", encoding="utf-8") as f:
        return f.read()


def read_lua(path, packed):
    text = read(path)
    return packed_lua(text, path) if packed else text


def read_toc(folder, name):
    """The TOC's fields and the Lua files it lists."""
    meta, files = {}, []
    for line in read(os.path.join(folder, name + ".toc")).splitlines():
        line = line.strip().lstrip("﻿")
        if line.startswith("##"):
            key, sep, value = line[2:].partition(":")
            if sep:
                meta[key.strip()] = value.strip()
        elif line and not line.startswith("#") and line.lower().endswith(".lua"):
            files.append(line)
    return meta, files


def find_addons():
    """name -> (folder, installed, TOC fields, files)"""
    found = {}
    for place, installed in PLACES:
        if not os.path.isdir(place):
            continue
        here = 0
        for name in sorted(os.listdir(place)):
            folder = os.path.join(place, name)
            if os.path.isfile(os.path.join(folder, name + ".toc")):
                meta, files = read_toc(folder, name)
                found[name] = (folder, installed, meta, files)
                here += 1
        if not here and (place in MODULE_REPOS or place == TEMPLATE):
            sys.exit("%s has no addon folder. Clone the repository there again." % place)
    return found


ADDONS = find_addons()


def prepare(lua, packed=False):
    """Tells the stand-in which folders exist and how to load one."""
    lua.execute(read(os.path.join(TESTS, "wowstub.lua")))
    stub = lua.globals().WowStub
    for name, (folder, installed, meta, files) in ADDONS.items():
        deps = [d.strip() for d in (meta.get("Dependencies") or meta.get("RequiredDeps") or "").split(",") if d.strip()]
        stub.folders[name] = lua.table_from({
            "meta": lua.table_from(meta),
            "deps": lua.table_from(deps),
            "lod": meta.get("LoadOnDemand") == "1",
            "installed": installed,
        })

    def loader(name):
        folder, _, _, files = ADDONS[name]
        for rel in files:
            stub.LoadFile(name, rel, read_lua(os.path.join(folder, rel.replace("\\", os.sep)), packed))

    stub.loader = loader
    return stub


def run(name, scenarios_source, packed=False):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    stub = prepare(lua, packed)
    lua.execute(scenarios_source)
    g = lua.globals()
    try:
        g.Scenarios[name]()
    except Exception as exc:  # a Lua error
        return 0, ["error: %s" % exc], set(), set()
    passed, failed = g.Results.passed, [g.Results.failed[i] for i in range(1, len(g.Results.failed) + 1)]
    undefined = {str(k) for k in stub.undefined.keys()} - OPTIONAL_GLOBALS
    return passed, failed, undefined, {str(k) for k in stub.bypassed.keys()}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("only", nargs="?", default="", help="run only the scenarios whose name contains this")
    parser.add_argument("--packed", action="store_true",
                        help="read the Lua files and the scenarios without their do-not-package lines")
    args = parser.parse_args()
    only = args.only
    if not MODULE_REPOS:
        print("No module repository in %s (folders named AllExtensions_<module>): the scenarios of the modules will fail.\n" % BESIDE)
    if not os.path.isdir(TEMPLATE):
        print("No template repository at %s (AllExtensions_Template): the example module scenario will fail.\n" % TEMPLATE)
    if args.packed:
        print("Packed: the Lua files without their do-not-package lines.\n")
    source = read_lua(os.path.join(TESTS, "scenarios.lua"), args.packed)
    probe = lua51.LuaRuntime()
    probe.execute("WowStub = {}")
    probe.execute(source)
    names = sorted(str(k) for k in probe.globals().Scenarios.keys())
    total_passed, total_failed, all_undefined, all_bypassed = 0, 0, set(), set()
    for name in names:
        if only and only not in name:
            continue
        passed, failed, undefined, bypassed = run(name, source, args.packed)
        total_passed += passed
        total_failed += len(failed)
        all_undefined |= undefined
        all_bypassed |= bypassed
        print("%-28s %3d passed%s" % (name, passed, "" if not failed else ", %d FAILED" % len(failed)))
        for line in failed:
            print("    " + line)
    if all_undefined:
        print("\nGlobals read that the stand-in does not have (a typo, or optional API to add to OPTIONAL_GLOBALS):")
        print("    " + ", ".join(sorted(all_undefined)))
    if all_bypassed:
        print("\nCalled directly by a module or an integration. The core cannot cut these when a feature is")
        print("turned off: use the feature's handle (f:Hook, f:HookScript, f:After, f:Ticker, f:Event).")
        for line in sorted(all_bypassed):
            print("    " + line)
    print("\n%d checks passed, %d failed" % (total_passed, total_failed))
    return 1 if total_failed or all_undefined or all_bypassed else 0


if __name__ == "__main__":
    sys.exit(main())
