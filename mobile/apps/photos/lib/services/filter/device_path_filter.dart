import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";
import "package:photos/models/file/file.dart";

/// Leaves out the files that are stored in one of the device folders [pathIDs].
Future<List<EnteFile>> withoutFilesInDevicePaths(
  List<EnteFile> files,
  Set<String> pathIDs,
) async {
  if (pathIDs.isEmpty) return files;
  final excludedLocalIDs = await FilesDB.instance.getLocalIDsInDevicePaths(
    pathIDs,
  );
  return files
      .where((file) => !excludedLocalIDs.contains(file.localID))
      .toList();
}
