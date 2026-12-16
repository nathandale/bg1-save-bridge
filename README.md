# Baldur’s Gate Classic to Enhanced Edition save converter for Mac

BG1 Save Bridge imports original Windows Baldur’s Gate 1 (BG1 Classic) saves into Baldur’s Gate: Enhanced Edition (BG:EE) on macOS. Continue your single-player campaign with your party, inventory, journal, and explored areas. The app uses your original save folder and one fresh BG:EE save as a reference, then creates a new save slot.

## Download the Mac beta

Download **BG1 Save Bridge for macOS** from [the beta release](https://github.com/nathandale/bg1-save-bridge/releases/tag/v0.2.0-beta.1). The app supports Intel and Apple silicon Macs running macOS 12 or later.

1. Unzip the download in Finder.
2. Move **BG1 Save Bridge.app** to **Applications** and open it.

This beta is ad hoc signed and has no Apple notarization. macOS may ask you to approve the first launch in **System Settings → Privacy & Security**. [Apple’s instructions for opening a downloaded app](https://support.apple.com/en-us/102445)

## Import your Classic save into BG:EE

1. **Copy your Classic save to your Mac.** In your Windows Classic game’s `save` folder, find the numbered slot you want to resume, such as `000000001-Quick-Save`. Copy that entire slot folder. Keep `BALDUR.GAM`, `BALDUR.SAV`, `WORLDMAP.WMP`, and the bitmap files together.
2. **Choose your Windows Classic save.** Open BG1 Save Bridge, click **Choose** on the first row, and select the numbered folder you copied. The app reads the files and tells you whether the folder is a supported Classic save.
3. **Create a fresh BG:EE save on your Mac.** In **Baldur’s Gate: Enhanced Edition**, choose **Baldur’s Gate** and start a new single-player game. A built-in character works. When you can move in Candlekeep, open **Options → Save Game** and make a new manual save called **Bridge Reference**. In the converter, click **Choose** on the second row, confirm that you made the manual save, then select the numbered save slot whose name ends in **Bridge Reference**. The app checks that it’s a main-campaign BG:EE reference.
4. **Check the output folder and convert.** The app defaults to the parent folder that contains the BG:EE saves. With all three checks passed, click **Convert Save**. If you chose a separate output folder, move the new numbered slot folder into the Mac BG:EE save folder.
5. **Load the conversion in BG:EE.** In the main campaign’s **Load Game** menu, choose **Converted [original slot name]**. Check your party, inventory, journal, and area. Make a new manual save in BG:EE and reload that new slot before continuing.

The usual BG:EE save folders are listed below. Finder’s **Go → Go to Folder** opens either path.

| macOS edition | Save folder |
|---|---|
| Steam and other desktop editions | `~/Documents/Baldur's Gate - Enhanced Edition/save/` |
| Mac App Store | `~/Library/Containers/com.beamdog.baldursgateenhancededition/Data/Documents/Baldur's Gate - Enhanced Edition/save/` |

[Aspyr save folder documentation](https://support.aspyr.com/hc/en-us/articles/14966919032333-Save-File-Locations-Infinity-Engine-Games)

## Compatibility

The tested route is a Windows BG1 Classic single-player campaign in English into BG:EE 2.7.3 on macOS through Steam. The app runs on macOS and supports Classic `GAMEV1.1` saves with a `GAMEV2.0` BG:EE reference. BG:EE on Windows is outside the tested destination scope. Mac App Store users can select their own save folder. That storefront has yet to be tested in-game.

The app preserves party, inventory, game variables, saved areas and stores, and the travel flags for Classic map locations. It uses the Enhanced Edition world map and its standard journal text. Revised entries can have different wording, and Classic journal entries appear as journal information. Check weapon proficiencies and quest behavior in BG:EE because the editions apply different game rules. Custom journal or map text, modded world maps with different area IDs, multiplayer, and other campaigns are outside the tested compatibility scope.

Custom portraits are stored separately from save slots. Copy your original custom portrait files into the Mac game’s local files if a character appears with a question mark. BG:EE uses a 54 × 84 pixel sidebar portrait. [Beamdog custom portrait guide](https://forums.beamdog.com/discussion/77446/how-to-use-custom-portraits-bg1-bg-ee-bg2-bg2-ee-iwd-iwd-ee-iwd2)

Conversion runs offline. Both input slots are read-only, and the app checks its work before installing a new slot. A concurrent save to the same slot number makes conversion stop with an error so you can retry. If BG:EE is already open, return to the main menu and reopen **Load Game** to refresh the list.

## Build from source

Requires macOS 12 or later and Xcode command line tools with Swift 5.7 or later. No Python installation or third-party packages are needed to build or run the app.

Run from this directory:

```sh
./build.sh
```

The build produces **dist/BG1 Save Bridge.app**, a universal Intel and Apple silicon app with local ad hoc signing. Double-click it to open. For a downloadable binary release, use your Apple Developer ID and notarize the app so Gatekeeper can verify it. [Apple distribution guidance](https://developer.apple.com/macos/distribution/)

The same converter can also run from Terminal:

```sh
"dist/BG1 Save Bridge.app/Contents/MacOS/BG1SaveBridge" --convert \
  "/path/to/numbered-classic-slot" "/path/to/numbered-ee-slot" "/path/to/output-folder"
```

Run the synthetic conversion tests with Python 3 after building:

```sh
python3 Tests/test_conversion.py
```

## Project layout

| Folder | Contents |
|---|---|
| `Sources/App/` | macOS interface and command-line entry point |
| `Sources/Conversion/` | Folder validation, save parsing, and conversion |
| `Support/` | App bundle metadata and the system zlib bridge |
| `Tests/` | Conversion tests that generate synthetic save data at runtime |

## Local game data

Keep personal save slots, converted saves, disc images, journal tables, screenshots, portraits, and the game itself outside the repository or in the ignored `local/` folder. The app reads game data from the save folders each player selects on their own Mac. The game names identify compatibility. This is an independent project.

U.S. copyright law distinguishes methods of operation from copyrighted expression. Publishing independently written conversion code raises a different question from distributing game assets. The applicable game license and local law still matter. [17 U.S.C. § 102(b)](https://uscode.house.gov/us/usc/119-118/t17/s102/)

## Format references

- [Classic game record](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/gam_v1.1.htm)
- [Enhanced Edition game record](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/gam_v2.0.htm)
- [World map layout](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/wmap_v1.htm)
- [Save archive layout](https://iesdp.bgforge.net/file_formats/ie_formats/sav_v1)
- [Enhanced Edition text overrides](https://iesdp.bgforge.net/file_formats/ie_formats/toh_v2)
