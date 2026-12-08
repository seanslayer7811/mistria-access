# Mistria Access 1.1

Screen reader support for Fields of Mistria, with NVDA. It reads menus, dialogue, tutorials, character creation and the inventory, and has an object scanner with auto-walk, on keyboard or controller.

## Crop stages and scanner polish (1.1)
- **Crops read their growth stage,** the thing a sighted player sees in the sprite: "Turnip seeds, 4 days to harvest", then "Turnip, stage 1 of 3, 3 days to harvest", up to "Turnip, ready to harvest". Crops that grow back after a harvest say "regrowing, 2 days"; decorative ones that are never picked say "fully grown". Bushes say "Blueberry bush, 3 days until ready" and then "ready to pick".
- **Empty categories are never landed on.** Cycling categories always skipped them; now Page Up and Page Down do too, so when the category you were in empties (the last item picked up, every weed cut) the next key moves you to the next category with something in it. You only hear "Nothing to scan here" when the whole room is empty.
- **Hidden things stay hidden.** Anything the game isn't drawing (a cutscene actor who hasn't appeared, a prop that is switched off) is left out of the scanner, as are the game's invisible helper objects.
- **Snappier category cycling.** One walk of the room grid now fills every grid category at once (crops, soil, trees, rocks, furniture, buildings), so stepping through categories costs one pass instead of one per category, and a tool changing the ground refreshes the lists right away.

## Farming (1.0)
Everything you do to the tile in front of you is read back as it changes, so a planting round sounds like this:
- Face grass with the hoe held and use the tool (T, or X on a controller): "Tilled soil, dry".
- Switch to seeds and use them: "Turnip seeds".
- Switch to the watering can and use it: "Turnip seeds, watered". Each later day a crop reads "Turnip, growing, not watered" until you water it, then "ready to harvest" when it is; E picks it ("+1 Turnip").
- Walking along a row reads each plant's state as you pass, so a watering round needs no extra keys. End reads the tile in front at any time.
- The scanner has a **Tilled soil** category for empty plots ("Tilled soil, dry, 2 tiles left") and **Crops** for planted ones, both nearest first; Ctrl+Home walks to one.
- Switching slots with the bumpers or number keys announces the slot you stop on, not every one on the way.

