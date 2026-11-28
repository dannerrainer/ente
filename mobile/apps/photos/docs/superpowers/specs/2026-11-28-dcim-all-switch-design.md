# DCIM / All switch - design

## Intent

The DCIM tab is the main view. The Home tab ("All") is rarely used, but must stay reachable. On Android, the Home tab leaves the nav bar, and the DCIM tab gets a title switch between "DCIM" and "All".

## Goals

- Tap the title "DCIM ▾" to open a small menu with "DCIM" and "All". The title shows the current mode.
- All mode shows the same photos as the Home tab today.
- In All mode, "Move to album" asks after the target is chosen: "Move", "Copy" or "Cancel". The user decides, also for photos that are already in DCIM.

## Non-goals

- iOS. It has no DCIM tab and keeps the Home tab.
- Copy in DCIM mode.
- Guards against duplicates when copying DCIM photos.

## Approaches

1. Title switch in the DCIM tab. Picked: "All" stays one tap away, and the nav bar gets 4 tabs.
2. "All photos" tile in Albums > Other folders. Rejected by the user.
3. Filter chips on the DCIM tab. Rejected: more work, and it repeats the Albums tab.

## Design

- **Nav bar:** On Android, `homeTabIndices` drops `homeTabIndex`. Tab IDs stay stable. The create-album hint in `vertical_list.dart` jumps to `defaultTabIndex`, not to `homeTabIndex`.
- **Mode:** The DCIM tab keeps the mode in its own state. Every app start opens DCIM (my call: DCIM is the main view). A switch clears the selection (my call).
- **Scroll position:** A switch keeps the date. Before the switch, read the date of the topmost visible day in the current gallery. The new gallery opens at that day, or at the nearest older day if it has no photos from that day (my call: nearest older, because you scroll down into the past). Use a plain jump without animation. `Gallery` has `fileToJumpTo`, but it needs a file that exists in the target gallery. Add a small date-based variant and a way to read the top date. Keep the edits to `gallery.dart` small.
- **All mode content:** Reuse the existing `HomeGalleryWidget` content with the title switch in its header. Memories show in both modes, as today.
- **Copy:** Copy into an existing album with `copyAssetToPath`. Copy into a new album with `saveImageWithPath` / `saveVideo` and `relativePath: "DCIM/<name>"`. Same Android 11+ gate as move. After the copy, refresh the device folders.

## Left to the builder

- The menu widget and the strings.
- Whether `DcimGalleryWidget` swaps its loader or swaps between two gallery widgets.
- Error handling for a failed copy (a toast is enough).
