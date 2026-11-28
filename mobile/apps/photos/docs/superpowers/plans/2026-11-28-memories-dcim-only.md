# Memories from DCIM only Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Android-only setting that limits memories (and Rewind) to photos stored below `DCIM/` on the device.

**Architecture:** A `LocalSettings` flag drives a filter in `getFilesAndMapForMemories()`, the one photo source for all memory code. DCIM folder detection moves from `DcimGalleryWidget` into a shared helper. A new switch on `MemoriesSettingsScreen` toggles the flag and recomputes memories.

**Tech Stack:** Flutter/Dart, `photo_manager`, `shared_preferences`, sqlite_async (`FilesDB`), `ente_strings` arb files.

**Spec:** `mobile/apps/photos/docs/superpowers/specs/2026-11-28-memories-dcim-only-design.md`

## Global Constraints

- All paths below are relative to `mobile/apps/photos/` unless they start with `mobile/`.
- Default of the flag is off. With the flag off, behavior is unchanged.
- The switch and the filter are active only on Android (`Platform.isAndroid`).
- Files without a `localID`, or whose `localID` is not in a DCIM device folder, are dropped when the flag is on.
- No commits. `lib/db/device_files_db.dart` and `lib/ui/home/dcim_gallery_widget.dart` hold uncommitted work of the user. The user commits.
- Keep code comments minimal. Few tests: one per behavior.

## Review Focus

- A DCIM subfolder such as `DCIM/Camera/` or `DCIM/Screenshots/` counts as DCIM. A folder like `Pictures/DCIM_backup/` does not. Covered by the `isDcimRelativePath` test in Task 2.
- A file uploaded from this phone and later deleted on the phone still has a `localID` in `files`, but no row in `device_files`. It must be dropped. Covered by the `device_files` join in Task 2.
- On iOS the flag must have no effect, even if it was set. Covered by the `Platform.isAndroid` check in Task 3.
- With the flag on and no DCIM photos, memories are empty and the app does not crash. Manual check in Task 4.
- Toggling the switch refreshes the home memories bar and the home widget. Manual check in Task 4.

---

### Task 1: Setting flag

**Files:**
- Modify: `lib/settings/local_settings.dart` (next to `kCuratedMemoriesEnabled`, line 67, and `setSmartMemories`, line 421)
- Test: `test/settings/local_settings_memories_dcim_test.dart`

**Interfaces:**
- Produces: `bool get isMemoriesOnlyFromDcim` (default `false`), `Future<void> setMemoriesOnlyFromDcim(bool value)`, key `static const kMemoriesOnlyFromDcim = "ls.memories_only_from_dcim"`.

- [ ] **Step 1: Write the failing test** with the pattern of `local_settings_memories_audio_test.dart`: `"memories DCIM filter is off by default and can be turned on"`. Assert `isMemoriesOnlyFromDcim` is `false` with empty prefs, then `true` after `setMemoriesOnlyFromDcim(true)`.
- [ ] **Step 2: Run it.** `flutter test test/settings/local_settings_memories_dcim_test.dart` - Expected: FAIL, getter not defined.
- [ ] **Step 3: Add the key, getter and setter** to `LocalSettings`.
- [ ] **Step 4: Run it again.** Expected: PASS.

### Task 2: Shared DCIM detection

**Files:**
- Create: `lib/services/dcim_folders.dart`
- Modify: `lib/db/device_files_db.dart` (new method next to `getFilesInDevicePaths`)
- Modify: `lib/ui/home/dcim_gallery_widget.dart` (remove `_isDcimPathByPathID` and `_dcimPathIDs`, call the helper)
- Test: `test/services/dcim_folders_test.dart`

**Interfaces:**
- Produces in `dcim_folders.dart`:
  - `bool isDcimRelativePath(String? relativePath)` - top-level, pure. Logic moved as-is: `"/${relativePath ?? ""}/".toLowerCase().contains("/dcim/")`.
  - `Future<Set<String>> getDcimPathIDs()` - top-level. Body moved from `DcimGalleryWidget._dcimPathIDs()`, with its static per-path cache and its logger.
