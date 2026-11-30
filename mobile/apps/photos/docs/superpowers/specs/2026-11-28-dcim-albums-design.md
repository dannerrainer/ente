# DCIM albums - design

## Intent

The user syncs the whole `DCIM/` folder with FolderSync. Albums must be real folders below `DCIM/`, so that a photo exists only once and FolderSync picks up the album automatically. The DCIM tab already shows all DCIM photos. The Albums tab must show the DCIM folders as albums, clearly apart from other device folders such as WhatsApp. Some DCIM folders (`Camera`, `Fotos from Other Person`) must not show as albums, because the DCIM tab already covers them.

## Goals

- In the Albums tab on Android, a first chip "Albums" with two sections: "Albums" (folders below `DCIM/`) and "Other folders" (all other device folders).
- Hide a folder from the Albums tab, and show it again.
- Move selected photos from the DCIM tab into an existing or a new DCIM album. The files move on the device and are not copied.

## Non-goals

- iOS. It has no folders. Nothing changes there.
- Rename or delete an album.
- Moving photos out of DCIM, or into a non-DCIM folder.
- Changes to ente albums, ente backup or FolderSync.

## Anti-goals

- Copies of a photo in two folders.
- A hidden folder that disappears from the DCIM tab, Memories or other apps. Hide only affects the Albums tab.

## Constraints

- Android cannot keep an empty media folder. An album exists only after the first photo moves in.
- `PhotoManager.editor.android.moveAssetsToPath(entities, targetPath)` (photo_manager 3.11) needs Android 11+. It shows one system dialog per batch, or no dialog when `MANAGE_MEDIA` is granted. The manifest already declares `MANAGE_MEDIA`.
- A moved file keeps its MediaStore ID, so its `localID` stays the same. Its device folder (`path_id`) changes.

## Approaches

1. New first chip "Albums" in the Albums tab, reuse the device folder grid. Picked: most parts exist, ente albums stay reachable.
2. Replace the Albums tab with a DCIM-only page. Rejected: loses ente and shared albums, more new UI.
3. Folder row at the top of the DCIM tab. Rejected: does not scale to many folders, needs extra screens for create and hide.

## Design

- **Chip:** On Android, the "On device" chip becomes "Albums", moves to the first position and is selected by default when the tab opens (my call). Its content is the two sections, so no separate "On device" chip stays (my call: avoids two chips with the same folders). Local gallery mode uses the same chip. iOS keeps "On device" as it is.
- **What is a DCIM album:** a device folder at any depth below `DCIM/`, such as `DCIM/A/` or `DCIM/A/B/`. Photos directly in `DCIM/` and `DCIM` folders elsewhere go to "Other folders". The move sheet shows nested albums with their path below `DCIM/` (`A/B`). The DCIM tab keeps its broader `/dcim/` match. The move sheet uses the real relative path of each album, not only its display name.
- **Sections:** "Albums" lists DCIM albums, minus hidden ones. "Other folders" lists the rest, minus hidden ones. A collapsed "Hidden" section at the bottom lists hidden folders (my call: simpler to find than a menu item). Sort, view type and search apply to each section. Reuse `DeviceFolderVerticalGridSliver` with a filter, or split its body.
- **DCIM detection:** Move `_dcimPathIDs()` out of `DcimGalleryWidget` into a shared helper. The memories DCIM spec plans the same helper.
- **Hide:** Long press on a device folder shows "Hide from Albums" or "Show in Albums". Store the hidden `path_id`s in `LocalSettings`. Hide works for folders in both sections. Nothing is hidden by default. The user hides `Camera` and other folders by hand.
- **Create album:** A "New album" tile at the start of the "Albums" section switches to the DCIM tab and shows a toast: "Select photos, then tap Move to album". Same pattern as the existing ente create-album hint.
- **Move:** The DCIM tab selection bar gets "Move to album" (Android 11+ only). It opens a sheet with "New album" and the DCIM albums, hidden ones included. "New album" asks for a name. Then call `moveAssetsToPath(assets, "DCIM/<name>")`. Reject an empty name and a name with `/`. A name that exists moves into that folder. After the move, refresh the device folders and the DCIM tab. The page of a DCIM album has the same "Move to album" action, so a photo can move back out, for example to `Camera`.

## Left to the builder

- Strings and icons.
- How to trigger the local re-scan after a move so `device_files` gets the new `path_id`.
- Whether the sections are one sliver with a filter parameter or separate slivers.
- What to show when the user denies the system dialog (a toast is enough).
