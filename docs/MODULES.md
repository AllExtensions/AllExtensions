# Writing a module

This is the contract between AllExtensions and a module: what a module's folder must contain,
what it may call, and what AllExtensions does in return. It describes API 1.

The example module (`AllExtensions_Example`) and its integration
(`AllExtensions_Example_RestedXP`) are in the
[module template](https://github.com/AllExtensions/AllExtensions_Template). The modules
that ship with AllExtensions follow the same rules. Each has its own repository, cloned
next to AllExtensions.

## The parts

| Part | What it is |
| --- | --- |
| **Core** | The AllExtensions addon. It finds modules, loads them, keeps their saved state and draws the window. |
| **Module** | A set of features for one other addon (RestedXP for RestedXP Guides) or for the game itself (Quality of Life). One addon folder. |
| **The module's own addon** | The addon the module is for. Nothing in the module works without it. A module has one, or none. |
| **Integration** | Features that connect one module to one more addon (RestedXP for Questie). One addon folder. It belongs to exactly one module. |
| **Shared job** | Something any module may need from some other addon: a route to a place, facts about a quest. It belongs to the core. A module asks the job, and the core decides which addon answers. |
| **Feature** | Something that runs. It is on or off, and nothing else. |
| **Setting** | A value a running feature reads: a choice or a number. Never on or off. |
| **Source** | One addon folder that offers a module or an integration. A fork is a second source of the same thing. |

Name the addon in the module's TOC if the whole module needs it. Use an integration to add
features that connect the module to another addon. Use a shared job for routes or quest data.

What happens without the addon, and how does the module use it?

- Remove the addon. If nothing in the module works, it is the module's own addon. If one
  part stops and the rest works, it is an integration.
- Does the module show or use what it knows inside that addon (marks on Questie's icons)?
  That is an integration. Does the module only need a general service that another addon
  could give as well (a route, quest data)? That is a shared job.

One addon can be both. Questie answers the quest data job, and RestedXP has an integration
that draws on Questie's map icons.

## The folder and its TOC

A module is an addon folder of its own, next to `AllExtensions` in `Interface\AddOns`. The
core reads its TOC to list the module, and loads the folder only when the module can run. So
the TOC carries everything the window says about a module that is not loaded.

```
## Interface: 16001
## Title: AllExtensions: Example
## Notes: Shows an example note on your screen when you gain a level.
## Author: Your name
## Version: 1.0.0
## IconTexture: Interface\Icons\INV_Misc_Note_01
## LoadOnDemand: 1
## Dependencies: AllExtensions
## X-AllExtensions-API: 1
## X-AllExtensions-Module: example
## X-AllExtensions-Name: Example
## X-License: MIT
## X-Website: https://github.com/you/AllExtensions_Example

Example.lua
```

| Line | Needed | Meaning |
| --- | --- | --- |
| `LoadOnDemand: 1` | yes | AllExtensions asks the game to load the folder when the module or integration can run. A folder without this line is refused. |
| `Dependencies` | yes | `AllExtensions`, then the module's own addon if it has one. |
| `X-AllExtensions-API` | yes | Use `1`, `2`, or `3`. Choose the lowest version that supports everything the folder uses. API 2 adds `command` on an action, `image` on a feature, setting, or action, and a `needs` entry naming a feature of another integration. API 3 adds `M:Break()` and `I:Break()`. It also adds `on` and `off` to `image` for a feature with a switch. An older core lists a folder that needs a newer API as "Needs update" and skips loading it. |
| `X-AllExtensions-Module` | yes | The module's id: lowercase letters, digits and hyphens, starting with a letter. Saved settings and `/ae <id>` use it. `settings`, `options`, `config`, `minimap`, `reset`, `browse` and `sidebar` are taken. |
| `X-AllExtensions-Name` | no | The module's name throughout AllExtensions. The `/ae` command also accepts this name. If omitted, AllExtensions uses `Title` from the module's TOC. |
| `X-AllExtensions-Addon` | no | The folder name of the module's own addon. The module is loaded once that addon is loaded. |
| `X-AllExtensions-AddonTitle` | no | That addon's name as people know it, for "RestedXP Guides is not installed". |
| `X-AllExtensions-AddonIcon` | no | A texture inside the addon the module extends. The module's sidebar entry and card use this texture when that addon is installed and its TOC has no `IconTexture`. If neither icon is available, they use the module's own `IconTexture`. |
| `X-AllExtensions-Uses` | if used | The shared jobs the module asks, separated by commas: `questdata, route`. |
| `X-AllExtensions-Conflicts` | no | List conflicting addon folder names, separated by commas. A loaded addon blocks the module. During startup, a loadable addon that starts with the game can also block it. |
| `IconTexture` | yes | Use a game icon (`Interface\Icons\...`) or a picture file in the module's folder (`Interface\AddOns\<the module's folder>\...`). Before the module is installed, the Browse modules window shows its game icon or a question mark in place of a picture file. The core checks only that the line is present. An installed module without this line does not run. Its page shows "Module load error" with the text "The TOC needs IconTexture." A module for a newer API still shows "Needs update". An integration may leave the line out. |
| `Title`, `Notes`, `Author`, `Version` | | `Notes` supplies the card description. The card shows `Author` and `Version` when set. `Title` is a fallback for `X-AllExtensions-Name`. |

An integration adds `X-AllExtensions-Integration`. Set `X-AllExtensions-Module` to the parent
module's ID and `X-AllExtensions-Addon` to the addon it connects to.

```
## Dependencies: AllExtensions, RXPGuides
## X-AllExtensions-API: 1
## X-AllExtensions-Integration: rxp
## X-AllExtensions-Module: example
## X-AllExtensions-Addon: RXPGuides
## X-AllExtensions-AddonTitle: RestedXP Guides
```

`X-AllExtensions-Integration` is the integration's id. The window uses the connected addon's
name. If the TOC lists an author, the window adds the author after the name.

## The Lua side

Every file starts the same way. `ADDON` is the folder's name as the game passes it. Do not
write the folder's name anywhere: a fork has another one.

```lua
local ADDON = ...
local M = AllExtensions:Module(ADDON)        -- in a module
local I = AllExtensions:Integration(ADDON)   -- in an integration
```

Both calls work only while the core loads the folder, and every file of the folder gets the
same object. Everything is declared while the files load. Nothing can be declared later.

| | |
| --- | --- |
| `M.id`, `M.addon` | The module's id, and the folder name of the addon it is for (`false`: none). |
| `M:Feature(spec)` | Declares a feature. |
| `M:Setting(spec)` | Declares a setting of the module itself. Read it as `M.settings.<id>`. |
| `M:Action(spec)` | Declares an action, a row with a button. |
| `M:Note(text)` | A paragraph in the window. |
| `M:Break()` | API 3. Starts a new block of rows. See [Blocks](#blocks). |
| `M:Command(spec)` | Declares a command, typed as `/ae <id> <name>`. Modules only. |
| `M:Quick(spec)` | What a right-click on the minimap button does while the module runs: `{ hint, run }`. Modules only. |
| `M:Job(name)` | The functions of a shared job. The job must be in `X-AllExtensions-Uses`. |
| `M.shared` | A plain table for what the module offers its integrations. An integration reads the same table as `I.module`. |
| `M:Fire(signal, ...)` | Calls every running feature of the module and its integrations that listens (`f:Listen`). |
| `M.data`, `M.chardata` | Tables of the module's own, saved for the account and for the character. |
| `M:Path(file)` | `Interface\AddOns\<the folder that runs>\<file>`, for textures and sounds. |
| `M:RunCommand(text)` | Runs one of the module's commands. True if it was one. |
| `M:Open()` | Opens the module in the window. |
| `M:RefreshWindow()` | Redraws the open window after the module changed something itself. |
| `M:LogError(where, err)` | Keeps an error quietly in `AllExtensions.errors`. |

Use the fields and methods listed here. Keep your own state in local variables or in the
tables provided for it. Reading an unknown field or method raises an error.

## Features

Declare features as the folder loads. Put code that should follow a feature's switch in its
lifecycle functions or in callbacks registered through `f`.

```lua
M:Feature({
    id = "level-note",
    label = "Show a note when you gain a level",
    desc = "Shows your new level in the middle of the screen.",
    start = function(f)
        f:Event("PLAYER_LEVEL_UP", function(event, level) Show(level) end)
    end,
})
```

| Field | Meaning |
| --- | --- |
| `id` | Start with a lowercase letter. Use lowercase letters, digits, and hyphens. Keep the ID when the feature still means the same thing. |
| `label`, `desc`, `tip` | The switch's label, the line under it, the tooltip. `docs/WRITING.md` has the rules for these texts. |
| `image` | API 2 for `file`. API 3 adds `on` and `off` for an image in each switch position. See [Images in tooltips](#images-in-tooltips). |
| `default` | `false`: the feature starts off. Without it a new feature starts on. |
| `perCharacter` | `true`: its on/off state is saved per character, not for the account. |
| `needs` | A feature id or a list of ids. The feature runs only while all the listed features run. Its row is indented under its first need if both features belong to the same module or integration. A plain id names a feature declared earlier in the same module or integration. An integration can also use a plain id for a feature declared earlier in its module. In API 2, a module or integration can use `"<integration id>/<feature id>"` to name a feature of another integration of the same module, as in `"almanac/chains"`. That feature can be declared later. |
| `conflicts` | List conflicting addon folder names. A loaded addon blocks the feature. During startup, a loadable addon that starts with the game can also block it. |
| `settings`, `actions`, `notes` | What stands under the switch. See below. |
| `base` | `true`: A base feature has no switch. It runs with its module or integration when its dependencies and conflicts allow it. For code that other features need, or for a module that does one thing. |
| `start`, `on`, `off` | Functions that get the handle `f`. All optional. |

The core keeps the on/off state, shows the switch and decides when the code runs:

1. `start(f)` runs once, the first time the feature goes on in a session. Hook, register and
   build here.
2. `on(f)` runs every time the feature goes on, also right after `start`.
3. `off(f)` runs every time it goes off. By then the feature is cut off: what it hooked,
   wrapped and scheduled no longer reaches it. Hide here what it left on the screen.

A feature goes off when the player turns it off, when a feature it needs goes off, and when
its module or integration is turned off. All of that happens without a reload.

A need is in another section if the needed feature belongs to a different module or
integration.

- While the needed feature does not run, the switch is grayed out. If the window knows the
  needed feature's label, the line under the row's label names the feature and its section,
  as in `Needs "Open quest chains" in Almanac.`
- If the integration is installed but has not loaded, the line says
  `Needs the Almanac integration.` If its folder is not installed, the line says
  `Needs an integration that isn't installed.`
- The tooltip always lists each need in another section on its own line at the end, with
  `Needs` on the left and, for example, `"Open quest chains" in Almanac` on the right. The
  command line, if present, comes directly below the last need.
- Declare the need in `needs`. Leave it out of the label, the line under it, and the tooltip
  text.

So a feature never asks whether it is enabled. It has no way to: the state is not its to
read. What it does goes through the handle, and the core stops calling it.

| Handle | |
| --- | --- |
| `f.settings.<id>` | The feature's settings. |
| `f:Event(event, fn)`, `f:Events({ ... }, fn)` | `fn(event, ...)` on a game event. |
| `f:Hook(table, name, fn)`, `f:Hook("Global", fn)` | `fn(...)` after the function, like `hooksecurefunc`. |
| `f:HookScript(frame, script, fn)` | `fn(frame, ...)` after the frame's own script. |
| `f:Wrap(table, name, fn)` | Replaces the function with `fn(original, ...)`, for when the answer has to change. While the feature is off the original is called directly. |
| `f:WrapScript(frame, script, fn)` | The same for a frame's script. |
| `f:After(seconds, fn)` | A timer. It does nothing if the feature is off when it comes due. |
| `f:Ticker(seconds, fn)` | A repeating timer. It skips its turns while the feature is off. `fn(ticker)`; `ticker:Cancel()` ends it. |
| `f:OnUpdate(fn)` | `fn(elapsed)` every frame while the feature is on. |
| `f:OnLogin(fn)` | Runs once, when login is complete and the feature is on. If both are already true, it runs at once. |
| `f:Guard(fn)` | A function that calls `fn` while the feature is on and does nothing otherwise. For callbacks handed to other code. |
| `f:Listen(signal, fn)` | `fn(...)` when the module or one of its integrations fires the signal. |

Three things to know:

- An error in a callback is caught and kept in `AllExtensions.errors`. Errors in `start`,
  `on`, and `off` go to the game's error handler. A `start` or `on` error also keeps the
  feature off for the rest of the session.
- A timer that comes due while the feature is off is gone. A feature that waits for a timer
  (a "pending" flag) resets that in `on`.
- `hooksecurefunc`, `C_Timer` and `RegisterEvent` called directly are not stopped by the
  switch. Use the handle.

## Settings

```lua
settings = {
    { id = "wording", kind = "choice", label = "Wording",
      options = { { key = "short", label = "Level only" }, { key = "left", label = "With levels to go" } },
      default = "left" },
    { id = "top", kind = "number", label = "Top level", min = 10, max = 60, step = 10, default = 60 },
},
```

| Field | Meaning |
| --- | --- |
| `id`, `label`, `desc`, `tip` | As for a feature. |
| `image` | API 2. See [Images in tooltips](#images-in-tooltips). |
| `kind` | `"choice"` (a dropdown) or `"number"` (a value with minus and plus). |
| `options` | For a choice, give at least two options. Each can be a string, a number, or a table with a string or number `key` and a string `label`. |
| `min`, `max`, `step` | For a number, give `min` and `max`, with `min` below `max`. `step` defaults to `1` and must be positive. |
| `default` | Needed. A value the setting allows. |
| `perCharacter` | `true`: saved per character. |
| `changed` | `function(value)`: called when the player changes the value while the owner runs. |

- A setting is declared on a feature (`settings = { ... }`, read as `f.settings.<id>`) or on
  the module or integration itself (`M:Setting`, read as `M.settings.<id>`).
- A feature's settings stand indented under its switch. They are grayed out, not hidden,
  while the feature is off. What is indented under a switch goes off with that switch.
- Reading or writing a setting that was not declared is an error. So is a value the setting
  does not allow.
- A setting is never on or off. `kind = "toggle"`, a boolean default, and a choice between
  "On" and "Off" or "Shown" and "Hidden" are refused with an error. If the player should be
  able to turn something off, it is a feature.

## Actions

```lua
M:Action({ label = "Level note", button = "Show", command = "note", run = function() Show(UnitLevel("player")) end })
```

| Field | Meaning |
| --- | --- |
| `label`, `desc`, `tip` | As for a feature. |
| `button` | The button's text. Defaults to `Open`. |
| `run` | Required. The function the button calls. |
| `command` | API 2. Name a module command that does the same as the button. Use its name or a name from `alias`. The row's tooltip shows `Command` on the left and `/ae <module id> <name>` on the right on a line of its own. You can declare the command after the action. If the name matches no command, the core reports an error when the folder has loaded and the row shows no command. |
| `image` | API 2. See [Images in tooltips](#images-in-tooltips). |

- Declare an action in a feature's `actions = { ... }` or call `M:Action(spec)` on the module or
  integration.
- A feature's actions are indented under its switch. They stay visible and are grayed out
  while the feature is off.

## Blocks

```lua
M:Feature({ id = "level-note", label = "Show a note when you gain a level" })
M:Break()
M:Action({ label = "Level note", button = "Show", run = function() Show(UnitLevel("player")) end })
```

By default, a section shows its rows in one block. In API 3, call `M:Break()` between
top-level rows as the module loads. In an integration, use `I:Break()`. The next top-level row
starts a new block under the same heading.

- A block has no title. The call takes no arguments.
- A switch and the rows indented under it stay in the same block.
- Leading and trailing breaks do nothing. Consecutive breaks count as one.
- Use a break when the next rows cover a different topic. A short section usually needs no
  break.

## Commands

```lua
M:Command({ name = "note", summary = "Show the level note", needs = "level-note", run = function() ... end })
M:Command({ name = "focus", feature = "step-quests", on = { "only", "steps" }, off = { "all" } })
```

A command has a `name`, optional other names in `alias`, and one of:

- `run`: a function.
- `feature`: the id of a feature. The command is that feature's switch: alone it flips, with
  `on` or `off` it sets. `on` and `off` list more words for the two states.
- `get` and `set`: a switch of the module's own. `get` returns the switch state. `set(on)`
  applies it. The module decides where to keep the state.

A `summary` lists the command under USEFUL COMMANDS on the module's card. Choose commands
players are likely to type or put in a macro. Each listed command has a button. It reads
Macro while the player has a macro containing only that command. Otherwise, it reads Create
macro. The macro's text is the command as listed, `/ae <module id> <name>`, with no `on` or
`off` after the name. A new macro's name is `<module id> <name>`, cut to 16 characters. The
list starts folded. The window remembers whether it is open for each module across
characters. A command with `needs` runs only while that feature runs. A module's commands
work while the module runs.

The tooltip for a feature's switch shows the first command declared for that switch on a line
of its own, with no field to add. For an action's button, the row's tooltip shows the command
named in the action's `command` field on a line of its own (see [Actions](#actions)). Leave
the command out of the label, the line under it, and the tooltip text.

## Images in tooltips

```lua
image = { file = "Art\\level-note.tga", width = 256, height = 128 }
```

| Field | Meaning |
| --- | --- |
| `file` | A BLP, TGA, JPEG, or PNG file. The core uses a path that starts with `Interface\` as written. Other paths are relative to the folder that runs. Include `.png` for a PNG file. The extension is optional for the other formats. |
| `on`, `off` | API 3. A feature with a switch can use these fields in place of `file`. Give both. Each file follows the rules for `file`. |
| `width` | The width shown in the tooltip. A whole number from 16 to 512. |
| `height` | The height shown in the tooltip. A whole number from 16 to 512. |

- A feature, setting, or action can have an image. The row's tooltip shows it below the
  tooltip text and above the command line. A row with an image still gets a tooltip if it has
  no tooltip text.
- The file's width and height must each be a power of two, such as 64, 128, 256, or 512. The
  game stretches the image to `width` and `height`.
- In the core repository, run `.venv/bin/python tools/tip_image.py <picture> <out.tga> [--width N]`
  on a PNG or JPEG. The output extension selects TGA or PNG. The tool writes a file with
  power-of-two sides and prints the `image = { ... }` line to paste. `--width N` scales the
  image to that width in the tooltip.
- Use an image when it shows what the feature puts on the screen and words alone do not. The
  tooltip text must be complete without the image.

### An image for each switch position

```lua
image = { on = "Art\\guide-name-on.tga", off = "Art\\guide-name-off.tga", width = 256, height = 128 }
```

- The row's tooltip shows `on` while the switch is on and `off` while it is off, even
  when the row is grayed out. Both images use the same `width` and `height`.
- A dim caption just above the image reads `While on` or `While off`. Turning the feature
  on or off by clicking the row or switch or by using the feature's command changes both
  the image and the caption in an open tooltip.
- The core refuses `on` and `off` on a setting, an action, or a base feature.
- Run `.venv/bin/python tools/tip_image.py <on picture> <on.tga> --off <off picture> <off.tga> [--width N]`
  to write both files. The images must have the same shown size. The tool prints the
  `image` line with both files.
- Use two images when the player needs to compare what the screen shows with the feature
  on and off, such as when a feature hides something. Use one if it shows the whole change.

## Integrations

An integration is declared like a module, with `AllExtensions:Integration(ADDON)`. It has
features, settings, actions and notes. It has no commands and no `shared` table of its own.
An integration's action can use `command` to name a command of its module.

The core loads it when its module runs and the addon it connects is loaded. In the window it
has its own section, with its own switch on the heading. Its saved state is kept under the
module.

Use `I.module` to read what the parent module exposes in `M.shared`. A fork should keep that
interface.

```lua
-- the module
M.shared.lines = {}

-- the integration
I:Feature({
    id = "guide-name",
    label = "Show guide name in the level note",
    on = function() I.module.lines.rxp = GuideLine end,
    off = function() I.module.lines.rxp = nil end,
})
```

For news in the other direction the module fires a signal (`M:Fire("ahead-changed")`), and an
integration's feature listens (`f:Listen("ahead-changed", fn)`). A feature that is off does
not hear it.

Rules:

- An integration names one module and one addon.
- API 1 gives an integration one parent module and provides no interface for sharing data
  between modules.
- Several integrations may connect the same module to the same addon. Each has its own
  section, and the player chooses features from each.

## Shared jobs

```lua
local route = M:Job("route")        -- with "route" in X-AllExtensions-Uses
route.Start({ map = 1436, x = 0.563, y = 0.475, title = "Gryan Stoutmantle" })
```

A job is a table of functions. Check each job function's return value before using it.
Without quest data, `Ready()` is false and `ForPlayer(id)` is true. `route.Start(...)` returns
nil if no provider starts the route.

**`route`**, answered by Shortest Path Forever, then TomTom, then the game's map pin. There
is one route at a time, whoever asked for it.

| | |
| --- | --- |
| `Start(spot, onEnd)` | Starts a route. `spot = { map = uiMapID or zone = "Westfall", x =, y = (0 to 1), title =, npc = }`. `Start` returns the provider's title or nil. For a tracked route, `onEnd` receives `"ended"`, `"stopped"`, or `"replaced"` when the core detects that change. |
| `Stop()` | Stops the route. |
| `Active()`, `Title()` | Whether a route runs, and its title. |
| `HandsBack()` | True if the provider marks the current route for return to the previous route. |
| `Provider(spot)` | `Provider(spot)` returns the first available provider that accepts the spot, or nil. |

**`questdata`**, answered by Questie.

| | |
| --- | --- |
| `Ready()` | True once the data is loaded. |
| `Name(id)`, `Level(id)`, `RequiredLevel(id)` | The quest's name, its level, the level a character needs. |
| `ForPlayer(id)` | False if your race or class cannot take the quest. |
| `Before(id)` | Two lists of quest ids: all of the first and any one of the second must be done first. Do not change the lists. |
| `ExclusiveTo(id)` | Quests that lock this one out once done. |
| `Starts(id)`, `Ends(id)` | Where it is picked up and turned in: `{ { map =, x =, y =, npc =, name = }, ... }`. |
| `StartItem(id)` | The name of the item that starts it, or nil. |
| `IsDungeon(id)` | True for a dungeon quest. |
| `XP(id)`, `BaseXP(id)` | Its XP at your level, and before level scaling. |
| `Completed(id)` | True if the provider knows you did it. |
| `All()` | Every quest id the provider knows, or nil while it is still loading. |

A module does not call the addon behind a job itself. That keeps it working when the player
uses another route addon, and keeps two modules from driving the same addon in two ways.

## Forks

Several folders may carry the same module id: the original and its forks. Each is a source
of that module. One source runs.

- AllExtensions keeps the saved source while that folder is offered. Otherwise it chooses the
  shortest folder name, using alphabetical order for ties. Adding a folder leaves the saved
  source in use while that source is still available.
- A module with several sources has a **Source** dropdown on its card. An integration with
  several sources has a **Source** row in its section. If a source has already loaded, reload
  to switch.
- A fork shares saved data under the same module ID. Keep feature and setting IDs, allowed
  values, and save scope to carry their settings over.
- A folder turned off in the game's AddOns list is not offered.

To fork a module: copy the folder, rename the folder and its TOC file, keep
`X-AllExtensions-Module`, and change `Author` and `X-Website`. To fork an integration, keep
both `X-AllExtensions-Module` and `X-AllExtensions-Integration`. Integration sources use the
same selection rule.

## Saved data

- Which features are on and what the settings hold: the core saves it.
- Anything else a module keeps (lists the player built, choices that are not settings):
  `M.data` for the account, `M.chardata` for the character. Plain tables, saved with
  AllExtensions' own saved variables.

Use `M.data` and `M.chardata` for saved data managed by AllExtensions. A module needs no
`SavedVariables` line of its own.

## Checking a module without the game

The README's "Working on it" section explains how to set up `.venv`.

`.venv/bin/python tests/run_tests.py` loads AllExtensions and every module folder in Lua 5.1 against a
strict stand-in for the game (`tests/wowstub.lua`). It catches typos, nil arguments and broken
logic. The test run fails if it detects a direct call from a module or integration to
`hooksecurefunc`, `HookScript`, `C_Timer.After`, `C_Timer.NewTicker`, or `RegisterEvent`. Use
the feature handle `f` for these calls. It cannot tell whether another addon still looks the
way a module expects. That needs the game.
`tests/scenarios.lua` has a scenario for the example module to copy from.

`python3 tools/install.py --examples` also copies the example module and its integration
from `../AllExtensions_Template` into the game's AddOns folder.

## Getting into the catalog

The catalog lists modules from GitHub repositories. When the catalog copy has entries,
Browse modules shows its date and lists the modules in it that you haven't installed.

To start a module, select **Use this template** in the
[module template repository](https://github.com/AllExtensions/AllExtensions_Template).

| What the check reads | Rule |
| --- | --- |
| Addon folders | Include at least one module or integration. Put each addon folder at the top of the repository with a TOC named `<folder>.toc`. |
| Loading | Set `LoadOnDemand: 1`. Set `X-AllExtensions-API` to a whole number from 1 to the core's API version. |
| Module and integration ids | Start with a lowercase letter. Use only lowercase letters, digits, and hyphens. |
| Module ids | Give each module in the repository a different id. The core reserves `settings`, `options`, `config`, `minimap`, `reset`, `browse`, and `sidebar`. |
| Integration ids | Within the repository, give each integration of the same module a different id. |
| Module icon | Set `IconTexture` to a game icon or a picture file in the module's addon folder. Include the picture file in the repository if you use one. |
| Integration TOC | Set `X-AllExtensions-Addon` to the folder name of the addon the integration connects to. |
| Shared jobs | In `X-AllExtensions-Uses`, list only jobs the core provides. |
| Size limits | Each TOC can be up to 64 KB, with up to 1,000 characters per value. The repository zip can be up to 50 MB with up to 20,000 entries, counting files and folders. |

Add one line to `modules.txt` with your repository address, `https://github.com/<owner>/<repository>`.
Open a pull request in the [catalog repository](https://github.com/AllExtensions/AllExtensions_Catalog).
The pull request runs `tools/catalog.py check` from the core repository. The check downloads
your repository as a zip from GitHub. It reads only TOC files and file names in memory.
It never runs code from your repository.

If another listed repository offers the same module id, the check reports a note. The note
does not fail the check. The maintainer chooses which entry to use and merges by hand.

The game can't read the catalog online. Before a release, `python3 tools/catalog.py write`
writes a dated copy for the core. After the merge, your module appears in Browse modules
with the next release of AllExtensions.

Browse modules links a module or integration to the CurseForge page named by
`X-Curse-Project-ID` in its own TOC. A folder without the field uses that page if the other
folders in its repository name exactly one project, so an integration links to its module's
download. If they name no project or more than one, the folder links to the repository page.
The field is optional and takes the project number under About Project on CurseForge.

## Not in API 1

- Settings that hold a text or a key binding.
- Providers of a shared job from outside the core.
- New shared jobs from a module.
