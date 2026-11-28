import "package:photos/models/gallery/gallery_groups.dart";

extension GalleryDateJump on GalleryGroups {
  /// Scroll offset of the group with photos from the day of [creationTime],
  /// or of the nearest older group if that day has no photos.
  double? offsetOfDayOrOlder(int creationTime) {
    final day = DateTime.fromMicrosecondsSinceEpoch(creationTime);
    final endOfDay = DateTime(
      day.year,
      day.month,
      day.day + 1,
    ).microsecondsSinceEpoch;
    String? bestGroupID;
    int? bestTime;
    for (final groupID in groupIDs) {
      final files = groupIDToFilesMap[groupID];
      if (files == null) continue;
      for (final file in files) {
        final time = file.creationTime;
        if (time == null || time >= endOfDay) continue;
        if (bestTime == null || time > bestTime) {
          bestTime = time;
          bestGroupID = groupID;
        }
      }
    }
    if (bestGroupID == null) return null;
    return groupIdToScrollOffsetMap[bestGroupID];
  }
}
