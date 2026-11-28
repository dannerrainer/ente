import "package:photos/db/files_db.dart";
import "package:photos/db/ml/base.dart";
import "package:photos/db/ml/cluster_centroid_vector_db.dart";
import "package:photos/db/ml/db.dart";
import "package:photos/db/offline_files_db.dart";
import "package:photos/models/file/file.dart";
import "package:photos/service_locator.dart";
import "package:photos/services/entity_service.dart";
import "package:photos/services/machine_learning/face_ml/face_clustering/face_clustering.dart";
import "package:photos/services/machine_learning/face_ml/feedback/face_distances.dart";
import "package:photos/services/machine_learning/face_ml/person/local_person_store.dart";
import "package:photos/services/search_service.dart";

// Upstream turns off persons in local gallery mode. This fork keeps them.
bool get localGalleryHasNoPersons => false;

IMLDataDB<int> get personMLDataDB =>
    isLocalGalleryMode ? MLDataDB.localGalleryInstance : MLDataDB.instance;

EntityService get personEntityService =>
    isLocalGalleryMode ? LocalPersonStore.instance : entityService;

FaceClustering get faceClusteringForMode => isLocalGalleryMode
    ? FaceClustering.localGalleryInstance
    : FaceClustering.instance;

FaceDistances get faceDistancesForMode => isLocalGalleryMode
    ? FaceDistances.localGalleryInstance
    : FaceDistances.instance;

ClusterCentroidVectorDB get clusterCentroidVectorDBForMode => isLocalGalleryMode
    ? ClusterCentroidVectorDB.localGalleryInstance
    : ClusterCentroidVectorDB.instance;

Future<Map<int, int>> fileIdToCreationTimeForMode() async {
  if (!isLocalGalleryMode) {
    return FilesDB.instance.getFileIDToCreationTime();
  }
  final files = await filesByMlFileIdForMode();
  return {
    for (final entry in files.entries)
      if (entry.value.creationTime != null)
        entry.key: entry.value.creationTime!,
  };
}

/// Maps the file IDs used in ML data (uploaded IDs, or local int IDs in local gallery mode) to files.
Future<Map<int, EnteFile>> filesByMlFileIdForMode() async {
  final files = await SearchService.instance.getAllFilesForSearch();
  final result = <int, EnteFile>{};
  if (!isLocalGalleryMode) {
    for (final file in files) {
      final uploadedID = file.uploadedFileID;
      if (uploadedID != null && uploadedID != -1) {
        result.putIfAbsent(uploadedID, () => file);
      }
    }
    return result;
  }
  final filesByLocalID = <String, EnteFile>{};
  for (final file in files) {
    final localID = file.localID;
    if (localID != null && localID.isNotEmpty) {
      filesByLocalID.putIfAbsent(localID, () => file);
    }
  }
  final localIntIDs = await OfflineFilesDB.instance.getLocalIntIdsForLocalIds(
    filesByLocalID.keys,
  );
  localIntIDs.forEach((localID, localIntID) {
    result[localIntID] = filesByLocalID[localID]!;
  });
  return result;
}

Future<int?> mlFileIdForMode(EnteFile file) async {
  if (!isLocalGalleryMode) {
    return file.uploadedFileID;
  }
  final localID = file.localID;
  if (localID == null || localID.isEmpty) {
    return null;
  }
  final ids = await OfflineFilesDB.instance.getLocalIntIdsForLocalIds([
    localID,
  ]);
  return ids[localID];
}

Future<Map<EnteFile, int>> mlFileIdsForFiles(Iterable<EnteFile> files) async {
  final result = Map<EnteFile, int>.identity();
  if (!isLocalGalleryMode) {
    for (final file in files) {
      final uploadedID = file.uploadedFileID;
      if (uploadedID != null) result[file] = uploadedID;
    }
    return result;
  }
  final localIDs = [
    for (final file in files)
      if (file.localID != null && file.localID!.isNotEmpty) file.localID!,
  ];
  final ids = await OfflineFilesDB.instance.getLocalIntIdsForLocalIds(localIDs);
  for (final file in files) {
    final id = ids[file.localID];
    if (id != null) result[file] = id;
  }
  return result;
}

int faceCropKey(EnteFile file) =>
    file.uploadedFileID ?? file.generatedID ?? file.hashCode;
