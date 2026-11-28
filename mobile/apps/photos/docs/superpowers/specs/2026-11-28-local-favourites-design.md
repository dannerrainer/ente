# Local favourites

In local gallery mode, the user can mark photos as favourites, and the Albums tab shows a "Favourites" album first.

## Approaches

- Android favourite flag (`MediaStore.IS_FAVORITE`, Android 11+) - picked. The flag stays on the photo after a reinstall, other gallery apps see it, and the app needs no new database. `MANAGE_MEDIA` is already granted, so Android shows no confirmation dialog.
- Own app database, like the local persons store - not picked. Favourites are lost on uninstall and other apps cannot see them.

## Design

- `LocalFavouritesService` (new file) loads the local IDs of all favourite assets with a `photo_manager` filter on `is_favorite = 1`, keeps them in memory, and sets the flag with `PhotoManager.editor.android.favoriteAsset`. After a change it fires `LocalPhotosUpdatedEvent`.
- `FavoritesService` sends `isFavorite`, `isFavoriteCache`, `addToFavorites` and `removeFromFavorites` to the local service in local gallery mode. The existing heart button in the viewer and the heart badge on thumbnails then work unchanged.
- The viewer shows the heart button for local files in local gallery mode on Android 11+.
- The Albums tab shows a "Favourites" tile first in the albums section, in grid and list view, for every sort order. The tile shows only when there is at least one favourite. It opens a new `LocalFavouritesPage` gallery.

## Not included

- Favouriting several photos at once from the selection bar.
