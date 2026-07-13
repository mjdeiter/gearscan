# GearScan

A group-wide inventory scanner for [Project Lazarus](https://www.lazaruseq.com/) EverQuest characters, built for MacroQuest Next (MQNext) + E3Next boxing setups. Scans worn equipment and bags across every boxed character in your group for any set of configurable search terms, and cross-references matches against each character's `_Lazarus.ini` to flag items sitting in inventory that aren't referenced anywhere in your ini.

Originally built as a single-purpose "Forsaken faction item" checker, GearScan now scans for whatever terms you configure via the in-game GUI — no editing the script required.

## Overview

- **`gearscan.lua`** — ImGui controller script; run this one. GUI for triggering group/self scans, managing the Search Terms and Ignore List, and browsing results per character.
- **`gearscan_core.lua`** — shared scan logic (worn + bag scanning, ini cross-reference, ignore list, search terms, file-based reporting). Required by both `gearscan.lua` and `gearscan_agent.lua`.
- **`gearscan_agent.lua`** — no-GUI script launched remotely on other boxed characters via `/e3bcg`; scans and writes results to a shared report file, then exits.

## How it works

- **Scan Me Only** scans just the character running the controller.
- **Scan Group** scans the controller's own character locally, then launches `gearscan_agent.lua` on every other character in the group via `/e3bcg`. Each agent scans itself (worn items + bags + ini) and writes its results to a shared report file in the MacroQuest config folder (`gearscan_reports/`); the controller polls for each character's file to appear and displays results as they come in.
- There is no group chat output at all. All boxed characters under E3Next already share one MacroQuest install/config folder, so reporting happens entirely through that shared folder instead of `/gsay`.

## Search Terms & Ignore List

- **Search Terms** — substrings to scan for, checked case-insensitively against worn item names, bag item names, and ini lines. Configurable via the GUI. Starts **empty** on a fresh install — add at least one term before scanning, or the scan will simply find nothing.
- **Ignore List** — substrings to exclude from matches, applied after search-term matching. Useful for known false positives.
- Both lists live in the shared MacroQuest config folder, so they apply to every boxed character's scan, not just the controller's.

## Requirements

- MacroQuest (E3Next build) for Project Lazarus
- An E3Next multiboxing setup, for `/e3bcg` to launch `gearscan_agent.lua` across your group

## Usage

1. Copy all three `.lua` files into your MacroQuest Lua scripts folder.
2. Run `/lua run gearscan` on your controller/main character.
3. Open **Search Terms** and add one or more terms (e.g. `forsaken`).
4. Click **Scan Group** (scans everyone currently in your group) or **Scan Me Only**.
5. Expand each character's result header to see matched items (tagged `Worn (SlotName)` or `Bag# Slot#`), ini mentions, and items missing from the ini.

## Notes

- Assumes the ini path convention `C:\Games\MacroQuest\config\e3 Bot Inis\<CharName>_Lazarus.ini` (`core.INI_DIR` in `gearscan_core.lua`) — adjust if your install differs.
- Renamed from **ForsakenScan** — see `CHANGELOG.md` for the full history. If you have old `forsakenscan_ignore.lua` / `forsakenscan_terms.lua` files on disk, rename them to the `gearscan_*` equivalents to carry your old configuration forward; nothing reads the old filenames automatically.

## License

MIT — see [LICENSE](LICENSE).
