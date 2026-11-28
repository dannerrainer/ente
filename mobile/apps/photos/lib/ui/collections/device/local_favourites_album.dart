import "package:ente_pure_utils/ente_pure_utils.dart";
import "package:flutter/widgets.dart";
import "package:photos/models/device_collection.dart";
import "package:photos/service_locator.dart";
import "package:photos/services/local_favourites_service.dart";
import "package:photos/ui/viewer/gallery/local_favourites_page.dart";

const _localFavouritesCollectionID = "local_favourites";

bool isLocalFavouritesCollection(DeviceCollection collection) =>
    collection.id == _localFavouritesCollectionID;

/// A Favorites album for the Albums tab, or null if there are no favourites.
Future<DeviceCollection?> loadLocalFavouritesCollection() async {
  if (!isLocalGalleryMode) return null;
  await LocalFavouritesService.instance.reload();
  final files = await loadLocalFavouriteFiles();
  if (files.isEmpty) return null;
  return DeviceCollection(
    _localFavouritesCollectionID,
    localFavouritesTitle,
    count: files.length,
    thumbnail: files.first,
  );
}

void moveLocalFavouritesFirst(List<DeviceCollection> collections) {
  final index = collections.indexWhere(isLocalFavouritesCollection);
  if (index > 0) collections.insert(0, collections.removeAt(index));
}

void openLocalFavourites(BuildContext context) =>
    routeToPage(context, LocalFavouritesPage(), useFadeTransition: true);
