import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/foundation.dart";
import "package:material_ui/material_ui.dart";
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
import "package:photos/ui/home/exclude_albums_filter.dart";
import "package:photos/ui/home/gallery_mode_title.dart";
import "package:photos/ui/home/header_widget.dart";
import "package:photos/ui/home/home_gallery_widget.dart";
import "package:photos/ui/viewer/actions/file_selection_overlay_bar.dart";
import "package:photos/ui/viewer/gallery/gallery.dart";
import "package:photos/ui/viewer/gallery/state/gallery_boundaries_provider.dart";
import "package:photos/ui/viewer/gallery/state/gallery_files_inherited_widget.dart";
import "package:photos/ui/viewer/gallery/state/selection_state.dart";

/// Shows all device photos that are stored below the DCIM folder. The title
/// switches to all photos, as the Home tab shows them.
class DcimGalleryWidget extends StatefulWidget {
  final SelectedFiles selectedFiles;

  const DcimGalleryWidget({required this.selectedFiles, super.key});

  @override
  State<DcimGalleryWidget> createState() => _DcimGalleryWidgetState();
}

class _DcimGalleryWidgetState extends State<DcimGalleryWidget> {
  // Static, so the filter stays until the app closes.
  static Set<String> _excludedPathIDs = {};

  var _dcimGalleryKey = GlobalKey<GalleryState>();
  var _allGalleryKey = GlobalKey<GalleryState>();
  bool _canMove = false;
  bool _showAll = false;
  int? _dateToJumpTo;

  @override
  void initState() {
    super.initState();
    canMoveToDcimAlbum().then((canMove) {
      if (mounted) setState(() => _canMove = canMove);
    });
  }

  void _setShowAll(bool showAll) {
    if (showAll == _showAll) return;
    final topDate = _topVisibleDate();
    widget.selectedFiles.clearAll();
    setState(() {
      _showAll = showAll;
      _dateToJumpTo = topDate;
    });
  }

  int? _topVisibleDate() => (_showAll ? _allGalleryKey : _dcimGalleryKey)
      .currentState
      ?.topVisibleCreationTime();

  Future<void> _pickExcludedAlbums() async {
    final albums = await loadExcludableAlbums(onlyDcim: !_showAll);
    if (!mounted) return;
    final excluded = await showBottomSheetComponent<Set<String>>(
      context: context,
      builder: (_) =>
          ExcludeAlbumsSheet(albums: albums, excludedPathIDs: _excludedPathIDs),
    );
    if (excluded == null || !mounted) return;
    if (setEquals(excluded, _excludedPathIDs)) return;
    final topDate = _topVisibleDate();
    widget.selectedFiles.clearAll();
    setState(() {
      _excludedPathIDs = excluded;
      _dateToJumpTo = topDate;
      // A new key loads the gallery again with the new filter.
      _dcimGalleryKey = GlobalKey<GalleryState>();
      _allGalleryKey = GlobalKey<GalleryState>();
    });
  }

  Future<FileLoadResult> _loadFiles(
    int creationStartTime,
    int creationEndTime, {
    int? limit,
    bool? asc,
  }) async {
    final pathIDs = await DcimFoldersService.instance.dcimPathIDs();
    return FilesDB.instance.getFilesInDevicePaths(
      pathIDs.difference(_excludedPathIDs),
      Configuration.instance.getUserID(),
      creationStartTime,
      creationEndTime,
      limit: limit,
      asc: asc,
    );
  }

  List<SelectionSheetAction> _selectionActions(BuildContext context) => [
    if (_canMove)
      SelectionSheetAction(
        hugeIcon: HugeIcons.strokeRoundedFolderTransfer,
        labelText: context.strings.moveToAlbum,
        onTap: () => showMoveToDcimAlbumSheet(
          context,
          widget.selectedFiles,
          offerCopy: _showAll,
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final title = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        GalleryModeTitle(showAll: _showAll, onChanged: _setShowAll),
        ExcludeAlbumsButton(
          excludedCount: _excludedPathIDs.length,
          onTap: _pickExcludedAlbums,
        ),
      ],
    );
    if (_showAll) {
      return HomeGalleryWidget(
        galleryKey: _allGalleryKey,
        dateToJumpTo: _dateToJumpTo,
        header: HeaderWidget(title: title),
        footer: const SizedBox(height: 160),
        selectedFiles: widget.selectedFiles,
        extraSelectionActions: _selectionActions(context),
        excludedDevicePathIDs: _excludedPathIDs,
      );
    }
    final gallery = Gallery(
      key: _dcimGalleryKey,
      dateToJumpTo: _dateToJumpTo,
      asyncLoader: _loadFiles,
      reloadEvent: Bus.instance.on<LocalPhotosUpdatedEvent>(),
      removalEventTypes: const {
        EventType.deletedFromDevice,
        EventType.deletedFromEverywhere,
        EventType.hide,
      },
      tagPrefix: "dcim_gallery",
      selectedFiles: widget.selectedFiles,
      header: HeaderWidget(showGetStartedBanner: false, title: title),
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
              FileSelectionOverlayBar(
                GalleryType.homepage,
                widget.selectedFiles,
                extraActions: _selectionActions(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
