# AllExtensions

Extensions for RestedXP Guides and Almanac, plus quality-of-life helpers, in one window.
For World of Warcraft: Forever (interface 16001).

AllExtensions loads modules and shows their options in one window. It includes modules for
RestedXP Guides, Almanac, and Quality of Life. Each module and integration has its own addon
folder.

A module that extends an addon runs only if that addon is loaded. Modules, integrations and
features turn on and off without a reload. AllExtensions stays quiet in chat.

## Modules

| Module | Needs | What it adds |
| --- | --- | --- |
| **RestedXP** | RestedXP Guides | Track step quests, see Missing quests and Quests not needed, mark quests needed later and hide lower-level quest icons. |
| **Almanac** | Almanac | Alt-click or Ctrl-click a quest to route to its pickup, turn-in or objective location when known. |
| **Quality of Life** | No other addon | See loot competition in the Group Finder, keep gamepad input off at startup and plan turn-in routes with the Shortest Path Forever integration. |

RestedXP has two integrations, each with its own section on the module's page:

- **Questie.** Marks on Questie's map and minimap icons and in their tooltips, and the
  filter for lower-level quest icons.
- **Almanac.** With **Quest chains in Almanac**, middle-click a quest row in a guide panel to
  open its chain. **Quest chain on middle-click** in the Questie integration adds the same
  action to Questie quest icons. **Marks in Almanac** adds marks to lists and tooltips.

Quest chains, levels and locations come from Questie. For routes, AllExtensions tries
Shortest Path Forever, then TomTom, then the game's map pin. The Almanac module uses the
same routes. Almanac gives destinations by zone name. If AllExtensions cannot match a zone to
a game map, the route needs Shortest Path Forever.

Quality of Life has an integration for Shortest Path Forever with its own section and
switch. Click **Plan** to route from where you stand to quests ready to turn in. Questie
provides turn-in locations, and Shortest Path Forever starts the route.

## Settings

Change the window size, show or hide the minimap button, or hide modules marked
Not installed or Not loaded.

## Opening the window

- Type `/ae` or click the minimap button.
- Set a key under Key Bindings > AllExtensions, or use the minimap's addon list if your client has one.

## Commands

Use `/ae` for the commands below. `/allext` and `/allextensions` work too.

| Command | What it does |
| --- | --- |
| `/ae` | Opens or closes the window. |
| `/ae rxp`, `/ae almanac`, `/ae qol` | Open the RestedXP, Almanac or Quality of Life module. |
| `/ae settings` | Opens Settings. |
| `/ae minimap` | Shows or hides the minimap button. Add `on` or `show` to show it, or `off` or `hide` to hide it. |
| `/ae reset` | Centers the window at normal size. |
| `/ae rxp focus` | Switches between step quests and all quests. Add `on`, `only` or `steps` for step quests, or `off` or `all` for all quests. |
| `/ae rxp reset` | Runs Reset quest choices. This clears which quests you chose to track, untrack or keep. `forget` works in place of `reset`. |
| `/ae qol turnins` | Plans a turn-in route while the Shortest Path Forever integration is running. `turnin` and `handins` work in place of `turnins`. |

Case and punctuation don't matter. `/ae rxp focus`, `/ae rxpfocus` and `/ae RXP-Focus`
all work. You can use full module names, as in `/ae quality of life`. `/ae options` and
`/ae config` also open Settings.

While RestedXP is running, `/ae focus` also switches tracking modes. Use `/ae rxp reset`
for quest choices and `/ae reset` for the window.

If AllExtensions doesn't recognize a command, it opens the window. If you named a
module that's shown, it opens that module. For example, `/ae rxp focus` opens RestedXP
if RestedXP Guides is missing and the module is shown.

These RXPQuestFocus shortcuts still work while the RestedXP module is running.

| Shortcut | Same as |
| --- | --- |
| `/rxpfocus` | `/ae rxp focus` |
| `/rxpfocus all` | `/ae rxp focus all` |
| `/rxpfocus reset` | `/ae rxp reset` |

## Installing

Copy `AllExtensions` and any module or integration folders you want into `Interface\AddOns`.
Restart the game so it finds the new folders. `AllExtensions` is the core. Each folder whose
name starts with `AllExtensions_` is a module or an integration.

AllExtensions replaces RXPQuestFocus, AlmanacRoute, GroupFinderLoot and NoGamePad.
RXPQuestFocus and AlmanacRoute block their matching modules. GroupFinderLoot and NoGamePad
block their matching features in Quality of Life. Disable the standalone addon and reload.

### Modules from other authors

A module from another author is an addon folder too. Copy it into `Interface\AddOns` and
restart the game. A module with a new ID gets its own tab when shown. An integration appears
on its module's page while the module runs.

Two folders can offer the same module: the original and a fork. Only one of them runs.
AllExtensions keeps your source while that folder is available in **Source**. To switch,
choose another folder on the module's card. Reload if the window asks. A fork can use the
settings it shares with the previous source.

## Working on it

