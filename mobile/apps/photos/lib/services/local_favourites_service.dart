import "dart:io";

import "package:logging/logging.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/core/constants.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/events/local_photos_updated_event.dart";
import "package:photos/models/file/file.dart";
import "package:photos/service_locator.dart";
import "package:photos/utils/device_info.dart";

/// Keeps favourites of the local gallery mode in the Android favourite flag of each photo.
class LocalFavouritesService {
  LocalFavouritesService._();

  static final instance = LocalFavouritesService._();

  final _logger = Logger("LocalFavouritesService");
  final Set<String> _favouriteLocalIDs = {};
  Future<void>? _loading;
  bool _isSupported = false;

  /// The Android favourite flag exists from Android 11.
  bool get isSupported => _isSupported;

  Set<String> get favouriteLocalIDs => Set.unmodifiable(_favouriteLocalIDs);

  Future<void> init() => _loading ??= _load();

  Future<void> reload() => _loading = _load();

  Future<void> _load() async {
    _isSupported =
        Platform.isAndroid &&
        !await isAndroidSDKVersionLowerThan(android11SDKINT);
    if (!_isSupported) return;
    try {
      final filter = AdvancedCustomFilter().addWhereCondition(
        WhereConditionItem.text("${CustomColumns.android.isFavorite} = 1"),
      );
      final paths = await PhotoManager.getAssetPathList(
        onlyAll: true,
        type: RequestType.common,
        filterOption: filter,
      );
      final ids = <String>{};
      if (paths.isNotEmpty) {
        final count = await paths.first.assetCountAsync;
        final assets = await paths.first.getAssetListRange(
          start: 0,
          end: count,
        );
        ids.addAll(assets.map((asset) => asset.id));
      }
      _favouriteLocalIDs
        ..clear()
        ..addAll(ids);
    } catch (e, s) {
      _logger.severe("Could not load favourites", e, s);
    }
  }

  bool isFavourite(EnteFile file) =>
      file.localID != null && _favouriteLocalIDs.contains(file.localID);

  Future<void> setFavourite(EnteFile file, bool favourite) async {
    final localID = file.localID;
    if (!_isSupported || localID == null) {
      throw StateError("Can not favourite this file");
    }
    final asset = await AssetEntity.fromId(localID);
    if (asset == null) {
      throw StateError("Asset $localID not found");
    }
    await PhotoManager.editor.android.favoriteAsset(
      entity: asset,
      favorite: favourite,
    );
    favourite
        ? _favouriteLocalIDs.add(localID)
        : _favouriteLocalIDs.remove(localID);
    Bus.instance.fire(
      LocalPhotosUpdatedEvent([
        file,
      ], source: favourite ? "favoriteAdd" : "favoriteRemove"),
    );
  }
}

bool canFavouriteLocally(EnteFile file) =>
    isLocalGalleryMode &&
    LocalFavouritesService.instance.isSupported &&
    file.localID != null;
