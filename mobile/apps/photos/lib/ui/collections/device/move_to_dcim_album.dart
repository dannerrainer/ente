import "dart:io";

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/core/constants.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";
import "package:photos/events/local_photos_updated_event.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/services/dcim_folders_service.dart";
import "package:photos/services/sync/local_sync_service.dart";
import "package:photos/ui/collections/device/copy_to_dcim_album.dart";
import "package:photos/ui/notification/toast.dart";
import "package:photos/utils/device_info.dart";
import "package:photos/utils/dialog_util.dart";

final _logger = Logger("MoveToDcimAlbum");

/// Android 11 is the first version that can move media files in place.
Future<bool> canMoveToDcimAlbum() async =>
    Platform.isAndroid && !await isAndroidSDKVersionLowerThan(android11SDKINT);

/// Lets the user pick a DCIM album, then moves the selected files into it.
/// With [offerCopy], the user can also copy the files.
Future<void> showMoveToDcimAlbumSheet(
  BuildContext context,
  SelectedFiles selectedFiles, {
  bool offerCopy = false,
}) async {
  final albumPaths = await _dcimAlbumRelativePaths();
  if (!context.mounted) return;
  final target = await showBottomSheetComponent<_MoveTarget>(
    context: context,
    builder: (_) => _PickDcimAlbumSheet(albumPaths: albumPaths),
  );
  if (target == null || !context.mounted) return;
  String? targetPath = target.relativePath;
  if (targetPath == null) {
    final name = await showBottomSheetComponent<String>(
      context: context,
      builder: (_) => const _DcimAlbumNameSheet(),
    );
    if (name == null || !context.mounted) return;
    targetPath = albumPaths.firstWhere(
      (path) => dcimAlbumName(path)!.toLowerCase() == name.toLowerCase(),
      orElse: () => "DCIM/$name/",
    );
  }
  if (offerCopy) {
    final choice = await askMoveOrCopy(context);
    if (choice == null || !context.mounted) return;
    if (choice == MoveOrCopy.copy) {
      await copyToDcimAlbum(context, selectedFiles, targetPath);
      return;
    }
  }
  await _moveFiles(context, selectedFiles, targetPath);
}

Future<List<String>> _dcimAlbumRelativePaths() async {
  final paths = await DcimFoldersService.instance.dcimAlbumPaths();
  final byLowerCasePath = <String, String>{};
  for (final path in paths.values) {
    byLowerCasePath.putIfAbsent(_normalize(path).toLowerCase(), () => path);
  }
  return byLowerCasePath.values.toList()..sort(
    (a, b) => dcimAlbumName(
      a,
    )!.toLowerCase().compareTo(dcimAlbumName(b)!.toLowerCase()),
  );
}

String _normalize(String relativePath) =>
    relativePath.split("/").where((s) => s.isNotEmpty).join("/");

bool isSameFolder(String relativePath, String otherRelativePath) =>
    _normalize(relativePath).toLowerCase() ==
    _normalize(otherRelativePath).toLowerCase();

/// Device assets of the selected files that are not in [targetPath] yet.
Future<List<AssetEntity>> assetsOutsideFolder(
  SelectedFiles selectedFiles,
  String targetPath,
) async {
  final assets = await Future.wait(
    selectedFiles.files
        .map((file) => file.localID)
        .nonNulls
        .toSet()
        .map(AssetEntity.fromId),
  );
  return assets.nonNulls
      .where((asset) => !isSameFolder(asset.relativePath ?? "", targetPath))
      .toList();
}

/// Scans all device folders again, with a progress dialog.
Future<void> rescanDeviceFolders(BuildContext context) async {
  final dialog = createProgressDialog(context, context.strings.pleaseWait);
  await dialog.show();
  try {
    await LocalSyncService.instance.syncAll();
  } catch (e, s) {
    _logger.severe("Local re-scan failed", e, s);
  } finally {
    await dialog.hide();
  }
}

Future<void> _moveFiles(
  BuildContext context,
  SelectedFiles selectedFiles,
  String targetPath,
) async {
  final albumName = dcimAlbumName(targetPath) ?? targetPath;
  final assetsToMove = await assetsOutsideFolder(selectedFiles, targetPath);
  if (!context.mounted) return;
  if (assetsToMove.isEmpty) {
    selectedFiles.clearAll();
    showShortToast(context, "Already in $albumName");
    return;
  }

  bool moved;
  try {
    moved = await PhotoManager.editor.android.moveAssetsToPath(
      entities: assetsToMove,
      targetPath: targetPath,
    );
  } catch (e, s) {
    _logger.severe("Could not move files to $targetPath", e, s);
    moved = false;
  }
  if (!context.mounted) return;
  if (!moved) {
    showShortToast(context, "Could not move photos");
    return;
  }

  selectedFiles.clearAll();
  final dialog = createProgressDialog(context, context.strings.pleaseWait);
  await dialog.show();
  try {
    await _updateMovedFiles(
      assetsToMove.map((asset) => asset.id).toSet(),
      targetPath,
    );
  } catch (e, s) {
    _logger.severe("Could not update moved files", e, s);
  } finally {
    await dialog.hide();
  }
  if (!context.mounted) return;
  showShortToast(
    context,
    context.strings.movedSuccessfullyTo(albumName: albumName),
  );
}

