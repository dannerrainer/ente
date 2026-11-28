import "package:ente_components/ente_components.dart";
import "package:ente_strings/ente_strings.dart";
import "package:logging/logging.dart";
import "package:material_ui/material_ui.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/models/selected_files.dart";
import "package:photos/services/dcim_folders_service.dart";
import "package:photos/ui/collections/device/move_to_dcim_album.dart";
import "package:photos/ui/notification/toast.dart";

final _logger = Logger("CopyToDcimAlbum");

enum MoveOrCopy { move, copy }

Future<MoveOrCopy?> askMoveOrCopy(BuildContext context) {
  return showBottomSheetComponent<MoveOrCopy>(
    context: context,
    builder: (context) => BottomSheetComponent(
      title: "Move or copy?",
      content: const SizedBox.shrink(),
      actions: [
        ButtonComponent(
          label: "Move",
          onTap: () => Navigator.of(context).pop(MoveOrCopy.move),
        ),
        ButtonComponent(
          label: "Copy",
          variant: ButtonComponentVariant.secondary,
          onTap: () => Navigator.of(context).pop(MoveOrCopy.copy),
        ),
        ButtonComponent(
          label: context.strings.cancel,
          variant: ButtonComponentVariant.neutral,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}

/// Copies the selected files into the DCIM album at [targetPath]. A new
/// album is created when no device folder has this path yet.
Future<void> copyToDcimAlbum(
  BuildContext context,
  SelectedFiles selectedFiles,
  String targetPath,
) async {
  final albumName = dcimAlbumName(targetPath) ?? targetPath;
  final assets = await assetsOutsideFolder(selectedFiles, targetPath);
  final albumPathID = await _devicePathID(targetPath);
  final album = albumPathID == null
      ? null
      : await AssetPathEntity.fromId(albumPathID);
  if (!context.mounted) return;
  if (assets.isEmpty) {
    selectedFiles.clearAll();
    showShortToast(context, "Already in $albumName");
    return;
  }

  var failed = 0;
  for (final asset in assets) {
    try {
      if (album != null) {
        await PhotoManager.editor.copyAssetToPath(
          asset: asset,
          pathEntity: album,
        );
      } else {
        await _saveCopy(asset, targetPath);
      }
    } catch (e, s) {
      _logger.severe("Could not copy ${asset.id} to $targetPath", e, s);
      failed++;
    }
  }
  if (!context.mounted) return;
  if (failed == assets.length) {
    showShortToast(context, "Could not copy photos");
    return;
  }

  selectedFiles.clearAll();
  await rescanDeviceFolders(context);
  if (!context.mounted) return;
  showShortToast(
    context,
    failed == 0
        ? "Copied to $albumName"
        : "Copied to $albumName, $failed could not be copied",
  );
}

Future<String?> _devicePathID(String targetPath) async {
  final paths = await DcimFoldersService.instance.dcimAlbumPaths();
  for (final entry in paths.entries) {
    if (isSameFolder(entry.value, targetPath)) return entry.key;
  }
  return null;
}

Future<void> _saveCopy(AssetEntity asset, String targetPath) async {
  final file = await asset.originFile;
  if (file == null) throw StateError("No file for asset ${asset.id}");
  final relativePath = targetPath.endsWith("/")
      ? targetPath.substring(0, targetPath.length - 1)
      : targetPath;
  if (asset.type == AssetType.video) {
    await PhotoManager.editor.saveVideo(
      file,
      title: asset.title,
      relativePath: relativePath,
      creationDate: asset.createDateTime,
    );
  } else {
    await PhotoManager.editor.saveImageWithPath(
      file.path,
      title: asset.title,
      relativePath: relativePath,
      creationDate: asset.createDateTime,
    );
  }
}
