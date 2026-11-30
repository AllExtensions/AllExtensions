# AllExtensions

You already use addons, and you know which ones you like. Sometimes you wish two of them worked together. Or you want a small feature that one of your favorite addons doesn't have.

Meet AllExtensions, a core addon for World of Warcraft: Forever that lets you install modules. Each module is a separate piece of code. It can add a feature to another addon, connect two addons, or add a feature to the game itself.

- **Choose your modules.** Install only the modules you want. Each module has its own addon folder and page in the window.
- **Choose what runs.** Use **Enable module** to turn a whole module on or off. You can also turn integrations and individual feature switches on or off without a reload.
- **Adjust your settings.** Choose options and set numbers on the module's page. Some choices apply to your account and others to one character.
- **Write your own.** You can write a module or an integration. Both examples are in the [module template](https://github.com/AllExtensions/AllExtensions_Template).
- **Fork a module.** Choose your fork under **Source** on the module's card. A fork can use the settings it shares with the previous source.

## How it works

The core provides one window, a minimap button, switches, and commands for all modules. Each module declares its features and settings. The core draws their controls and saves your choices. A module that extends another addon waits until that addon is loaded. All gameplay features come from modules you install separately.

An integration connects a module to one more addon. Each integration has its own addon folder and its own section and switch on the module's page.

## Opening the window

Type `/ae` or click the minimap button. You can also set a key under Key Bindings > AllExtensions or use the minimap's addon list if your client has one.

Each module's card shows its description and status. For an addon the module extends, Loaded means the addon runs in this session. Not loaded means it is installed but isn't running. Not installed means the game can't find it.

If the card shows USEFUL COMMANDS, click the caption to open or fold the list. Click Create macro beside a command to save it in your macros. Once you have a macro containing only that command, click Macro, then click an action bar slot to place it. If a switch or button has a command, its row's tooltip shows it.

The card lists integrations under INTEGRATIONS and shared jobs under USES. A shared job lets a module ask the core for a route or for quest data. For routes, the core tries Shortest Path Forever, then TomTom, then the game's map pin. The same module can use any of the three. For quest chains, levels, and locations, the core asks Questie.

Browse modules opens a separate window where you can search your installed modules and the catalog. AllExtensions includes a dated copy of the catalog. When the copy has entries, the window shows its date and lists the catalog modules you haven't installed. For a module you haven't installed, copy the link to its page, install the module, and restart the game.

Open Settings at the bottom of the sidebar. Use it to change the size of both windows, show or hide the minimap button, or hide modules marked "Addon missing" or "Not loaded" from the sidebar. Reset centers both windows at 100% or your screen's limit, whichever is lower.

<details>
<summary>Commands</summary>

| Command | What it does |
| --- | --- |
| `/ae` | Opens or closes the window. `/allext` and `/allextensions` work too. |
| `/ae <module>` | Opens a module by ID or name. Use `/ae rxp`, `/ae almanac`, `/ae qol`, or `/ae itemtree`. Full names work too, as in `/ae quality of life`. |
| `/ae settings` | Opens Settings. `/ae options` and `/ae config` do the same. |
| `/ae minimap` | Shows or hides the minimap button. Add `on` or `show` to show it, or `off` or `hide` to hide it. |
| `/ae reset` | Centers both windows at 100% or your screen's limit, whichever is lower. |

Case and punctuation don't matter. A module's commands work while the module runs. You can leave out the module name if the command name is free. The core's own commands take priority.

If AllExtensions doesn't recognize a command, it opens the window. If you named a module with a visible sidebar entry, it opens that module's page. Any USEFUL COMMANDS list on that page opens for that visit.

</details>

## Installing

`AllExtensions` is the core. Its download holds only that folder. Each module's download holds the module's folder and any integration folders. You can also get the same folders from their repositories. Copy `AllExtensions` and any module or integration folders you want into `Interface\AddOns`. Restart the game so it finds the new folders.

### Modules from other authors

Install a module from another author the same way. A module with a new ID gets its own sidebar entry when shown. An integration appears on its module's page while the module runs.

If two folders offer the same module, only one runs. Choose the folder under **Source** on the module's card. Reload if the window asks. AllExtensions keeps your choice while that folder is available. A fork can use the settings it shares with the previous source.

The [module author guide](docs/MODULES.md) describes what the core expects from a module. You can copy a module and an integration from the [module template](https://github.com/AllExtensions/AllExtensions_Template).

## Modules by the author of AllExtensions

Each module has its own download. Install the folders you want. Each repository has a README with the module's features, settings, and commands.

| Module | Extends | What it does |
| --- | --- | --- |
| [RestedXP](https://github.com/AllExtensions/AllExtensions_RestedXP) | RestedXP Guides | Updates your quest tracker for the current steps and shows which quests the guide needs. |
| [Almanac](https://github.com/AllExtensions/AllExtensions_Almanac) | Almanac | Routes to a quest in Almanac's list when you hold the selected key and click the quest. |
| [Quality of Life](https://github.com/AllExtensions/AllExtensions_QoL) | No other addon | Adds small helpers for everyday play. |
| [ItemTree](https://github.com/AllExtensions/AllExtensions_ItemTree) | ItemTree | Adds sale prices and profit to recipe card tooltips in ItemTree's Professions tab. |

RestedXP has integrations for Questie and Almanac. Quality of Life has an integration for Shortest Path Forever.

## Working on it

```
AllExtensions/                    the core: finds and loads modules, keeps saved settings, draws the window
  Core/                           modules and integrations, features and settings, shared jobs, commands
  UI/                             the window: theme, widgets, pages, sidebar, Browse modules, minimap button
  Assets/                         textures, generated by tools/make_assets.py
  Libs/                           LibStub, CallbackHandler-1.0, LibDataBroker-1.1
tests/                            offline tests and a preview renderer; addons/ holds modules for the tests
tools/                            asset generator, build, install and release scripts
docs/                             the module contract, the writing rules, the CurseForge description and logo
dist/                             build output (zips, preview pictures)
```

Each module has its own Git repository. AllExtensions has no `modules` folder or submodules.
Clone AllExtensions and the module repositories in the same parent folder, each in a folder
with the repository's name:

    git clone https://github.com/AllExtensions/AllExtensions
    git clone https://github.com/AllExtensions/AllExtensions_RestedXP
    git clone https://github.com/AllExtensions/AllExtensions_Almanac
    git clone https://github.com/AllExtensions/AllExtensions_QoL
    git clone https://github.com/AllExtensions/AllExtensions_ItemTree
    git clone https://github.com/AllExtensions/AllExtensions_Template
    git clone https://github.com/AllExtensions/AllExtensions_Catalog

| Repository | What it holds |
| --- | --- |
| `AllExtensions_RestedXP` | the RestedXP module and its integrations for Questie and Almanac |
| `AllExtensions_Almanac` | the Almanac module |
| `AllExtensions_QoL` | the Quality of Life module and its integration for Shortest Path Forever |
| `AllExtensions_ItemTree` | the ItemTree module |
| `AllExtensions_Template` | the example module and its integration for RestedXP Guides |
| `AllExtensions_Catalog` | the repository list in `modules.txt`, a README, and the workflow that checks pull requests |

The tests and the install and build scripts use addon folders at the root of AllExtensions
and at the root of every folder named `AllExtensions_<module>` next to it. Each addon folder
needs a TOC file with the same name as the folder.

The tools skip `AllExtensions_Template` and `AllExtensions_Catalog` when looking for module
repositories. The tests need the template for the example module scenario. `tools/catalog.py`
reads the list from `../AllExtensions_Catalog/modules.txt`.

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

`.venv/bin/python -m unittest tests/test_catalog.py` tests `tools/catalog.py`, which checks module repositories for the catalog and writes `AllExtensions/Core/CatalogData.lua`.

**Preview.** `.venv/bin/python tests/render.py` draws every page opened from the sidebar and the Browse modules window to a PNG in `dist/preview/`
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
and its integration from `../AllExtensions_Template`.

### Branches and pull requests

- Work lands on `develop`. Open pull requests against `develop`.
- `main` holds released code only. Only `tools/release.py` moves it, by fast-forward.
- Each release has an annotated tag `v<version>`, such as `v1.1.0` or `v1.2.0-beta.1`.
- If a fix for the released version can't wait for `develop`, branch `hotfix/<version>` from `main`, commit the fix there and run the release from that branch. Hotfixes must be full releases. After the upload and push, the script merges `main` into `develop` and handles conflicts in the TOC version line and `CHANGELOG.md`. If other conflicts remain, resolve them, commit and push `develop`. The release is already uploaded and tagged.

### Releasing

Before you release the core, run `python3 tools/catalog.py write`. It refreshes `AllExtensions/Core/CatalogData.lua` from `../AllExtensions_Catalog/modules.txt` when that list exists. Review the diff and commit any change to the data file on its own.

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
`docs/MODULES.md` is the contract. The example module and its integration are in the
[module template](https://github.com/AllExtensions/AllExtensions_Template).

1. Select **Use this template** in the template repository. Rename the `AllExtensions_Example`
   folder and its TOC file. Set your own id in `## X-AllExtensions-Module:`.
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

- The look of the window follows OneForAll by Smoergi: a dark plate and bronze lines.
  No code or artwork was taken from it (OneForAll is GPL-3.0-or-later);
  the textures here are generated by `tools/make_assets.py`.
- The Group Finder loot rules (who competes for which armor and stats) are modeled on
  BetterGroupFinder by Ibona93.
- Libraries: LibStub, CallbackHandler-1.0 (Ace3 Development Team), LibDataBroker-1.1 (tekkub).

AllExtensions is not affiliated with RestedXP Guides, Almanac, Questie or Shortest Path Forever. It only hooks them from outside and changes none of their files.

## License

MIT, see `LICENSE`. The libraries in `Libs/` keep their own terms.
