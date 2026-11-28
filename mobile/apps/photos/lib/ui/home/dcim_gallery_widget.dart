import "package:flutter/material.dart";
import "package:logging/logging.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/core/configuration.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";
import "package:photos/events/files_updated_event.dart";
import "package:photos/events/local_photos_updated_event.dart";
import "package:photos/models/file_load_result.dart";
import "package:photos/models/gallery_type.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/ui/home/status_bar_widget.dart";
import "package:photos/ui/viewer/actions/file_selection_overlay_bar.dart";
import "package:photos/ui/viewer/gallery/gallery.dart";
import "package:photos/ui/viewer/gallery/state/gallery_boundaries_provider.dart";
import "package:photos/ui/viewer/gallery/state/gallery_files_inherited_widget.dart";
import "package:photos/ui/viewer/gallery/state/selection_state.dart";

/// Shows all device photos that are stored below the DCIM folder.
class DcimGalleryWidget extends StatelessWidget {
  final SelectedFiles selectedFiles;

  const DcimGalleryWidget({required this.selectedFiles, super.key});

  static final _logger = Logger("DcimGalleryWidget");

  // A device path is one folder, so one file tells where all its files are.
  static final Map<String, bool> _isDcimPathByPathID = {};

  static Future<Set<String>> _dcimPathIDs() async {
    final sampleLocalIDs = await FilesDB.instance
        .getSampleLocalIDPerDevicePath();
    for (final entry in sampleLocalIDs.entries) {
      if (_isDcimPathByPathID.containsKey(entry.key)) continue;
      try {
        final asset = await AssetEntity.fromId(entry.value);
        if (asset == null) continue;
        final relativePath = "/${asset.relativePath ?? ""}/".toLowerCase();
        _isDcimPathByPathID[entry.key] = relativePath.contains("/dcim/");
      } catch (e, s) {
        _logger.warning(
          "Could not read path of device folder ${entry.key}",
          e,
          s,
        );
      }
    }
    return sampleLocalIDs.keys
        .where((pathID) => _isDcimPathByPathID[pathID] ?? false)
        .toSet();
  }

  Future<FileLoadResult> _loadFiles(
    int creationStartTime,
    int creationEndTime, {
    int? limit,
    bool? asc,
  }) async {
    final pathIDs = await _dcimPathIDs();
    return FilesDB.instance.getFilesInDevicePaths(
      pathIDs,
      Configuration.instance.getUserID(),
      creationStartTime,
      creationEndTime,
      limit: limit,
      asc: asc,
    );
  }

  @override
  Widget build(BuildContext context) {
    final gallery = Gallery(
      asyncLoader: _loadFiles,
      reloadEvent: Bus.instance.on<LocalPhotosUpdatedEvent>(),
      removalEventTypes: const {
        EventType.deletedFromDevice,
        EventType.deletedFromEverywhere,
        EventType.hide,
      },
      tagPrefix: "dcim_gallery",
      selectedFiles: selectedFiles,
      header: const StatusBarWidget(),
      footer: const SizedBox(height: 160),
      galleryType: GalleryType.homepage,
    );
    return GalleryBoundariesProvider(
      child: GalleryFilesState(
        child: SelectionState(
          selectedFiles: selectedFiles,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              gallery,
              FileSelectionOverlayBar(GalleryType.homepage, selectedFiles),
            ],
          ),
        ),
      ),
    );
  }
}
