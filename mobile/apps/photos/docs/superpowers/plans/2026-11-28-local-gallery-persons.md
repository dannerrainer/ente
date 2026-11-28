# Local Gallery Persons Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make named persons work fully in local gallery mode without an Ente account: name a cluster, merge clusters into a person, remove faces, ignore people, suggestions, person page, people section, search and file info.

**Architecture:** Persons stay `cgroup` entities (`PersonEntity`), but in local gallery mode they are stored in a new on-device store instead of the server. A new file holds all mode switches (ML DB, entity store, clustering, distances, file ID mapping). Upstream files only swap a hard-wired `MLDataDB.instance` / `uploadedFileID` for a mode helper, or drop a local-mode gate.

**Tech Stack:** Flutter, Dart, `sqlite_async`, existing ML stack (`IMLDataDB<int>`, Rust and Dart backends).

**Spec:** No separate spec. The decisions are in Global Constraints. The later export/import feature is in `docs/superpowers/specs/2026-11-28-local-ml-export-import-design.md` and depends on this plan.

## Global Constraints

- Work on branch `feature/local-face-names` (stacked on `feature/map-heatmap`). Do not push.
- Low upstream conflict: put new logic in new files. Edits in upstream files stay small (swap a call, add a getter, drop a gate). Do not move or reformat upstream code.
- Account mode must behave exactly as before. Every mode switch keeps the old value for account mode.
- Local gallery mode: file IDs in ML data are local int IDs from `OfflineFilesDB` (not `uploadedFileID`). The ML DB is `MLDataDB.localGalleryInstance`.
- Local persons never touch the server: no `EntityGateway` call, no entity key, no `Configuration.getKey()`.
- Local person IDs: `cgroup_local_<uuid v4>` (package `uuid`, already a dependency).
- Out of scope: persons in memories, rewind, home widget, contacts, hierarchical search, person share, export/import.
- Code comments: none, or one short line for a non-obvious "why". Few tests: one test per behavior.
- Run Flutter from `mobile/apps/photos` with `flutter` (no fvm).

## Review Focus

- Switching app mode (account to local and back) while the app runs: the person cache must not show persons of the other mode. Task 3 adds the `AppModeChangedEvent` refresh.
- A local person whose clusters were re-formed by a new clustering run: the person must keep its faces. Task 3 runs `_reconcileClusters` in local mode.
- Face crops for local-only files (no `uploadedFileID`): suggestion and file info screens must not throw on `uploadedFileID!`. Task 5.
- A person with faces removed: new clustering must not put the rejected faces back. Task 3 passes `rejectedFaceIDs` to local clustering.
- Existing test `test/models/ml/face/person_contact_link_test.dart` constructs `PersonService` without `localSettings`. The new getters must not read the mode at construction time.

---

### Task 1: Local person store

**Files:**
- Create: `lib/services/machine_learning/face_ml/person/local_person_store.dart`
- Test: `test/services/machine_learning/local_person_store_test.dart`

**Interfaces:**
- Produces: `class LocalPersonStore extends EntityService` with `static LocalPersonStore get instance` (lazy, built with `ServiceLocator.instance.prefs` and the same `EntityGateway` type the base class needs; the gateway is never called).
- Overrides, all on a own SQLite DB `ente.local_persons.db` (pattern of `OfflineFilesDB`, table `entities(id TEXT PRIMARY KEY, type TEXT NOT NULL, data TEXT NOT NULL, updated_at INTEGER NOT NULL)`):
  - `getEntities`, `getEntity`, `getCertainEntities`
  - `addOrUpdate(type, jsonMap, {id, addWithCustomID, expectedUpdatedAt})`: new ID `cgroup_local_<uuid>` when `id == null`, `updatedAt` = `DateTime.now().microsecondsSinceEpoch`, `ownerID` = 0. Ignore `expectedUpdatedAt`.
  - `deleteEntry(id)`
  - `syncEntities()` does nothing, `syncEntity(type)` returns 0, `lastSyncTime(type)` returns 0.
  - `getPreHashForEntities`, `getUpdatedAts` with the same SQL as `lib/db/entities_db.dart:96-125`. `getHashForIds` then works from the base class.
  - `getOrCreateEntityKey` throws `UnsupportedError`.
- Add a test-only constructor that takes the DB path, so the test does not need `path_provider`.