```
AllExtensions/                    the core: finds and loads modules, keeps saved settings, draws the window
  Core/                           modules and integrations, features and settings, shared jobs, commands
  UI/                             the window: theme, widgets, pages, tabs, minimap button
  Assets/                         textures, generated by tools/make_assets.py
  Libs/                           LibStub, CallbackHandler-1.0, LibDataBroker-1.1
examples/                         an example module and integration for authors
tests/                            offline tests and a preview renderer; addons/ holds modules for the tests
tools/                            asset generator, build, install and release scripts
docs/                             the module contract, the writing rules, the CurseForge description and logo
dist/                             build output (zips, preview pictures)
legacy/                           the standalone addons this grew out of, as they were (two of them,
                                  TitanGoldRate and RXPTooltipGuard, were not carried over); local only, not in git
```

Each module has its own Git repository. AllExtensions has no `modules` folder or submodules.
Clone AllExtensions and the module repositories in the same parent folder, each in a folder
with the repository's name:

    git clone https://github.com/AllExtensions/AllExtensions
    git clone https://github.com/AllExtensions/AllExtensions_RestedXP
    git clone https://github.com/AllExtensions/AllExtensions_Almanac
    git clone https://github.com/AllExtensions/AllExtensions_QoL
    git clone https://github.com/AllExtensions/AllExtensions_ItemTree

| Repository | What it holds |
| --- | --- |
| `AllExtensions_RestedXP` | the RestedXP module and its integrations for Questie and Almanac |
| `AllExtensions_Almanac` | the Almanac module |
| `AllExtensions_QoL` | the Quality of Life module and its integration for Shortest Path Forever |
| `AllExtensions_ItemTree` | the ItemTree module |

The tests and the install and build scripts use addon folders at the root of AllExtensions
and at the root of every folder named `AllExtensions_<module>` next to it. Each addon folder
needs a TOC file with the same name as the folder.

To change a module, commit and push the change in its repository. No commit in AllExtensions
is needed.

The tools are Python scripts for macOS. The tests need `lupa`; the preview also needs
`pillow`. Install both packages in a virtual environment in the repository:

    python3 -m venv .venv
    .venv/bin/pip install lupa pillow

Git ignores the `.venv` folder.

**Tests.** `.venv/bin/python tests/run_tests.py` loads the core and the modules in Lua 5.1
against `tests/wowstub.lua`, a strict stand-in for the game's API, and runs the scenarios in
`tests/scenarios.lua`. It catches typos, nil arguments and broken logic. It cannot tell whether
another addon's internals still look the way a module expects; that needs the game.

**Preview.** `.venv/bin/python tests/render.py` draws every tab to a PNG in `dist/preview/`
from the stand-in's layout, to check spacing and overflow without starting the game. It is not
a screenshot: game icons are placeholder squares and the font differs.

**Textures.** `python3 tools/make_assets.py` writes all files in `Assets/`.

**Build.** `python3 tools/build.py` runs the tests once and writes one zip per repository into `dist/`. The core zip is `AllExtensions-<version>.zip`. Each module zip is `AllExtensions_<module>-<version>.zip`. The version comes from the TOC of the addon folder with the same name as the repository. All addon folders at the top of that repository must have the same version in their TOCs. The tests run with `.venv/bin/python` when that file exists in the core repository. Otherwise, they run with the Python that runs the build script.

Lua lines between a `--@do-not-package@` line and a `--@end-do-not-package@` line are for
development only: a demo, a test command. Each zip has empty lines in their place, and the
build runs the tests without them (`tests/run_tests.py --packed`). `tools/install.py` copies
them as they are.

**Install.** `python3 tools/install.py` copies every addon folder into the game's AddOns
folder. The default is `/Applications/World of Warcraft/_forever_/Interface/AddOns`.
Use `--addons <path>` for another AddOns folder. `--examples` also installs the example module
and integration.

### Branches and pull requests

- Work lands on `develop`. Open pull requests against `develop`.
- `main` holds released code only. Only `tools/release.py` moves it, by fast-forward.
- Each release has an annotated tag `v<version>`, such as `v1.1.0` or `v1.2.0-beta.1`.
- If a fix for the released version can't wait for `develop`, branch `hotfix/<version>` from `main`, commit the fix there and run the release from that branch. Hotfixes must be full releases. After the upload and push, the script merges `main` into `develop` and handles conflicts in the TOC version line and `CHANGELOG.md`. If other conflicts remain, resolve them, commit and push `develop`. The release is already uploaded and tagged.

### Releasing

Run `python3 tools/release.py <x.y.z>` from `develop` or `hotfix/<version>` to release the core. To release one module, run `python3 tools/release.py <x.y.z> --module <name>` from the core repository with the module repository on `main`. Each repository has its own version, `CHANGELOG.md`, `v<version>` tags and CurseForge project. You can also pass `major`, `minor` or `patch` to raise the last full release version.

On each run, the Git checks cover only the repository you release. The script checks the branch, working tree, and tags. It checks whether the current branch or `main` is behind `origin`.