- Produces in `DeviceFiles` extension on `FilesDB`: `Future<Set<String>> getLocalIDsInDevicePaths(Set<String> pathIDs)` - `SELECT id FROM device_files WHERE path_id IN (...)`. Returns an empty set for empty input.

- [ ] **Step 1: Write the failing test** `"detects DCIM folders by relative path"`. Assert `true` for `"DCIM/Camera/"`, `"DCIM/Screenshots"`, `"dcim/"`. Assert `false` for `"Pictures/WhatsApp/"`, `"Pictures/DCIM_backup/"`, `null`.
- [ ] **Step 2: Run it.** `flutter test test/services/dcim_folders_test.dart` - Expected: FAIL, file not found.
- [ ] **Step 3: Create `dcim_folders.dart`**, add `getLocalIDsInDevicePaths`, and switch `DcimGalleryWidget._loadFiles` to `getDcimPathIDs()`.
- [ ] **Step 4: Run the test and the analyzer.** `flutter test test/services/dcim_folders_test.dart` and `flutter analyze lib/services/dcim_folders.dart lib/db/device_files_db.dart lib/ui/home/dcim_gallery_widget.dart` - Expected: PASS, no issues.

### Task 3: Filter in the memories photo source

**Files:**
- Modify: `lib/services/memories/memory_sources.dart` (`getFilesAndMapForMemories`)

**Interfaces:**
- Consumes: `localSettings.isMemoriesOnlyFromDcim` (Task 1), `getDcimPathIDs()` and `FilesDB.instance.getLocalIDsInDevicePaths()` (Task 2).

- [ ] **Step 1: Add the filter.** Before the `candidateFiles` loop: if `Platform.isAndroid && localSettings.isMemoriesOnlyFromDcim`, load `dcimLocalIDs = await FilesDB.instance.getLocalIDsInDevicePaths(await getDcimPathIDs())`. In the loop, skip a file when `dcimLocalIDs != null` and `file.localID` is not in it. Leave `dcimLocalIDs` `null` when the flag is off, so nothing changes.
- [ ] **Step 2: Run the analyzer and the memories tests.** `flutter analyze lib/services/memories/memory_sources.dart` and `flutter test test/services/memories` - Expected: no issues, PASS.

### Task 4: Settings switch

**Files:**
- Modify: `mobile/packages/strings/lib/l10n/arb/strings_en.arb` (alphabetical position)
- Modify: `lib/ui/settings/memories_settings_screen.dart`

**Interfaces:**
- Consumes: `isMemoriesOnlyFromDcim` / `setMemoriesOnlyFromDcim` (Task 1).
- Produces: string key `memoriesOnlyFromDcim`: `"Only photos from DCIM folder"`.

- [ ] **Step 1: Add the string** and run `flutter gen-l10n` in `mobile/packages/strings`. Expected: `strings_localizations.dart` has `memoriesOnlyFromDcim`.
- [ ] **Step 2: Add the switch** below "Curated memories", inside `if (Platform.isAndroid)`, using `MenuComponent` + `ToggleSwitchComponent.async` like the others. On change: `setMemoriesOnlyFromDcim(!value)`, then the same steps as `_toggleUpdateMemories` (`clearMemoriesCache(fromDisk: false)`, `getMemories()`, fire `MemoriesChangedEvent`). Extract the shared refresh into one private method.
- [ ] **Step 3: Run the analyzer.** `flutter analyze lib/ui/settings/memories_settings_screen.dart` - Expected: no issues.
- [ ] **Step 4: Manual check on an Android device.** Turn the switch on: the memories bar shows only DCIM photos (no WhatsApp or Screenshots photos outside DCIM). Turn it off: the old memories come back. With the switch on and no DCIM photos, the bar is empty and the app does not crash.
