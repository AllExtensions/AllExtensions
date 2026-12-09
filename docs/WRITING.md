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
| **Missing quests** | Step quests to pick up now that are missing from your quest log. Quests the current steps already tell you to pick up stay off this list. |
| **Unavailable quests** | Step quests you can't pick up now. An earlier quest in the chain comes first, you need a higher level, or a quest you completed locked this one out. |
| **Row** | One entry in a panel, or one option on a page in the window. A "line" is a line of text. |
| **Block** | A group of rows drawn together in one box under a section heading. A break starts another block. |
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
| quests needed later (in a label), quests the guide needs later (in a sentence) | upcoming quests, future quests |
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
| Label | Sentence case, no period. It is clear without the line under it. Its shape depends on the control: see the next five rows. | |
| Switch label | A verb phrase that says what the addon does while the switch is on. It completes "When this is on, AllExtensions will …" and starts with one of the label verbs below. | `Hide lower-level quest icons` |
| Switch label under a parent switch | The name of the thing the row shows, as the screen names it. No verb: the parent switch has it. | `Quests not needed` under `Show guide panels` |
| Setting label | A noun that names the value, never a verb. The label and the value read as a pair. | `Key to hold`, `Size` |
| Action label | A noun that names what the button acts on. The button is one verb. The button and the label read as a command. | `Quest choices` beside `Reset` |
| Option of a choice | A fragment, no period. All options of one setting have the same form. | `Alt`, `Ctrl` |
| Section title | One or two words, a noun. A module's section has the module's name. An integration's section has its addon's name. | `Window` |
| Line under a label | One sentence that starts with a present-tense verb. It says what happens while the switch is on, what the value sets, or what the button does. It adds a fact the label does not have: the place, the trigger, what is covered or left out, what you lose. A line that only repeats the label is left out. Aim for one line (about 85 characters for a plain switch, 75 when indented, 80 beside a button, and 65 beside a dropdown). Longer text wraps onto the next line, and the row grows. | `Sets the size of both AllExtensions windows.` |
| Tooltip | The details and the exceptions the player needs to act: how to use it, what it leaves out, the reason for a limit, what turning it off does when the player can't guess it. It repeats nothing from the label or the line under it. Up to four short sentences. | `Leave it off if you play with a gamepad.` |
| Note | For a feature without a switch: it has no row, so a note says what it does. One sentence, two at most. A feature that acts differently by case gets one note per case: the case or the name on the screen, a colon, what happens. A note repeats nothing from the module's card, a label, or what the feature itself shows on the screen. Three notes at most in a section. | `Finished quest in your quest log: route to where you turn it in.` |
| Description of a module or integration | The `## Notes:` line of its TOC. The player reads it on the module's card, in the Browse modules window, in an integration's tooltip and in the game's AddOns list. One sentence, two at most. Each starts with a present-tense verb, like the line under a label: the module is the subject and is not named. It says what the player gets and, when the features share a place, where. It stays general: two things at most, joined by "and". The rows list the features. It does not call itself a module, an integration, an extension or an addon. An integration's line names the connected addon only where the sentence needs it. Aim for 90 characters a sentence. Nothing lists the modules by hand: they come from the addon folders. | `Adds sale prices and profit to recipe card tooltips in ItemTree's Professions tab.` |
| Command summary | Starts with a capital verb, no period, one line of about 40 characters. For USEFUL COMMANDS on a module's card, choose commands players are likely to type or put in a macro. | `Open a module` |
| Mouse hint | The input, a colon, a lowercase action, no period. | `Right-click: open quest details` |
| Status | A short fragment in sentence case, no period. | `Not loaded` |
| Error | What failed, or what blocks the action. Ends with a period. | `Can't abandon quests in combat.` |
| Panel row | The quest and its state first, then the next action and the place. A row is about 40 characters wide: shorter is better here than anywhere else. | `Pick up: ` and the place |
| Confirmation | Asks about the action and what it affects. A hint says "asks first" only where the action really asks. | `Abandon %s the guide no longer needs?` |
| Changelog section | Name the version only in `## <version>`. Write for the CurseForge file page and app, where players read it: no API, TOC or code details. Those go only into the core's `For module authors` group, which the CurseForge upload leaves out and the repository keeps. Omit anything that works only in the repository, including file paths and links to repository files. Put all text in bullets, most important first. For a module, use one list of up to five bullets. Merge items first. Use `###` area headings only if merging would lose a fact a player needs. For the core, always group by area. Limit each group to five bullets. Write `- **Name.** One short sentence.` Name the thing that changed. Use at most two short sentences and start with `New`, `Fixed`, or `Removed` when the kind of change matters. | `- **Turn-in route.** New route for quests ready to turn in.` |

## Rows on a page

The rules for labels and the lines under them follow Apple's Human Interface Guidelines:
[Writing](https://developer.apple.com/design/human-interface-guidelines/writing),
[Toggles](https://developer.apple.com/design/human-interface-guidelines/toggles) and
[Pop-up buttons](https://developer.apple.com/design/human-interface-guidelines/pop-up-buttons).

- A label does not repeat the name of its section, its module or its parent row. In the
  Almanac section: `Open quest chains`, not "Quest chains in Almanac".
- On means the label happens. No label has "Don't", "No" or "Disable". `Hide` and
  `Keep … off` are fine where hiding or holding is what the feature does.
- A switch label never starts with Enable, Use, Allow, Toggle or Turn on. `Enable module` is
  the one exception.
- The line under a label says what happens while the switch is on. It says nothing about off.
- No filler: "allows you to", "lets you", "simply", "this option", "when enabled".
- Do not name the command for a row's own switch or button in the label, the line under it,
  or the tooltip text. The window adds the command to the tooltip.
- Do not say what a feature needs in the row's label, the line under it, or the tooltip text.
  Declare the need in `needs` so the window shows it.
- Add an image to a tooltip when it shows what the feature puts on the screen and words alone
  do not. The tooltip text must be complete without the image.
- A text that points to another row quotes its label and names its section, in the form the
  core uses: `Needs "Open quest chains" in Almanac.`

A switch label starts with one of these verbs. Each has one meaning. A new verb gets a row
here before a label uses it.

| Label verb | Meaning | Example |
| --- | --- | --- |
| Show | The addon adds something of its own to the screen. | `Show guide panels` |
| Hide | The addon removes something the game or another addon shows. | `Hide lower-level quest icons` |
| Mark | The addon puts the RXP mark on something already on the screen. | `Mark map icons` |
| Track | The addon changes what the quest tracker follows. | `Track only step quests` |
| Open | A click opens a window or a page. | `Open quest chains` |
| Keep | The addon holds a game setting at one value. | `Keep gamepad input off` |

## Voice

- Plain, dry, short. Say what the thing does and name the concrete thing.
- Speak to the player as "you". Contractions are fine in the game ("doesn't", "can't").
- No marketing words, no exclamation marks, no emoji.
- A doubt word (may, can, found) only where the player can act on the doubt.
- A text never promises what the code does not do. When the two disagree, the code is right.
