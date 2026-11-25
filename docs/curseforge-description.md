Extensions for **RestedXP Guides** and **Almanac**, plus Group Finder and gamepad options, for World of Warcraft: Forever.

Open or close the window with `/ae` or the minimap button. You can also set a key under **Key Bindings > AllExtensions**.

Copy `AllExtensions` and the module and integration folders you want into `Interface\AddOns`. Restart the game so it finds the new folders.

## RestedXP

Needs RestedXP Guides loaded. Questie provides quest chain data. RestedXP has an integration for Questie and one for Almanac. Each has its own switch. With **Quest chains in Almanac**, middle-click a quest row in a guide panel to open its chain. **Quest chain on middle-click** in the Questie integration adds the same action to Questie quest icons.

- **Quest tracker.** Track step quests as the guide moves, or track all quests. In step quests mode, your tracking choices reset when you switch modes or change guides. In all quests mode, quests you untrack stay untracked while they remain in your quest log. **Reset quest choices** clears your tracking and keep choices.
- **Missing quests.** See which step quests are missing, which earlier quests you still need, and what to do next. Click a row with a known location to route there. If Shortest Path Forever can't start the route, AllExtensions uses TomTom if available or places a map pin if the game supports it. The circle skips the quest in the guide where possible, without asking first. If the quest can't be fully skipped, the row is hidden until the step changes.
- **Quests not needed.** Review quests in your quest log that the guide doesn't need later. Finished and dungeon quests stay off the list. Click a row to abandon its quest or its circle to keep it. Abandon and Abandon all ask first.
- **Mark quests needed later.** RestedXP marks NPC quest lists and quest details. The Questie integration has separate features for map marks, minimap marks, and guide steps in icon tooltips. The Almanac integration has **Marks in Almanac**.
- **Hide lower-level quest icons.** The Questie integration hides map and minimap `!` icons for lower-level quests the guide doesn't need later. Dungeon quest icons stay visible.

**Quests not needed**, the marks, and the map filter check the rest of your guide and later guides in the same group. They account for quest chains when chain data is available.

## Almanac

Needs Almanac loaded. AllExtensions tries Shortest Path Forever, then TomTom, then the game's map pin. If AllExtensions cannot match Almanac's zone name to a game map, the route needs Shortest Path Forever.

Alt-click a quest in Almanac's list to route to it, or select Ctrl-click in the Almanac module. The tooltip shows the destination or says why you can't route there. The destination depends on whether you need to pick up the quest, finish its objective, or turn it in. The route can use another known location if the first is missing.

## Quality of Life

Needs no other addon.

- **Loot competition in the Group Finder.** A colored armor icon estimates loot competition from class, armor type, and main stat. Hover over the icon or listing to see who may compete and for what. The rating appears on other listings when member data is available.
- **Keep gamepad input off.** Turns off gamepad input now and at startup. The option starts off. Turn it on if a virtual controller makes the game turn on gamepad input. Leave it off if you play with a gamepad.
- **Quests ready to turn in.** In the Shortest Path Forever integration, click **Plan** or use `/ae qol turnins` to plan a route for quests ready to turn in. Questie provides turn-in locations. Quests turned in to the same NPC or object share a stop, and Shortest Path Forever starts the route.

## Settings

Change the window size, show or hide the minimap button, or hide modules marked **Not installed** or **Not loaded**.

Modules, integrations and features turn on and off without a reload.

## Modules from other authors

A module from another author is an addon folder too: copy it into `Interface\AddOns` and restart the game. If several folders offer the same module, choose one under **Source** on the module's card. Reload if the window asks. A fork can use the settings it shares with the previous source.

## Commands

- `/ae` opens or closes the window. `/ae rxp`, `/ae almanac` and `/ae qol` open those modules when they're shown. `/ae settings` opens Settings.
- `/ae minimap` shows or hides the minimap button. `/ae reset` centers the window at normal size.
- While the RestedXP module is running, `/ae rxp focus` switches between step quests and all quests, and `/ae rxp reset` clears your quest choices.

## Credits

- The window's look follows OneForAll by Smoergi. No code or artwork was taken from it.
- The Group Finder loot rules are modeled on BetterGroupFinder by Ibona93.

AllExtensions is not affiliated with the authors of RestedXP Guides, Almanac, Questie or Shortest Path Forever and changes none of their files. Updates to those addons can affect the features that use them.

Released under the MIT license.
