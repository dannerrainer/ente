import "package:photo_manager/photo_manager.dart";
import "package:photos/models/file/file.dart";

/// The MediaStore folder of [source], for saving an edited copy next to it.
/// Null means that the system default folder has to be used.
Future<String?> editedCopyFolder(EnteFile source) async {
  final asset = await source.getAsset;
  if (asset == null) return null;
  return writableMediaFolder(
    asset.relativePath,
    isVideo: asset.type == AssetType.video,
  );
}

/// Android rejects media inserts outside of these top-level folders.
String? writableMediaFolder(String? relativePath, {required bool isVideo}) {
  final segments = (relativePath ?? "").split("/").where((s) => s.isNotEmpty);
  if (segments.isEmpty) return null;
  final allowed = {"DCIM", "Pictures", if (isVideo) "Movies"};
  return allowed.contains(segments.first) ? segments.join("/") : null;
}