- [ ] **Step 1: Write the failing test** `local person store keeps persons on the device`: add a person (expect ID starts with `cgroup_local_`), update it with the same ID and a new name (expect `getEntities(EntityType.cgroup)` has one entry with the new name and a larger `updatedAt`), delete it (expect empty), and expect `syncEntity` returns 0.
- [ ] **Step 2: Run** `flutter test test/services/machine_learning/local_person_store_test.dart`. Expected: FAIL, class not found.
- [ ] **Step 3: Implement** `LocalPersonStore`.
- [ ] **Step 4: Run** the test again. Expected: PASS.
- [ ] **Step 5: Commit** `[mobile] Add an on-device store for local gallery persons`.

### Task 2: Mode switches

**Files:**
- Create: `lib/services/machine_learning/face_ml/person/local_gallery_person_mode.dart`
- Modify: `lib/services/machine_learning/face_ml/feedback/face_distances.dart`, `store_face_distances.dart`, `dart_face_distances.dart` (add `localGalleryInstance`, same pattern as `FaceClustering.localGalleryInstance` in `face_clustering.dart:10`)
- Modify: `store_cluster_averages.dart`, `dart_cluster_averages.dart`: `refresh` gets an optional DB parameter (and the centroid vector DB for Dart). The default stays the account instance.

**Interfaces (top-level getters and functions in the new file):**
- `IMLDataDB<int> get personMLDataDB` - `localGalleryInstance` in local mode, else `MLDataDB.instance`.
- `EntityService get personEntityService` - `LocalPersonStore.instance` in local mode, else `entityService` from `service_locator.dart`.
- `FaceClustering get faceClusteringForMode`, `FaceDistances get faceDistancesForMode`, `ClusterCentroidVectorDB get clusterCentroidVectorDBForMode`.
- `Future<Map<int, int>> fileIdToCreationTimeForMode()` - account: `FilesDB.instance.getFileIDToCreationTime()`; local: same logic as `MLService._getLocalGalleryFileIdToCreationTime` (`ml_service.dart:1124`).
- `Future<Map<int, EnteFile>> filesByMlFileIdForMode()` - account: `uploadedFileID -> file` from `SearchService.getAllFilesForSearch()`; local: `localIntId -> file` (reuse the pattern at `search_service.dart:1323-1334`).
- `Future<int?> mlFileIdForMode(EnteFile file)` - account: `uploadedFileID`; local: `OfflineFilesDB.instance.getOrCreateLocalIntId(file.localID!)`, null without `localID`.

- [ ] **Step 1: Implement** the new file and the local variants.
- [ ] **Step 2: Run** `flutter analyze lib/services/machine_learning/face_ml`. Expected: no new issues.
- [ ] **Step 3: Commit** `[mobile] Add local gallery switches for person ML helpers`.

### Task 3: Person and feedback services use the mode

**Files:**
- Modify: `lib/services/machine_learning/face_ml/person/person_service.dart`
- Modify: `lib/services/machine_learning/face_ml/feedback/cluster_feedback.dart`
- Modify: `lib/services/machine_learning/ml_service.dart:833-847`

**Interfaces:**
- Consumes: all of Task 2.
- `PersonService`: rename the constructor fields to `_accountEntityService` and `_accountFaceMLDataDB`. Add getters `entityService` and `faceMLDataDB` that return the Task 2 helpers in local mode and the injected values in account mode. The public names stay, so no call site changes.
- `PersonService.init`: on `AppModeChangedEvent`, call `instance.refreshPersonCache(notifyListeners: true)`.
- `PersonService._syncOnce`: drop the local gallery early return. `_pullAndApplyRemotePersons` keeps its own local guard, so local mode only reconciles.
- `ClusterFeedbackService`: `mlDataDB`, `_mlDataDBForCentroidVectorDb`, `_clusterCentroidVectorDB` become mode getters. Replace `FaceClustering.instance`, `FaceDistances.instance`, `FilesDB.instance.getFileIDToCreationTime()` and the `uploadedFileID` file maps built from `getAllFilesForSearch()` (lines 112, 845, 1019) with the Task 2 helpers. Pass the mode DB to `ClusterAverages.refresh` (line 1465-1471). Keep one centroid prepare future per mode.
- `MLService._clusterAllImages`: in local mode, also fill `faceIdNotToCluster` from `PersonService.instance.getPersons()` (without the remote sync).

- [ ] **Step 1: Implement** the changes.
- [ ] **Step 2: Run** `flutter test test/models/ml/face/person_contact_link_test.dart`. Expected: PASS.
- [ ] **Step 3: Run** `flutter analyze lib/services`. Expected: no new issues.
- [ ] **Step 4: Commit** `[mobile] Run person services on the local gallery ML DB`.

### Task 4: Search returns local persons

**Files:**
- Modify: `lib/services/search_service.dart`

