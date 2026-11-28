import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/material.dart";
import "package:photos/core/configuration.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";
import "package:photos/events/files_updated_event.dart";
import "package:photos/events/local_photos_updated_event.dart";
import "package:photos/models/file_load_result.dart";
import "package:photos/models/gallery_type.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/services/dcim_folders_service.dart";
import "package:photos/ui/collections/device/move_to_dcim_album.dart";
import "package:photos/ui/components/bottom_action_bar/selection_action_sheet.dart";
import "package:photos/ui/home/header_widget.dart";
import "package:photos/ui/viewer/actions/file_selection_overlay_bar.dart";
import "package:photos/ui/viewer/gallery/gallery.dart";
import "package:photos/ui/viewer/gallery/state/gallery_boundaries_provider.dart";
import "package:photos/ui/viewer/gallery/state/gallery_files_inherited_widget.dart";
import "package:photos/ui/viewer/gallery/state/selection_state.dart";

/// Shows all device photos that are stored below the DCIM folder.
class DcimGalleryWidget extends StatefulWidget {
  final SelectedFiles selectedFiles;

  const DcimGalleryWidget({required this.selectedFiles, super.key});

  @override
  State<DcimGalleryWidget> createState() => _DcimGalleryWidgetState();
}

class _DcimGalleryWidgetState extends State<DcimGalleryWidget> {
  late final Future<bool> _canMove = canMoveToDcimAlbum();

  Future<FileLoadResult> _loadFiles(
    int creationStartTime,
    int creationEndTime, {
    int? limit,
    bool? asc,
  }) async {
    final pathIDs = await DcimFoldersService.instance.dcimPathIDs();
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
      selectedFiles: widget.selectedFiles,
      header: const HeaderWidget(showGetStartedBanner: false, title: "DCIM"),
      footer: const SizedBox(height: 160),
      galleryType: GalleryType.homepage,
    );
    return GalleryBoundariesProvider(
      child: GalleryFilesState(
        child: SelectionState(
          selectedFiles: widget.selectedFiles,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              gallery,
              FutureBuilder<bool>(
                future: _canMove,
                builder: (context, snapshot) => FileSelectionOverlayBar(
                  GalleryType.homepage,
                  widget.selectedFiles,
                  extraActions: [
                    if (snapshot.data ?? false)
                      SelectionSheetAction(
                        hugeIcon: HugeIcons.strokeRoundedFolderTransfer,
                        labelText: context.strings.moveToAlbum,
                        onTap: () => showMoveToDcimAlbumSheet(
                          context,
                          widget.selectedFiles,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
