# Writing rules

Written 2026-11-22. They hold for every text a player or a visitor reads: the strings in the
game, the TOC notes, the CurseForge description, the changelog and the README. The glossary
also holds for what module authors read (`docs/MODULES.md`).

- One word per thing, in the game and in every document. The glossary and the terms table
  below say which word.
- US spelling: center, leveling, license, modeled, recognize, color. Words of the game stay as
  the enUS client writes them: armor, quest log, turn in.

## Glossary

| Term | Meaning |
| --- | --- |
| **Module** | A set of features with its own addon folder, page in the window and master switch. RestedXP, Almanac and Quality of Life are modules. Settings is a separate page. |
| **Integration** | An addon folder that connects one module to another addon. It has its own section and switch on the module's page. The module's card lists it under INTEGRATIONS. The addon a module extends (RestedXP Guides, Almanac) is that module's own addon, not an integration. An addon that only answers a shared job is not one either. |
| **Feature** | Something a module or integration does. It is on or off. A base feature has no switch. |
| **Setting** | A choice or number used by a module, integration, or feature. Use a feature for on or off. |
| **Shared job** | A job the core handles for modules, such as routes or quest data. A module's card lists its shared jobs under USES. |
| **Source** | An addon folder that offers a module or integration. One source runs at a time. The Source dropdown chooses the folder. |
| **Sidebar** | The column on the left of the main window. Only the list under MODULES scrolls. Browse modules sits just above Settings at the bottom. |
| **Sidebar entry** | A control in the sidebar that opens a page or the Browse modules window. A module's sidebar entry shows its icon, name and status light. |
| **Browse modules** | A window for searching installed modules and the catalog. It opens above the main window and shows details for the selected module. |
| **Catalog** | A list of modules from their GitHub repositories. AllExtensions includes a dated copy. When the copy contains modules, the Browse modules window shows its date and lists any modules in it that you haven't installed. |
| **Current steps** | The guide's current step and the side steps that run with it. |
| **Step quests** | The quests the current steps need. The other tracking mode is "all quests". |
| **Guide panels** | The lists under the RestedXP guide window: Missing quests, Unavailable quests, Quests not needed. |
| **Unavailable quests** | Step quests whose next quest to pick up needs a higher level than yours. Quests blocked for another reason stay in Missing quests. |
| **Row** | One entry in a panel, or one option on a page in the window. A "line" is a line of text. |
| **Mark** | The RXP sign on a quest that a later step needs. |
| **Loaded, Not loaded, Not installed** | An addon marked Loaded runs in this session. An addon marked Not loaded is installed but does not run. Not installed means the game can't find the addon's folder. On a catalog module, Not installed means the game can't find any of the folders that offer that module. |
| **Addon missing** | The module or integration is installed. The game can't find the addon it needs. |

## Terms

| Use | Not |
| --- | --- |
| module | "sidebar entry" for what runs or is turned on or off |
| integration | "works with" as a name for the group |
| RestedXP Guides (the addon), RestedXP (the module), RXP (the marks) | RestedXP for the addon |
| route, route to | travel to |
| pick up, finish, turn in, abandon | take, start, hand in, take back |
| quest log, quest tracker | log |
| current steps, step quests, all quests | active steps, "the quests of the steps you are on" |
| Missing quests, Unavailable quests, Quests not needed | unneeded quests, "quests too high", "locked quests" for level |
| mark | badge or logo for the RXP sign |
| lower-level quests | low quests |
| turn on, turn off (in sentences) | switch on. "Enable" is for the game's AddOns list and for the label of a module's master switch, `Enable module`. |
| Loaded, Not loaded, Not installed | found, not enabled |
| needs, needs level 20 | requires, "needs 20" |
| lose, loses (what a skip or an abandon costs) | affected |
| you, your | I, my |
| ...and N more | and N more |
| Skip ahead (the feature and its window), Skip ahead to your level (the choice in it) | re-sync, "to my level". The command stays `resync`. |

## How each kind of text is built

| Text | Rule | Example |
| --- | --- | --- |
| Label | Sentence case, no period. A switch label reads right with the switch on and off. A row indented under a parent switch names the thing it shows. A feature's label is a switch label; a setting's label names the value. | `Enable module`, `Missing quests`, `Key to hold` |
| Line under a label | One sentence that says what happens. It is one line and gets cut off: about 90 characters for a plain switch, 85 when indented, 75 beside a button, 60 beside a dropdown. | `Centers the window at normal size.` |
| Tooltip | The details and the exceptions the player needs to act. Two to four short sentences. | `Leave it off if you play with a gamepad.` |
| Card of a module | The description is the `## Notes:` line of the module's TOC and stays general: one or two sentences. Nothing lists the modules by hand: they come from the addon folders. | `Route to quests in Almanac's list.` |
| Command summary | Starts with a capital verb, no period, one line of about 40 characters. | `Open a module` |
| Mouse hint | The input, a colon, a lowercase action, no period. | `Right-click: open quest details` |
| Status | A short fragment in sentence case, no period. | `Not loaded` |
| Error | What failed, or what blocks the action. Ends with a period. | `Can't abandon quests in combat.` |
| Panel row | The quest and its state first, then the next action and the place. A row is about 40 characters wide: shorter is better here than anywhere else. | `Pick up: ` and the place |
| Confirmation | Asks about the action and what it affects. A hint says "asks first" only where the action really asks. | `Abandon %s the guide no longer needs?` |

## Voice

- Plain, dry, short. Say what the thing does and name the concrete thing.
- Speak to the player as "you". Contractions are fine in the game ("doesn't", "can't").
- No marketing words, no exclamation marks, no emoji.
- A doubt word (may, can, found) only where the player can act on the doubt.
- A text never promises what the code does not do. When the two disagree, the code is right.