**Interfaces:**
- Consumes: `personMLDataDB`, `filesByMlFileIdForMode()`.
- The `mlDataDB` field (line 80) becomes a getter returning `personMLDataDB`.
- `getAllFace`: in local mode, group clusters into persons like the account path (lines 1417-1551: pinned, ignored, `showIgnoredOnly`, `includeEmptyPersons`, taps that open `PeoplePage`). Only unassigned clusters stay cluster results. Prefer one code path with a mode-aware `id -> EnteFile` map over the separate local branch at line 1311, if the diff stays small.
- `getFilesForPersonID` and `getClusterFilesForPersonID` (lines 1234-1290): use `filesByMlFileIdForMode()` instead of `_getFilesByUploadedID()` / `uploadedFileID`. `manuallyAssigned` holds local int IDs in local mode.

- [ ] **Step 1: Implement** the changes.
- [ ] **Step 2: Run** `flutter test test/services/search_query_service_test.dart`. Expected: PASS.
- [ ] **Step 3: Commit** `[mobile] Show local gallery persons in people search`.

### Task 5: UI for local persons

**Files and changes** (line numbers from the code map; check them before you edit):
- `lib/ui/viewer/people/cluster_page.dart:75-76, 149-151, 234-243`: drop `_localGalleryUiMode`. Show `SavePersonBanner`. Lines 108-109: compare the face file ID with `mlFileIdForMode(file)`.
- `lib/ui/viewer/people/cluster_app_bar.dart:225-242`: show "Ignore person" and "Mixed grouping" in local mode. Keep the share gate (line 189). Lines 319-324: get the split files with `filesByMlFileIdForMode()`.
- `lib/ui/viewer/people/people_app_bar.dart:279-282`: the account check applies to share only (lines 215-218).
- `lib/ui/viewer/search_tab/people_section.dart:294-296`: show the "add name" button.
- `lib/ui/viewer/search/result/people_section_all_page.dart:162-178, 791-793`: allow multi-select. Remove the `SaveFacesBanner` line.
- `lib/ui/viewer/file_details/file_info_face_widget.dart:88, 211, 268, 274`: drop the local gates.
- `lib/ui/viewer/file_details/file_info_faces_item_widget.dart:424, 531, 621-623, 660-662, 272-286`: drop the gate, use `personMLDataDB`, load persons and `clusterIDToPerson` from the mode DB, match manual assignments with the local int ID.
- `lib/ui/viewer/people/person_face_widget.dart:310`: load the person in local mode too. Skip only the contact photo.
- `lib/ui/viewer/people/person_cluster_suggestion.dart:50, 137-138, 481, 518` and `person_gallery_suggestion.dart:222, 331, 686, 711`: use `personMLDataDB`; key face crops by `mlFileIdForMode` / `generatedID` instead of `uploadedFileID!`.
- `lib/utils/face/face_thumbnail_cache.dart:287-301`: resolve the file through `filesByMlFileIdForMode()` instead of `uploadedFileID!` and `getAnyUploadedFile`.
- `lib/ui/viewer/people/memory_lane_banner.dart:310-314`: use `personMLDataDB` and `MemoryLaneService.getTimelineFiles`.
- `lib/ui/viewer/gallery/gallery_app_bar_widget.dart:1262`: also include `GalleryType.peopleTag`.
- `lib/ui/viewer/actions/file_selection_actions_widget.dart:411-417, 432-438`: allow "Add to person" and "Use as cover" for local files in local mode.
- `lib/ui/tabs/home_widget.dart:1431`: in local mode, run `PersonService.instance.refreshPersonCache()` instead of skipping.

- [ ] **Step 1: Implement** the cluster and person page changes (first five files). Run `flutter analyze lib/ui/viewer/people lib/ui/viewer/search lib/ui/viewer/search_tab`. Commit `[mobile] Allow naming and editing persons in local gallery mode`.
- [ ] **Step 2: Implement** file info, suggestions, face crops and selection actions (remaining files). Run `flutter analyze lib`. Expected: no new issues. Commit `[mobile] Support local files in person suggestions and file info`.

### Task 6: Check on the device

- [ ] **Step 1: Run** `flutter test`. Expected: the same failures as on `feature/map-heatmap`, no new ones.
- [ ] **Step 2: Build** and install on the Android device in local gallery mode. Check: name a cluster; open the person; merge a second cluster into it; remove a face; restart the app and check that the name, merge and removal stay; ignore a person; accept and reject a suggestion; open file info of a photo and see the person name; search for the person name.
- [ ] **Step 3: Squash** the task commits into one commit `[mobile] Name and manage persons in local gallery mode`, so the feature can be reverted with one `git revert`.
