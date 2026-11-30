You already use addons, and you know which ones you like. Sometimes you wish two of them worked together. Or you want a small feature that one of your favorite addons doesn't have.

Meet AllExtensions, a core addon for World of Warcraft: Forever that lets you install modules. Each module is a separate piece of code. It can add a feature to another addon, connect two addons, or add a feature to the game itself.

- **Choose your modules.** Install only the modules you want. Each has its own page in the window.
- **Choose what runs.** Use **Enable module** to turn a whole module on or off. You can also turn integrations and individual feature switches on or off without a reload.
- **Adjust your settings.** Choose options and set numbers on the module's page.
- **Make your own.** You can write a module or integration, or make your own version of an existing module. The module author guide is at the bottom of this page.

## How it works

All gameplay features come from the modules you install. AllExtensions gives them one window, a minimap button, and a common set of commands.

An integration connects a module to one more addon. It has its own section and switch on the module's page.

## Opening the window

Type `/ae` or click the minimap button. You can also set a key under Key Bindings > AllExtensions or use the minimap's addon list if your client has one.

Open Settings at the bottom of the sidebar. Use it to change the size of both windows, show or hide the minimap button, or hide modules marked "Addon missing" or "Not loaded" from the sidebar. Reset centers both windows at 100% or your screen's limit, whichever is lower.

Use Browse modules above Settings to search your installed modules and the catalog in a separate window.

## Installing

In the CurseForge app, choose your Forever installation. Search for AllExtensions, press Enter, and click **Install** next to AllExtensions. Then install the modules you want.

If the game is running, restart it so it finds the new addons. In the game's AddOns menu, make sure AllExtensions and the modules you want are enabled.

## Commands

<div class="spoiler">

| Command | What it does |
| --- | --- |
| `/ae` | Opens or closes the window. `/allext` and `/allextensions` work too. |
| `/ae <module>` | Opens a module by ID or name. Use `/ae rxp`, `/ae almanac`, `/ae qol`, or `/ae itemtree`. Full names work too, as in `/ae quality of life`. |
| `/ae settings` | Opens Settings. `/ae options` and `/ae config` do the same. |
| `/ae minimap` | Shows or hides the minimap button. Add `on` or `show` to show it, or `off` or `hide` to hide it. |
| `/ae reset` | Centers both windows at 100% or your screen's limit, whichever is lower. |

Case and punctuation don't matter. A module's commands work while the module runs. You can leave out the module name if the command name is free. The core's own commands take priority.

If AllExtensions doesn't recognize a command, it opens the window. If you named a module with a visible sidebar entry, it opens that module's page. Any USEFUL COMMANDS list on that page opens for that visit. To put a listed command on an action bar, click Create macro if needed, click Macro, then click a slot.

</div>

## Modules by the author of AllExtensions

The author of AllExtensions publishes these four modules. Each module has its own page and its own download. See each module's page for its features, settings, and commands. Other authors can publish modules of their own.

- **RestedXP** (needs RestedXP Guides) — Track the quests your guide needs now and see which quests to pick up for later steps. The guide panels list **Missing quests**, **Unavailable quests**, and **Quests not needed**.
- **Almanac** (needs Almanac) — Alt-click a quest in Almanac's list to route to it. Hover over a quest to see where the click goes.
- **Quality of Life** (needs only AllExtensions) — See who competes with you for loot in the Group Finder, keep gamepad input off, or plan a route for quest turn-ins. Turn-in routes need Questie and Shortest Path Forever.
- **ItemTree** (needs ItemTree) — Hover over a recipe card in ItemTree's Professions tab to see what the item sells for and how much you gain or lose by crafting it.

RestedXP has integrations for Questie and Almanac. Quality of Life has an integration for Shortest Path Forever.

## Credits

The window's look follows OneForAll by Smoergi. No code or artwork was taken from it.

AllExtensions and its modules are not affiliated with the authors of RestedXP Guides, Almanac, ItemTree, Questie, Shortest Path Forever, or TomTom and change none of their files. Updates to those addons can affect the features that use them.

Released under the MIT license.

[Module author guide](https://github.com/AllExtensions/AllExtensions/blob/HEAD/docs/MODULES.md)

[Source](https://github.com/AllExtensions/AllExtensions)
