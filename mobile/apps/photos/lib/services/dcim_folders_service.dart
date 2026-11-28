import "package:logging/logging.dart";
import "package:photo_manager/photo_manager.dart";
import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";

/// Tells which device folders are stored below the DCIM folder.
class DcimFoldersService {
  DcimFoldersService._();

  static final instance = DcimFoldersService._();

  final _logger = Logger("DcimFoldersService");

  // A device path is one folder, so one file tells where all its files are.
  final Map<String, String> _relativePathByPathID = {};

  Future<Map<String, String>> _relativePaths() async {
    final sampleLocalIDs = await FilesDB.instance
        .getSampleLocalIDPerDevicePath();
    for (final entry in sampleLocalIDs.entries) {
      if (_relativePathByPathID.containsKey(entry.key)) continue;
      try {
        final asset = await AssetEntity.fromId(entry.value);
        if (asset == null) continue;
        _relativePathByPathID[entry.key] = asset.relativePath ?? "";
      } catch (e, s) {
        _logger.warning(
          "Could not read path of device folder ${entry.key}",
          e,
          s,
        );
      }
    }
    return {
      for (final pathID in sampleLocalIDs.keys)
        if (_relativePathByPathID[pathID] != null)
          pathID: _relativePathByPathID[pathID]!,
    };
  }

  /// Device folders anywhere below a DCIM folder.
  Future<Set<String>> dcimPathIDs() async {
    final relativePaths = await _relativePaths();
    return relativePaths.entries
        .where((e) => "/${e.value}/".toLowerCase().contains("/dcim/"))
        .map((e) => e.key)
        .toSet();
  }

  /// Local IDs of all device files below a DCIM folder.
  Future<Set<String>> dcimLocalIDs() async {
    return FilesDB.instance.getLocalIDsInDevicePaths(await dcimPathIDs());
  }

  /// Device folders at any depth below `DCIM/`, with their relative path.
  Future<Map<String, String>> dcimAlbumPaths() async {
    final relativePaths = await _relativePaths();
    return {
      for (final entry in relativePaths.entries)
        if (dcimAlbumName(entry.value) != null) entry.key: entry.value,
    };
  }
}

/// The path below `DCIM/` (e.g. `Trips/Rome`) if [relativePath] is a folder
/// inside DCIM, else null.
String? dcimAlbumName(String relativePath) {
  final segments = relativePath.split("/").where((s) => s.isNotEmpty).toList();
  if (segments.length < 2 || segments.first.toLowerCase() != "dcim") {
    return null;
  }
  return segments.skip(1).join("/");
}
