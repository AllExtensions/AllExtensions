Extensions for **RestedXP Guides** and **Almanac**, plus Group Finder and gamepad options, for World of Warcraft: Forever.

Open or close the window with `/ae` or the minimap button. You can also set a key under **Key Bindings > AllExtensions**.

## RestedXP

Needs RestedXP Guides loaded. Questie provides quest chain data and map icons. With Almanac loaded, middle-click a quest row in a guide panel or a Questie quest icon to open its chain.

- **Quest tracker.** Track step quests as the guide moves, or track all quests. In step quests mode, your tracking choices reset when you switch modes or change guides. In all quests mode, quests you untrack stay untracked while they remain in your quest log. **Reset quest choices** clears your tracking and keep choices.
- **Missing quests.** See which step quests are missing, which earlier quests you still need, and what to do next. Click a row with a known location to route there. If Shortest Path Forever can't start the route, AllExtensions uses TomTom if available or places a map pin if the game supports it. The circle skips the quest in the guide where possible, without asking first. If the quest can't be fully skipped, the row is hidden until the step changes.
- **Quests not needed.** Review quests in your quest log that the guide doesn't need later. Finished and dungeon quests stay off the list. Click a row to abandon its quest or its circle to keep it. Abandon and Abandon all ask first.
- **Mark quests needed later.** See which guide and step need a quest or its chain in NPC quest lists, quest details, Questie tooltips, and Almanac. You can also mark Questie's map and minimap `!` icons.
- **Hide lower-level quest icons.** Hide Questie's map and minimap `!` icons for lower-level quests the guide doesn't need later. The filter leaves dungeon quest icons alone.

**Quests not needed**, the marks, and the map filter check the rest of your guide and later guides in the same group. They account for quest chains when chain data is available.

## Almanac

Needs Almanac loaded. Routing needs the Shortest Path Forever integration.

Alt-click a quest in Almanac's list to route to it, or select Ctrl-click in the Almanac module. The tooltip shows the destination or says why you can't route there. The destination depends on whether you need to pick up the quest, finish its objective, or turn it in. The route can use another known location if the first is missing.

## Quality of Life

Needs no other addon.

- **Loot competition in the Group Finder.** A colored armor icon estimates loot competition from class, armor type, and main stat. Hover over the icon or listing to see who may compete and for what. The rating appears on other listings when member data is available.
- **Keep gamepad input off.** Turns off gamepad input now and at startup. The option starts off. Turn it on if a virtual controller makes the game turn on gamepad input. Leave it off if you play with a gamepad.

## Settings

Change the window size, show or hide the minimap button, or hide modules marked **Not installed** or **Not loaded**.

Use **Reload now** after turning a module on or off. Individual options apply without a reload.

## Commands

- `/ae` opens or closes the window. `/ae rxp`, `/ae almanac` and `/ae qol` open those modules when they're shown. `/ae settings` opens Settings.
- `/ae minimap` shows or hides the minimap button. `/ae reset` centers the window at normal size.
- While the RestedXP module is running, `/ae rxp focus` switches between step quests and all quests, and `/ae rxp reset` clears your quest choices.

## Credits

- The window's look follows OneForAll by Smoergi. No code or artwork was taken from it.
- The Group Finder loot rules are modeled on BetterGroupFinder by Ibona93.

AllExtensions is not affiliated with the authors of RestedXP Guides, Almanac, Questie or Shortest Path Forever and changes none of their files. Updates to those addons can affect the features that use them.

Released under the MIT license.