1. If `CHANGELOG.md` has no `## <version>` section, the script writes a draft from that repository's commit subjects and stops. It creates the file if the module has none. Rewrite the section for players using `docs/WRITING.md` and delete the draft line and any other HTML comments in the section.
2. Run the command again. The script reads the CurseForge game versions with your API token and sets `## Version:` in every addon TOC for that release. It tests the core and all modules, then packs only the repository you release. It then shows a summary and asks for confirmation.
3. Once confirmed, the script commits any TOC and changelog changes as `[🌱] release: <version>`. It fast-forwards `main` for a full core release and tags the release `v<version>`. It uploads the zip and the changelog section to that repository's CurseForge project. It pushes the release branch and tag together with `main` for a full release.

The draft for a full release covers commits since the last full release. For a beta or alpha, it covers commits since the last release of any kind. With no earlier tag of that kind, it starts at the first commit. It leaves `docs`, `tests`, `tools`, `repo`, `release` and `ci` commits out of the notes.

The game version comes from `## Interface:` in the TOC (`16001` means WoW Forever `1.60.1`). Versions ending in `-beta.N` or `-alpha.N` are uploaded as beta or alpha. The core tags these versions on `develop`. A module tags every release on `main`.

If the upload or release push fails, fix the cause and run the same command again. The script resumes from the local tag and skips the upload if it already recorded it.

- `--module <name>` takes a module ID (`rxp`, `almanac`, `qol`, or `itemtree`) or a repository folder name such as `AllExtensions_RestedXP`.
- `--dry-run` checks and builds, then restores the TOCs it changed and stops before confirmation. It skips the commit, tag, upload and push. If the changelog section is missing, it prints the draft and stops before building.
- `--yes` skips confirmation.
- `--github-release` also creates a GitHub release with the zip. This option works only for the core.
- `--game-version 1.60.1` picks the CurseForge game version by hand.

**Setup.** Add `## X-Curse-Project-ID: <id>` to the core's TOC. In each module repository, add that project's ID to the TOC of the module's own folder, such as `AllExtensions_RestedXP/AllExtensions_RestedXP.toc`. The ID is under About Project on the CurseForge page.

In the module's TOC, use `## X-Curse-Required: <slugs>` for AllExtensions and any addon the module extends. Use `## X-Curse-Optional: <slugs>` for the addons its integrations connect. A slug is the last part of a project's address on CurseForge. Separate slugs with commas. CurseForge lists these projects on the file as required and optional dependencies. The script needs at least one required slug to upload a module.

Use one CurseForge API token for all projects. Add `CF_API_TOKEN=<token>` as a line in `.env` in the core repository's top folder. `.gitignore` lists `.env`, so git ignores it. [Create a CurseForge API token](https://authors.curseforge.com/#/settings/api-tokens).

Set the project description, logo and summary by hand on CurseForge. The script uploads files only. Each repository has its own `docs/curseforge-description.md`. For the core, `tools/make_assets.py` writes the 400x400 logo to `docs/curseforge-logo.png`. Run `.venv/bin/python tools/make_module_logos.py` to add a round badge to the core logo and write the result to the same path in each module repository. Use the first sentence of `docs/curseforge-description.md` as a module's summary and "A core addon for World of Warcraft: Forever that runs modules to extend or connect addons" as the core's summary.

### Writing a module

A module is an addon folder of its own. It declares features and settings. AllExtensions keeps
their state, draws them in the window and decides when the module's code runs.
`docs/MODULES.md` is the contract, and `examples/` has a module and an integration to copy.

1. Copy `examples/AllExtensions_Example`. Rename the folder and its TOC file, and set your own
   id in `## X-AllExtensions-Module:`.
2. Declare what it does:

   ```lua
   local ADDON = ...
   local M = AllExtensions:Module(ADDON)

   M:Feature({
       id = "level-note",
       label = "Show a level note",
       desc = "Shows a note when you gain a level.",
       start = function(f)
           f:Event("PLAYER_LEVEL_UP", function(event, level)
               -- runs only while the feature is on
           end)
       end,
   })
   ```

3. Hook the other addon from outside, through the handle `f`. Check that what you hook exists
   and leave quietly when it doesn't.
4. Add a scenario to `tests/scenarios.lua`.

To fork a module, copy its folder. Rename the folder and its TOC file, and keep
`X-AllExtensions-Module`. Players switch to your folder under **Source** on the module's card.

## Credits

- The look of the window follows OneForAll by Smoergi: a dark plate, bronze lines,
  browser-style tabs. No code or artwork was taken from it (OneForAll is GPL-3.0-or-later);
  the textures here are generated by `tools/make_assets.py`.
- The Group Finder loot rules (who competes for which armor and stats) are modeled on
  BetterGroupFinder by Ibona93.
- Libraries: LibStub, CallbackHandler-1.0 (Ace3 Development Team), LibDataBroker-1.1 (tekkub).

AllExtensions is not affiliated with RestedXP Guides, Almanac, Questie or Shortest Path Forever. It only hooks them from outside and changes none of their files.

## License

MIT, see `LICENSE`. The libraries in `Libs/` keep their own terms.
