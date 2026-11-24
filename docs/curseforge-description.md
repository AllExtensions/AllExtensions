# AllExtensions

Extensions for **RestedXP Guides** and **Almanac**, plus quality-of-life helpers, in one window. For World of Warcraft: Forever.

Open or close the window with `/ae` or the minimap button. AllExtensions stays quiet in chat.

## RestedXP

Needs RestedXP Guides loaded. Integrations include Questie for quest chain data and map icons, and Shortest Path Forever for routes. With Almanac loaded, middle-click a quest row in a guide panel or a Questie quest icon to open its chain.

- **Quest tracker.** Track only step quests as the guide moves, or track all quests. In step quests mode, your tracking choices last until you switch modes. In all quests mode, quests you untrack stay untracked. **Reset quest choices** clears your tracking and Keep choices.
- **Missing quests.** See step quests missing from your quest log and what to do next. Click a row with a known location to route there. AllExtensions tries Shortest Path Forever, then TomTom, then the game's map pin. The circle can skip the quest in the guide straight away.
- **Quests not needed.** Review quests in your quest log that the guide doesn't need later. Finished and dungeon quests stay off the list. Click a row to abandon its quest or its circle to keep it. Abandon and Abandon all ask first.
- **Mark quests needed later.** See which guide step needs a quest or its chain in NPC quest lists, quest details, Questie tooltips and Almanac. You can also mark Questie's map and minimap `!` icons.
- **Hide lower-level quest icons.** Hide Questie's map and minimap `!` icons for quests below your level that the guide doesn't need later. The filter leaves dungeon quest icons visible.

## Almanac

Needs Almanac loaded. Routing needs the Shortest Path Forever integration.

Alt-click a quest to route to it, or select Ctrl-click in the Almanac module. The quest tooltip shows the destination or says why you can't route there. The route looks for where you pick up the quest, turn it in or do its objective. It can use another known location if the first is missing.

## Quality of Life

Needs no other addon.

- **Loot competition in the Group Finder.** Each listing shows how much the group competes with you for loot. The listing's tooltip names who competes and for what.
- **Keep gamepad input off.** Turns off gamepad input now and at startup. Use it if a virtual controller makes the game turn on gamepad input. Leave it off if you play with a gamepad.

## Settings

Change the window size, show or hide the minimap button, or hide modules marked Not installed or Not loaded.

## Commands

- `/ae` opens or closes the window. `/ae rxp`, `/ae almanac` and `/ae qol` open modules. `/ae settings` opens Settings.
- `/ae minimap` shows or hides the minimap button. Add `on` or `off` to set it. `/ae reset` centers the window at normal size.
- While RestedXP is running, `/ae rxp focus` switches between step quests and all quests. `/ae rxpfocus`, `/ae focus` and `/rxpfocus` do the same. `/ae rxp reset` clears your choices about which quests to track, untrack or keep.
- Set a key for the window under Key Bindings > AllExtensions.

## Good to know

- Reload after turning a module on or off. The window offers a Reload now button. Individual options need no reload.
- If a standalone addon this replaces is loaded, the matching module stays off. Disable the standalone addon in the AddOns list and reload.
- AllExtensions leaves other addons' files as they are. Updates to those addons can affect the features that use them.
- Written against RestedXP Guides 4.11.38, Almanac 1.0.1, Shortest Path Forever 1.43.14 and Questie 12.12.0.

## Credits

- The window's look follows OneForAll by Smoergi. No code or artwork was taken from it.
- The Group Finder loot rules are modeled on BetterGroupFinder by Ibona93.
- Libraries: LibStub, CallbackHandler-1.0, LibDataBroker-1.1.

AllExtensions is not affiliated with the authors of RestedXP Guides, Almanac, Questie or Shortest Path Forever.

License: MIT.