## Shops (0.9)
Walk to a shop counter or stall (they're under Interactables in the scanner, "General store counter", "Darcy's stall") and press E.
- On opening you hear the shop's name, the category and how many items it has, then the hints: "General Store. Seeds, 8 items. Bracket keys change category. E adds to the basket. Right past the last column goes to the basket; Buy is below the basket's last slot."
- The shelf is a grid of up to 25 items; the arrows move through it. Each reads as "Turnip Seed, 20 tesserae", with "can't afford" or "2 in basket" when that applies. The item's description follows after half a second, as in the inventory.
- E adds one to the basket (hold E to add more), and the running total is read: "Total 60, 440 left", or "Total 400, 350 more than you have". While the basket costs more than you have, the game locks Buy and the arrows skip it; take something out first.
- Right from the shelf's last column moves into the basket: "Turnip Seed, 3, basket slot 1". E there takes one back out; Shift+E empties the slot.
- Right along the basket to its last slot, then Down, is "Buy, total 60 tesserae". E buys; the items are added to your inventory, "+3 Turnip Seed".
- Escape leaves without buying.

## Fishing (0.8)
Fishing in this game has no bar minigame: aim, cast, wait for the bite, reel. The mod makes each step audible.
- **Finding water:** the scanner's last category, **Fishing spots**, lists each stretch of fishable water by its nearest shore ("Fishing spot, pond, 12 tiles left"). Ctrl+Home walks there and turns to face the water. Walking along a bank also announces "Water" when it's in front of you, and End reads "Water".
- **Aiming:** with a rod held, hold the tool key (T, or X on a controller). You hear "Aiming. Water. Hold to aim further, let go to cast", and the game ticks one tile further out with each pip. If the aim crosses onto land you hear "Not water"; let go on "Water" to cast.
- **Waiting:** a low tone and "Nibble" for each nibble; two high tones and "Bite! Reel now" for the bite. The tone comes first because the bite window is about half a second: press the tool key on the tone.
- **Result:** rising tones and "Caught Trout", or a low tone and "Missed". Tones play through the mod's DLL, so they never wait behind speech.

## Status key (0.8)
**F4** reads the day, time, money, health, stamina, weather and where you are: "Monday, Spring 3, Year 1, 9:40am. 500 tesserae. Health 100 of 100, stamina 80 of 100. Weather clear. Mistgrove Farm."

## Scanner polish (0.8)
- Each category's list is kept for two seconds between key presses, so Page Up and Page Down answer at once instead of re-scanning the whole area every time.
- Two things at the same distance keep a fixed order, so Page Down never skips one.
- After auto-walk arrives, the walk-up announcer doesn't repeat the name.

## Controller (0.7)
The D-pad and the left stick both move Ari in the game, so out in the world the mod takes the D-pad for the scanner and leaves the stick for walking. Every other button keeps its game function. The moment anything with its own navigation is open (the journal, a shop, a chest, a popup's buttons, dialogue choices, a cutscene) the D-pad is the game's again and browses that as normal; when it closes and play resumes, the D-pad is the scanner's again. No key to switch.
- **D-pad Left / Right:** previous or next category.
- **D-pad Up / Down:** previous or next object, nearest first.
- **Hold Up** (half a second): where the selected object is. **Hold Down:** walk to it. Moving the stick stops the walk.
- **Hold Left:** what's in front of you. **Hold Right:** details of the held item.
- The game's own buttons: A interacts, B jumps or goes back, X picks up one or uses the tool, Y rotates or is the secondary action, bumpers change the held slot, Start opens the journal, Select opens the map.

## Walking up to things (0.7)
As you walk, the thing in front of you is named when it changes: "Oak tree", "Worn Bed", "Celine", "Exit to Mistgrove Farm", "Wood". Plain ground is silent, so you only hear it when you reach something. Auto-walk still says "Arrived" instead.

## End of day (0.7)
After sleeping, the summary screen reads the date and the day's earnings: "Spring 2, Year 1. Earned 260 tesserae and 5 renown. E starts the next day. Escape shows or hides the summary." With the summary open, the arrows move through what was sold.

## Object names (0.6)
The game has no written names for trees, rocks, bushes or monsters; a sighted player only sees the picture. The scanner and the End key now use player names instead of the data keys:
- **Trees:** "Oak tree", "Pine tree", "Apple tree, has fruit". Young ones are "Oak sapling" or "Young oak tree".
- **Rocks and debris:** "Small rock", "Large rock", "Boulder", "Copper node", "Copper seam", "Oak stump", "Large stump", "Branch", "Weed", "Leaf pile", "Wooden treasure chest, locked".
- **Crops:** "Turnip seeds, 4 days to harvest", "Turnip, stage 2 of 3, 1 day to harvest", "Turnip, ready to harvest".
- **Forage:** "Blueberry bush, ready to pick", "Cattail", or the item's own name for things lying in the world.
- **Interactables:** "General store counter", "Darcy's stall", "Notice board", "Fish trap", "Forge".
- **Monsters:** "Bat", "Blue bat", "Rock clod", "Copper clod", "Mini orange sapling".
- **Items on the ground:** "Wood, 3".

## Journal pages (0.6)
Escape opens the journal. [ and ] move between its nine pages: Inventory, Customization, Quests, Relationships, Animals, Magic, Map, Almanac and Settings. Escape closes the whole journal, from any page.
- **Relationships:** each villager reads as "Celine, 1 heart, not talked today, no gift yet today". People you haven't met are "Someone you haven't met".
- **Map:** the arrows move between places. Each place is read with who is there: "Mistgrove Farm. You are here. Here: Celine".
- **Almanac:** categories read with their counts ("Crops, 0/38"). E opens the list; each square is the item's name, or "Not found yet".
- **Text fields anywhere** (the name field, naming a chest or an animal) announce themselves: "Text field, Ari. Backspace deletes, Enter confirms, Escape cancels, F2 reads the text". Enter keeps what you typed; Escape says "Cancelled" and leaves the old value as it was. (The game itself mutes every key but Enter while a field is open, so Escape here is the mod's.)
- The scanner only ever lists the room you're in: inside a building, that building's contents and its exits; outside, everything in that area.

## Inventory and tools (0.5)
- **Toolbar:** changing the held slot (1 to 0, the mouse wheel, Tab) says the item: "Worn Hoe, slot 3". Empty slots say "Empty".
- **End:** what's in front of you, the tile your tool or E acts on. For example "Grass", "Tilled soil, dry", "Turnip, not watered", "Weed", "Water", or a person's name.
- **F3:** details of the held item: "Vegetable Soup. A healthy and filling soup made with fresh vegetables. Sells for 260".
- **Inventory, storage and shop slots** read the item and count, plus the slot number, or the slot type for equipment. In a storage chest, the chest's own squares are "chest slot 1" and your backpack's are "slot 1"; the arrows move between the two.
  - If you're holding an item to move it, that's mentioned too ("holding Wood, 5").
  - When the game's tooltip appears after half a second, its description and sell price are read after the name. F3 reads them on demand.
- Open the journal and inventory with Escape, as usual.

## Object scanner (0.4)
- **Ctrl+Page Up / Ctrl+Page Down:** previous or next category. Empty categories are skipped. You hear the category, how many objects it has, and the nearest one: "Exits and doors, 3. Exit to Home, 1 tile right, 4 tiles up".
- **Page Up / Page Down:** previous or next object, nearest first: "Weed, 2 tiles left, 3 tiles down, 2 of 515". If the category has emptied, the key moves on to the next category that has something.
- **Home:** where the selected object is now.
- **Ctrl+Home:** walk there. Ari uses the game's own pathfinding to the nearest free spot beside the object, then turns to face it: "Walking to weed", then "Arrived. Weed, 1 tile left". For exits, Ari walks on through into the next room. Any movement key stops the walk.
- **Categories:** Characters, Exits and doors, Interactables, Items on the ground, Forage, Crops, Tilled soil, Trees, Rocks and debris, Furniture, Buildings, Animals, Monsters, Fishing spots.
- When you enter a new room, its name is spoken.
- Furniture includes things standing on other furniture, such as "Diary on Worn Nightstand". The diary is where you save: walk to it, press E, choose Yes. You can only save at home.
- Outside doors, such as the farmhouse and shops, are opened for you when auto-walk reaches them.
- Distances are in 16 pixel tiles, the size of a tilled patch of ground.

## Tutorials (0.4)
Tutorial popups read their title and the text of each page, then the focused button (Next, Back or Close).

## Character creation (0.3)
When creation opens you hear: "Character customization. Arrows move, E selects, Escape goes back. Q starts the game when you're done."
- Equipment slots say what's worn: "Top, Overall Skirt", "Head accessory, empty", "Skin tone, tone 2".
- Turn character left and right, and Outfit presets.
- Fields: "Name, Ari", "Pronouns, They/Them", "Birthday, Spring 22", "Farm name, Mistgrove Farm".
- **Name and farm name:** E opens a text field and reads what's in it. Backspace says each deleted letter. Type the new name; NVDA echoes your typing. F2 reads the whole field, and Enter confirms.
- **Choosing an item:** press E on a slot. Items are read by name, with "wearing" or "locked". Each group's heading ("Hats") is said when you move into it. Escape goes back to the slots.
- **Colours** read as "Color 1", "Color 2" and so on. The colour itself isn't described yet.
- **Birthday** opens the calendar: "Select Your Birthday. Bracket keys change season. 22, Spring". [ and ] change the season. E picks the day.
- **Pronouns** open a list. Move with the arrows and pick with E.

If the mod hits an error in its own script, it writes "ERROR in ..." to mistria_access.log and carries on. Without that, a script error closes the game.

## Dialogue (0.2)
- Every line in the dialogue box is spoken in full as soon as it appears, with the speaker's name first: "Adeline: Welcome to Mistria!" You don't have to wait for the letters to type out. This covers NPC conversations, cutscenes and narration boxes. Narration has no name.
- Answer choices are read when they appear, after the question finishes: "Sure!, 1 of 3". Romance answers add "heart choice", and locked ones say "unavailable".
- Item pickups ("+3 Wood"), quest notifications and level-ups ("Adeline, heart level 2", "Farming level 3") are queued after current speech, so they don't cut anything off.
- F1 repeats the last dialogue line. F2 repeats the focused item.

## Menus (0.1)
- Menu names when a menu opens, for example "Main menu" and "Settings".
- The focused item when you move with the arrow keys, WASD, a gamepad or the mouse.
- Checkboxes with their state: "Gamepad Rumble, checked".
- Sliders with their value: "Music Volume, 100 percent". When you move a slider, only the new value is spoken.
- Value buttons with their title, for example display mode.
- Popups: the title and message, then the focused button.

If NVDA isn't running, Windows' built-in voice (SAPI) speaks instead.

## Keys (the game's defaults)
- Move: arrow keys or WASD
- Select: E
- Back: Escape
- Advance dialogue: E
- Repeat the last dialogue line: F1
- Repeat the focused item: F2
- In Settings, choose a category with E, then move through its options.

## Install
Close the game and run **MistriaAccessSetup.exe**. It finds the game's folder through Steam (or use Browse), then:
- **Install:** the first time. It keeps the game's own `assets.zip` (as `assets.zip.fom-backup`) and `SDL3.dll` (as `SDL3_orig.dll`), patches a copy of the scripts, and adds the speech DLLs. The backup copy takes a moment; the progress box says what it's doing, and a message box tells you when it's done.
- **Update:** after a Steam update of the game, or to install a newer version of the mod. It notices new game files and starts from them.
- **Uninstall:** puts the original files back and removes the mod's.

When the game starts you hear "Mistria Access 1.1", and "Mistria Access ready" once you're in the world. The title screen version shows "(modified)"; that's the game's own asset check. Saves are unaffected, though the game marks saves made with the mod as "tampered"; they load normally.

Unattended: `MistriaAccessSetup.exe /install "C:\...\Fields of Mistria"`, also `/update` and `/uninstall`; progress goes to `MistriaAccessSetup.log` next to the exe.

For developers, `install.ps1` and `uninstall.ps1` do the same from the source tree (they need Visual Studio 2022 Build Tools), and `build_release.ps1` builds the setup exe.

## How it works
- The game runs on NPC Studio's own Rust engine. Its scripts are GML source files inside `assets.zip`, which the engine compiles when it starts.
- `mod\add\...\Access.gml` is the mod's script. `mod\edits.txt` adds one-line hooks to the game's UI code:
  - `Anchor.hover_node`: every focus change
  - `Anchor.on_begin_step`: once per frame, to flush speech and check F1 and F2
  - `Anchor.spawn_menu`: menu opened
  - `PopupMenu.spawn`: popup text
  - `TypewriterNode.play`: dialogue lines, after tags like `[Ari]` are filled in. The speaker is the dialogue box's nameplate text.
  - `ItemToastsMenu.create_pickup` and `InfoToastsMenu.create_notification`: pickups and notifications
- The script sends text with `clipboard_set_text("#FOMA#S<text>")`. The mod's `SDL3.dll` passes every SDL call through to `SDL3_orig.dll` except `SDL_SetClipboardText`. When the text starts with `#FOMA#`, it speaks it through `nvdaControllerClient.dll` on a background thread, and the clipboard is never changed.
- `tools\fompatch.cs` patches the zip without rewriting it. The original data stays as it is; the new and changed scripts are appended after it, followed by a new ZIP64 index. Patching takes about a second. If an edit's search text has moved because of a game update, the patch stops and the game is left unchanged.
- `mistria_access.log` in the game folder lists everything spoken. GML errors show up in the game's console output.

## Not done yet
- Storage chests and shops haven't been tried in play yet.
- Colour names in the colour picker.
- Furniture on the farm includes hundreds of decorations and fences. Object names come from `mod\...\Access\Names.gml`; anything not covered there is read from its data key ("Pq scroll").
- Auto-walk works within the current room only.
- NPC speech bubbles above heads. These are icons, not text.
- Position in a list ("2 of 5") outside dialogue choices.
