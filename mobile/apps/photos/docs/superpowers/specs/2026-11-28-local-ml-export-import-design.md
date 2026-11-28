# Local ML data export and import

Move face data, local person names and feedback to a new device without an Ente account. The photos move separately with FolderSync.

Depends on local-only person names (persons stored as `cgroup` entities in the local DB only, no server call).

## Problem

In local gallery mode, `OfflineFilesDB.getOrCreateLocalIntId` gives each photo a number based on the Android media ID. A new device gives new media IDs, so all numbers change. Face IDs contain this number (`getFileIdFromFaceId`). Faces, clusters, embeddings and persons all point to it.

## Stable file key

Identify a photo by `relative folder path + file name + file size`. FolderSync keeps folder and file names.

## Export

Write one zip file:

- `ente.ml.offline.db` (faces, clusters, cluster-person mapping, not-person feedback, CLIP, pets).
- The local `cgroup` entities (names, assigned clusters, rejected faces, ignored people).
- A table `local_int_id -> stable key` for all indexed photos.
- A format version and the ML versions of faces and CLIP.

## Import

Run it before the new device starts indexing. Stop ML indexing during the import.

1. Read the zip and check the format version and ML versions.
2. Compute the stable key for each local photo on the new device and get its new `local_int_id`.
3. Build a map `old id -> new id`. Skip keys that are missing or that match more than one photo.
4. Rewrite the file IDs and face IDs in all ML tables and in the person entities. Drop rows for unmatched photos.
5. Write the result into the local ML DB and the entity DB.
6. Rebuild the derived data: the usearch vector DBs (CLIP, cluster centroids), the cluster summaries and the face thumbnail cache.
7. Start indexing again. Unmatched and new photos are indexed as usual.

## Limits

- Renamed or moved photos lose their faces and are indexed again.
- Photos with the same path, name and size are skipped.
- An import on a device with existing ML data mixes two data sets. Ask the user to clear it first or refuse the import.

## UI

Two entries in the ML settings: "Export face data" (share sheet) and "Import face data" (file picker).