/// Points the moved files to their new device folder. The quick local sync
/// does not see a move, because a move keeps the file dates.
Future<void> _updateMovedFiles(Set<String> movedIDs, String targetPath) async {
  await LocalSyncService.instance.refreshDeviceFolders();
  final targetPathID = await _devicePathIDOf(targetPath);
  if (targetPathID == null) {
    _logger.warning("No device folder for $targetPath, scanning all folders");
    await LocalSyncService.instance.syncAll();
    return;
  }
  final mapping = await FilesDB.instance.getDevicePathIDToLocalIDMap();
  final oldMapping = {
    for (final entry in mapping.entries)
      if (entry.key != targetPathID)
        entry.key: entry.value.intersection(movedIDs),
  }..removeWhere((_, localIDs) => localIDs.isEmpty);
  await FilesDB.instance.deletePathIDToLocalIDMapping(oldMapping);
  await FilesDB.instance.insertPathIDToLocalIDMapping({targetPathID: movedIDs});
  Bus.instance.fire(
    LocalPhotosUpdatedEvent(const [], source: "moveToDcimAlbum"),
  );
}

Future<String?> _devicePathIDOf(String relativePath) async {
  final folderName = _normalize(relativePath).split("/").last.toLowerCase();
  final paths = await PhotoManager.getAssetPathList(hasAll: false);
  for (final path in paths) {
    if (path.name.toLowerCase() != folderName) continue;
    final firstAssets = await path.getAssetListPaged(page: 0, size: 1);
    if (firstAssets.isNotEmpty &&
        isSameFolder(firstAssets.first.relativePath ?? "", relativePath)) {
      return path.id;
    }
  }
  return null;
}

class _MoveTarget {
  // Null means a new album.
  final String? relativePath;

  const _MoveTarget(this.relativePath);
}

class _PickDcimAlbumSheet extends StatelessWidget {
  final List<String> albumPaths;

  const _PickDcimAlbumSheet({required this.albumPaths});

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final colors = context.componentColors;
    return BottomSheetComponent(
      title: strings.moveToAlbum,
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MenuComponent(
                title: strings.newAlbum,
                leading: HugeIcon(
                  icon: HugeIcons.strokeRoundedAdd01,
                  size: 18,
                  color: colors.primary,
                ),
                onTap: () async =>
                    Navigator.of(context).pop(const _MoveTarget(null)),
              ),
              for (final path in albumPaths) ...[
                const SizedBox(height: 8),
                MenuComponent(
                  title: dcimAlbumName(path)!,
                  leading: HugeIcon(
                    icon: HugeIcons.strokeRoundedFolder01,
                    size: 18,
                    color: colors.textLight,
                  ),
                  onTap: () async =>
                      Navigator.of(context).pop(_MoveTarget(path)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DcimAlbumNameSheet extends StatefulWidget {
  const _DcimAlbumNameSheet();

  @override
  State<_DcimAlbumNameSheet> createState() => _DcimAlbumNameSheetState();
}

class _DcimAlbumNameSheetState extends State<_DcimAlbumNameSheet> {
  final _controller = TextEditingController();

  String get _name => _controller.text.trim();

  bool get _isValidName =>
      _name.isNotEmpty && !_name.contains("/") && _name != "." && _name != "..";

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_isValidName) return;
    Navigator.of(context).pop(_name);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final hasSlash = _name.contains("/");
    return BottomSheetComponent(
      title: strings.newAlbum,
      isKeyboardAware: true,
      content: TextInputComponent(
        controller: _controller,
        hintText: strings.enterAlbumName,
        autofocus: true,
        isClearable: true,
        textCapitalization: TextCapitalization.sentences,
        message: hasSlash ? "A name cannot contain /" : null,
        messageType: TextInputComponentMessageType.error,
        onSubmit: (_) => _submit(),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        ButtonComponent(
          label: strings.moveToAlbum,
          isDisabled: !_isValidName,
          onTap: () async => _submit(),
        ),
      ],
    );
  }
}
