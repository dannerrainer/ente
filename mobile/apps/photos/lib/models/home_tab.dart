import "dart:io";

const int homeTabIndex = 0;
const int albumsTabIndex = 1;
const int feedTabIndex = 2;
const int searchTabIndex = 3;
const int dcimTabIndex = 4;

// iOS has no DCIM folder.
bool get showDcimTab => Platform.isAndroid;

int get defaultTabIndex => showDcimTab ? dcimTabIndex : homeTabIndex;

// Tab events keep stable IDs: Search remains 3 when Feed is hidden.
// With the DCIM tab, the Home tab content is reached from the DCIM title.
List<int> homeTabIndices({required bool showFeed}) => [
  if (showDcimTab) dcimTabIndex else homeTabIndex,
  albumsTabIndex,
  if (showFeed) feedTabIndex,
  searchTabIndex,
];
