import "package:material_ui/material_ui.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/db/files_db.dart";
import "package:photos/events/files_updated_event.dart";
import "package:photos/events/local_photos_updated_event.dart";
import "package:photos/models/file/file.dart";
import "package:photos/models/file_load_result.dart";
import "package:photos/models/gallery_type.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/services/local_favourites_service.dart";
import "package:photos/ui/viewer/actions/file_selection_overlay_bar.dart";
import "package:photos/ui/viewer/gallery/gallery.dart";
import "package:photos/ui/viewer/gallery/gallery_app_bar_widget.dart";
import "package:photos/ui/viewer/gallery/state/gallery_boundaries_provider.dart";
import "package:photos/ui/viewer/gallery/state/gallery_files_inherited_widget.dart";
import "package:photos/ui/viewer/gallery/state/selection_state.dart";

const localFavouritesTitle = "Favorites";

/// Newest favourite first.
Future<List<EnteFile>> loadLocalFavouriteFiles() async {
  await LocalFavouritesService.instance.init();
  final ids = LocalFavouritesService.instance.favouriteLocalIDs;
  if (ids.isEmpty) return [];
  final files = await FilesDB.instance.getLocalFiles(
    ids.toList(),
    dedupeByLocalID: true,
  );
  files.sort((a, b) => (b.creationTime ?? 0).compareTo(a.creationTime ?? 0));
  return files;
}

class LocalFavouritesPage extends StatelessWidget {
  final _selectedFiles = SelectedFiles();

  LocalFavouritesPage({super.key});

  Future<FileLoadResult> _loadFiles(
    int creationStartTime,
    int creationEndTime, {
    int? limit,
    bool? asc,
  }) async {
    var files = (await loadLocalFavouriteFiles()).where((file) {
      final time = file.creationTime ?? 0;
      return time >= creationStartTime && time <= creationEndTime;
    }).toList();
    if (asc ?? false) files = files.reversed.toList();
    final hasMore = limit != null && files.length > limit;
    return FileLoadResult(hasMore ? files.sublist(0, limit) : files, hasMore);
  }

  @override
  Widget build(BuildContext context) {
    final appBar = GalleryAppBarWidget.sliverConfig(
      GalleryType.searchResults,
      localFavouritesTitle,
      _selectedFiles,
    );
    return GalleryBoundariesProvider(
      child: GalleryFilesState(
        child: Scaffold(
          body: SelectionState(
            selectedFiles: _selectedFiles,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Gallery(
                  appBar: appBar,
                  asyncLoader: _loadFiles,
                  reloadEvent: Bus.instance.on<LocalPhotosUpdatedEvent>(),
                  removalEventTypes: const {
                    EventType.deletedFromDevice,
                    EventType.deletedFromEverywhere,
                    EventType.hide,
                  },
                  tagPrefix: "local_favourites",
                  galleryType: GalleryType.homepage,
                  selectedFiles: _selectedFiles,
                ),
                FileSelectionOverlayBar(GalleryType.homepage, _selectedFiles),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
