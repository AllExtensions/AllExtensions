"""Loads AllExtensions outside the game and walks through it.

    py -3 -m pip install lupa
    py -3 tests/run_tests.py            all scenarios
    py -3 tests/run_tests.py almanac    scenarios whose name contains "almanac"

Each scenario gets a fresh Lua 5.1 (the game's Lua version) with tests/wowstub.lua standing in
for the game, loads the addon's files in TOC order and runs one function of
tests/scenarios.lua. The stand-in is strict about widget methods and argument types, so typos
and nil arguments fail here.

It cannot check how the window looks or whether another addon's internals still match what a
module expects. That needs the game.
"""
import io
import os
import sys

from lupa import lua51

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = os.path.join(ROOT, "AllExtensions")
TESTS = os.path.join(ROOT, "tests")

# Globals the addon may read although the stand-in does not define them: optional API it tests
# for before use. Anything else that turns up undefined is reported, because it may be a typo.
OPTIONAL_GLOBALS = {
    "AllExtensionsDB", "AllExtensionsCharDB",           # saved settings, absent on a first start
    "RXP", "Questie", "QuestieLoader", "TomTom", "ShortestPathForever", "AlmanacFrame",
    "LFGBrowseFrame", "LFGBrowseSearchEntryTooltip", "C_LFGListRoles", "C_UI", "ScrollUtil",
    "issecretvalue", "GetAddOnMetadata", "IsAddOnLoaded", "GetAddOnInfo", "UnitGroupRolesAssigned",
    "GetQuestUiMapID", "LibStub", "QuestMapFrame_GetDetailQuestID",
    "GossipFrame", "QuestFrame", "QuestFrameGreetingPanel", "QuestMapFrame",  # game windows the stand-in lacks
    "RXPCData",                                                               # RestedXP's saved data
}


def read(path):
    with io.open(path, "r", encoding="utf-8") as f:
        return f.read()


def toc_files():
    files = []
    for line in read(os.path.join(ADDON, "AllExtensions.toc")).splitlines():
        line = line.strip().lstrip("﻿")
        if line and not line.startswith("#") and line.lower().endswith(".lua"):
            files.append(line)
    return files


def run(name, scenarios_source):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(read(os.path.join(TESTS, "wowstub.lua")))
    lua.execute(scenarios_source)
    g = lua.globals()
    load_file = g.WowStub.LoadFile
    files = toc_files()

    def load_addon():
        for rel in files:
            load_file(rel, read(os.path.join(ADDON, rel.replace("\\", os.sep))))

    g.LoadAddon = load_addon
    try:
        g.Scenarios[name]()
    except Exception as exc:  # a Lua error
        return 0, ["error: %s" % exc], set()
    passed, failed = g.Results.passed, [g.Results.failed[i] for i in range(1, len(g.Results.failed) + 1)]
    undefined = {str(k) for k in g.WowStub.undefined.keys()} - OPTIONAL_GLOBALS
    return passed, failed, undefined


def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    source = read(os.path.join(TESTS, "scenarios.lua"))
    probe = lua51.LuaRuntime()
    probe.execute("WowStub = {}")
    probe.execute(source)
    names = sorted(str(k) for k in probe.globals().Scenarios.keys())
    total_passed, total_failed, all_undefined = 0, 0, set()
    for name in names:
        if only and only not in name:
            continue
        passed, failed, undefined = run(name, source)
        total_passed += passed
        total_failed += len(failed)
        all_undefined |= undefined
        print("%-28s %3d passed%s" % (name, passed, "" if not failed else ", %d FAILED" % len(failed)))
        for line in failed:
            print("    " + line)
    if all_undefined:
        print("\nGlobals read that the stand-in does not have (a typo, or optional API to add to OPTIONAL_GLOBALS):")
        print("    " + ", ".join(sorted(all_undefined)))
    print("\n%d checks passed, %d failed" % (total_passed, total_failed))
    return 1 if total_failed or all_undefined else 0


if __name__ == "__main__":
    sys.exit(main())
