# Changelog

## 1.2.0

### Window

- **Module cards.** Click **USEFUL COMMANDS** to open or fold the list, which starts folded. The window remembers your choice for each module across characters.
- **Macro buttons.** New **Create macro** buttons save the command beside them exactly as listed. If you have a macro containing only that command, click **Macro**, then click an action bar slot to place it.
- **Unrecognized commands.** If `/ae` doesn't recognize a command for a module shown in the sidebar, it opens that module's page with **USEFUL COMMANDS** unfolded for that visit.

### For module authors

- **Module API.** Set `## X-AllExtensions-API: 3` in your TOC to use row breaks or tooltip images for each switch position. Older cores show **Needs update** and skip loading the module.
- **Row blocks.** Call `M:Break()` between rows to start a new box under the same section heading. Use `I:Break()` in an integration.
- **Switch tooltips.** For a feature with a switch, use `image = { on = ..., off = ... }` in place of `file`. When the switch changes, the open tooltip updates both the picture and its dim **While on** or **While off** caption.
- **Module ids.** `browse` and `sidebar` are now reserved.

## 1.1.0

### Modules

- **Bundled modules.** Removed RestedXP, Almanac, and Quality of Life from the AllExtensions download. Reinstall the modules you use from their own CurseForge pages, and your settings and switches carry over.
- **Module cards.** Find integrations under **INTEGRATIONS** and shared jobs under **USES**. If two addon folders offer the same module, use **Source** to choose which one runs.
- **Integrations.** Each integration has its own addon folder and a switch in its section on the module's page.
- **Routes.** The core now handles routes for modules. It tries Shortest Path Forever first, then TomTom, then the game's map pin.

### Window

- **Sidebar.** The sidebar replaces the tabs and shows each installed module's icon, name, and status light. **Browse modules** and **Settings** sit at the bottom.
- **Browse modules.** New window for searching your installed modules and the four in the catalog. Choose **Not installed** under **Status** to find a module and copy the link to its page.
- **Rows.** The window remembers which integration sections and rows you collapse. A feature's row is greyed out while a feature it needs is off.
- **Window size.** **Size** lists only sizes that fit both windows on your screen. Click **Reset** beside **Position and size** to center both windows.

### For module authors

- **Module API.** Add a command to an action row, show an image in a row's tooltip, or name an integration's feature in `needs`. Find **Module author guide** at the end of the AllExtensions project description on CurseForge.
- **Module TOC.** Each module's TOC needs `## IconTexture:`.

## 1.0.0

First release for World of Warcraft: Forever. Open the window with `/ae`.

- **RestedXP.** Track step quests, see Missing quests and Quests not needed, mark quests needed later and hide lower-level quest icons.
- **Almanac.** Alt-click or Ctrl-click a quest to route to it. Routing needs the Shortest Path Forever integration.
- **Quality of Life.** See loot competition in the Group Finder and keep gamepad input off at startup.
- **Settings.** Set window size, minimap button and module visibility.

A module that extends an addon runs only if that addon is loaded. Reload after turning a module on or off.
