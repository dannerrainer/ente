# Memories from DCIM only - design

## Intent

Memories show only photos the user took or chose to keep: camera photos, and photos from other people that the user syncs into the DCIM folder by hand. Photos from WhatsApp, Downloads, Screenshots and other folders must not show up. All of the user's photos are on the device.

## Goals

- A setting that limits memories to photos stored below `DCIM/` on the device.
- The filter also applies to Rewind, because Rewind uses the same photo source.

## Non-goals

- iOS support. iOS has no folder paths, so the setting is Android only.
- A folder picker or an album exclusion list.

## Approaches

1. Switch in the memories settings, filter in the shared photo source. Picked: small, can be turned off, default behavior stays the same.
2. Always-on filter without a setting. Rejected: no way to turn it off or compare.
3. Folder picker. Rejected: more UI and storage for no gain over DCIM.

## Design

- Setting: new `LocalSettings` flag, default off, same pattern as `isSmartMemoriesEnabled`.
- UI: a third switch on `MemoriesSettingsScreen`, shown only on Android. On change: save the flag, clear the memories cache, compute memories again, fire `MemoriesChangedEvent` (same as `_toggleUpdateMemories`).
- DCIM detection: move `_dcimPathIDs()` out of `DcimGalleryWidget` into a shared helper, so the gallery tab and memories use the same code.
- Filter: in `getFilesAndMapForMemories()` (`lib/services/memories/memory_sources.dart`), when the flag is on, keep only files whose `localID` is in `device_files` with a DCIM `path_id`. Files without a `localID` are dropped.

## Left to the builder

- Name of the setting key, the helper file and the switch label.
- Whether the DB lookup for local IDs in DCIM paths is a new `FilesDB` method or reuses an existing one.
