import "dart:io";

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/core/constants.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/services/dcim_folders_service.dart";
import "package:photos/services/sync/local_sync_service.dart";
import "package:photos/ui/notification/toast.dart";
import "package:photos/utils/device_info.dart";
import "package:photos/utils/dialog_util.dart";

final _logger = Logger("MoveToDcimAlbum");

/// Android 11 is the first version that can move media files in place.
Future<bool> canMoveToDcimAlbum() async =>
    Platform.isAndroid && !await isAndroidSDKVersionLowerThan(android11SDKINT);

/// Lets the user pick a DCIM album, then moves the selected files into it.
Future<void> showMoveToDcimAlbumSheet(
  BuildContext context,
  SelectedFiles selectedFiles,
) async {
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

Future<void> _moveFiles(
  BuildContext context,
  SelectedFiles selectedFiles,
  String targetPath,
) async {
  final albumName = dcimAlbumName(targetPath) ?? targetPath;
  final normalizedTarget = _normalize(targetPath).toLowerCase();
  final assets = await Future.wait(
    selectedFiles.files
        .map((file) => file.localID)
        .nonNulls
        .toSet()
        .map(AssetEntity.fromId),
  );
  final assetsToMove = assets.nonNulls
      .where(
        (asset) =>
            _normalize(asset.relativePath ?? "").toLowerCase() !=
            normalizedTarget,
      )
      .toList();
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
    // A full scan also removes the old folder of each moved file.
    await LocalSyncService.instance.syncAll();
  } catch (e, s) {
    _logger.severe("Local re-scan after move failed", e, s);
  } finally {
    await dialog.hide();
  }
  if (!context.mounted) return;
  showShortToast(
    context,
    context.strings.movedSuccessfullyTo(albumName: albumName),
  );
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
