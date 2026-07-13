# Changelog

All notable changes to this project will be documented in this file.

Only the current release (1.8.0) below has a date attached — it's the first version
pushed to this repository. Versions 1.0.0 through 1.7.0 were developed prior to the
repo's creation and aren't individually dated; they're listed in order for history.

## [1.8.0] - 2026-07-12

### Changed
- Renamed project from **ForsakenScan** to **GearScan**. All three script files renamed
  (`forsakenscan.lua` → `gearscan.lua`, `forsakenscan_core.lua` → `gearscan_core.lua`,
  `forsakenscan_agent.lua` → `gearscan_agent.lua`), along with the shared config file
  names (`forsakenscan_ignore.lua` → `gearscan_ignore.lua`, `forsakenscan_terms.lua` →
  `gearscan_terms.lua`, `forsakenscan_reports/` → `gearscan_reports/`). `SCRIPT_NAME`,
  window title, and `/e3bcg` launch command updated to match.

### Note
- Existing `forsakenscan_*` config files/folders are **not** picked up automatically
  under the new names. Re-add your Search Terms and Ignore List once after upgrading,
  or manually rename the old config files to their `gearscan_*` equivalents.

## [1.7.0]

### Added
- Worn/equipped item scanning (`scanWorn()`), covering all 23 worn slots (weapon,
  armor, jewelry, etc.) — previously only bag container slots (23–32) were checked.
  `scanItems()` now combines worn + bag results into one list.

### Changed
- Report field renamed from `bag` to `items` to reflect that it now covers worn gear
  too (`writeReport`/`readReport`/`pollGroupReports`/GUI display all updated).
- `findMissingFromIni()` updated to extract the item name from either entry format
  (`Name -- Bag# Slot#` or `Name -- Worn (SlotName)`).
- `DEFAULT_TERMS` changed from `{'forsaken'}` to `{}` — a fresh install now starts with
  zero search terms configured instead of being preloaded with "forsaken". The GUI no
  longer blocks removing the last configured term, and shows a hint when the list is
  empty.

## [1.6.1]

### Fixed
- Crash on `loadSearchTerms()`: `table.unpack()` is Lua 5.2+ only, and MQNext's Lua
  runtime is 5.1-based and doesn't have it. Replaced with a manual `copyList()` helper.

## [1.6.0]

### Added
- Configurable **Search Terms** list (add/remove via GUI, same pattern as the existing
  Ignore List), persisted to a shared config file. Scanning is no longer hardcoded to
  the string `"forsaken"` — `scanBags`/`scanIni` (later renamed `scanItems`/`scanIni`)
  now match against any configured term. Defaulted to `{'forsaken'}` at this point so
  existing setups kept working unchanged until a term was edited.

## [1.5.0]

### Changed
- Removed `/gsay`-based group reporting entirely. All boxed characters under E3Next
  already share one MacroQuest install/config folder — remote agents now write their
  scan results to a plain Lua file there (`writeReport()`/`readReport()`) instead of
  broadcasting over group chat. The controller polls for each expected character's
  report file by name instead of listening for a chat event. Zero group chat output.

## [1.4.0]

### Fixed
- `SCRIPT_VERSION` constant not bumped in 1.3.0 (window title was stuck on an old
  version despite the changelog header being updated).

### Changed
- Reduced group chat spam: same-type entries are batched into as few `/gsay` messages
  as fit under a safe character limit, instead of one message per item. The
  controller's own scan contribution also stopped `/gsay`-ing itself just to hear its
  own broadcast echoed back — it records its own results directly.

## [1.3.0]

### Added
- "Missing from INI" reporting: every scan now also shows which matched bag items have
  no corresponding mention anywhere in the character's ini (`findMissingFromIni()`),
  computed from the already ignore-filtered results so the ignore list is honored
  automatically.

## [1.2.0]

### Added
- Ignore List: add/remove item name substrings to exclude from future scans. Stored in
  a shared config file so it filters every boxed character's scan, not just the
  controller's.

## [1.1.1]

### Fixed
- "Cannot delay from non-yieldable thread" crash — button handlers no longer call the
  scan/broadcast function directly; they set a pending-action flag that the main loop
  picks up instead.

## [1.1.0]

### Added
- "Scan Group" now launches the agent script on every other boxed character via
  `/e3bcg /lua run <agent>`. Shared scan logic extracted into a separate core module
  required by both the controller and the agent.

## [1.0.1]

### Fixed
- Ini path matching (exact `CharName_Lazarus.ini`) and chat payload parsing.

## [1.0.0]

### Added
- Initial release: group-wide bag scan for "Forsaken" faction items, with per-character
  ini cross-reference. Results reported via `/gsay`.
