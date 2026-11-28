import "dart:async";
import "dart:math";

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:flutter/foundation.dart";
import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/core/event_bus.dart";
import "package:photos/events/tab_changed_event.dart";
import "package:photos/models/device_collection.dart";
import "package:photos/models/home_tab.dart";
import "package:photos/services/dcim_folders_service.dart";
import "package:photos/settings/dcim_settings.dart";
import "package:photos/settings/local_settings.dart";
import "package:photos/theme/ente_theme.dart";
import "package:photos/ui/collections/album/new_list_item.dart";
import "package:photos/ui/collections/album/new_row_item.dart";
import "package:photos/ui/collections/device/device_folder_list_item.dart";
import "package:photos/ui/collections/device/device_folder_row_item.dart";
import "package:photos/ui/collections/device/local_favourites_album.dart";
import "package:photos/ui/collections/device/move_to_dcim_album.dart";
import "package:photos/ui/notification/toast.dart";

/// Shows device folders as DCIM albums, other folders and hidden folders.
class DcimDeviceFoldersSliver extends StatefulWidget {
  final List<DeviceCollection> deviceCollections;
  final AlbumViewType albumViewType;
  final String searchQuery;
  final double bottomPadding;

  const DcimDeviceFoldersSliver({
    required this.deviceCollections,
    required this.albumViewType,
    required this.searchQuery,
    required this.bottomPadding,
    super.key,
  });

  @override
  State<DcimDeviceFoldersSliver> createState() =>
      _DcimDeviceFoldersSliverState();
}

class _DcimDeviceFoldersSliverState extends State<DcimDeviceFoldersSliver> {
  static Set<String>? _cachedDcimAlbumPathIDs;
  Set<String> _loadedForFolderIDs = {};
  bool _canMoveToDcimAlbum = false;
  bool _showHiddenFolders = false;

  static const maxThumbnailWidth = 224.0;
  static const horizontalPadding = 16.0;
  static const crossAxisSpacing = 8.0;
  static const listItemSpacing = 8.0;
  static const _thumbnailToTextSpacing = 8.0;
  static const _titleToSubtitleSpacing = 4.0;

  @override
  void initState() {
    super.initState();
    _loadDcimAlbumPathIDs();
    canMoveToDcimAlbum().then((canMove) {
      if (mounted && canMove) setState(() => _canMoveToDcimAlbum = true);
    }).ignore();
  }

  @override
  void didUpdateWidget(covariant DcimDeviceFoldersSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadDcimAlbumPathIDs();
  }

  // A search only removes folders, so only new folders need a new lookup.
  void _loadDcimAlbumPathIDs() {
    final folderIDs = widget.deviceCollections.map((c) => c.id).toSet();
    if (_loadedForFolderIDs.containsAll(folderIDs)) return;
    _loadedForFolderIDs = folderIDs;
    DcimFoldersService.instance.dcimAlbumPaths().then((paths) {
      final pathIDs = paths.keys.toSet();
      if (!mounted || setEquals(pathIDs, _cachedDcimAlbumPathIDs)) return;
      setState(() => _cachedDcimAlbumPathIDs = pathIDs);
    }).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final dcimAlbumPathIDs = _cachedDcimAlbumPathIDs;
    if (dcimAlbumPathIDs == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final hiddenIDs = dcimSettings.hiddenDeviceFolderIDs();
    final albums = <DeviceCollection>[];
    final otherFolders = <DeviceCollection>[];
    final hiddenFolders = <DeviceCollection>[];
    for (final deviceCollection in widget.deviceCollections) {
      if (hiddenIDs.contains(deviceCollection.id)) {
        hiddenFolders.add(deviceCollection);
      } else if (dcimAlbumPathIDs.contains(deviceCollection.id) ||
          isLocalFavouritesCollection(deviceCollection)) {
        albums.add(deviceCollection);
      } else {
        otherFolders.add(deviceCollection);
      }
    }
    final showNewAlbum = _canMoveToDcimAlbum && widget.searchQuery.isEmpty;
    return SliverMainAxisGroup(
      slivers: [
        if (albums.isNotEmpty || showNewAlbum) ...[
          SliverToBoxAdapter(
            child: _DeviceFoldersSectionHeader(title: context.strings.albums),
          ),
          _buildFolders(context, albums, showNewAlbum: showNewAlbum),
        ],
        if (otherFolders.isNotEmpty) ...[
          const SliverToBoxAdapter(
            child: _DeviceFoldersSectionHeader(title: "Other folders"),
          ),
          _buildFolders(context, otherFolders),
        ],
        if (hiddenFolders.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _DeviceFoldersSectionHeader(
              title: context.strings.hidden,
              count: hiddenFolders.length,
              isExpanded: _showHiddenFolders,
              onTap: () =>
                  setState(() => _showHiddenFolders = !_showHiddenFolders),
            ),
          ),
          if (_showHiddenFolders) _buildFolders(context, hiddenFolders),
        ],
        SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
      ],
    );
  }

  Widget _buildFolders(
    BuildContext context,
    List<DeviceCollection> deviceCollections, {
    bool showNewAlbum = false,
  }) {
    return widget.albumViewType == AlbumViewType.grid
        ? _buildGridView(context, deviceCollections, showNewAlbum)
        : _buildListView(deviceCollections, showNewAlbum);
  }

  void Function(BuildContext context)? _onLongPressFor(
    DeviceCollection deviceCollection,
  ) {
    if (isLocalFavouritesCollection(deviceCollection)) return null;
    return (itemContext) =>
        _showFolderVisibilityMenu(itemContext, deviceCollection);
  }

  Future<void> _showFolderVisibilityMenu(
    BuildContext itemContext,
    DeviceCollection deviceCollection,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final isHidden = dcimSettings.hiddenDeviceFolderIDs().contains(
      deviceCollection.id,
    );
    final hide = await showEntePopupMenu<bool>(
      context: itemContext,
      options: [
        EntePopupMenuOption(
          value: !isHidden,
          label: isHidden ? "Show in Albums" : "Hide from Albums",
          showDivider: false,
        ),
      ],
    );
    if (hide == null) return;
    await dcimSettings.setDeviceFolderHidden(deviceCollection.id, hidden: hide);
    if (mounted) setState(() {});
  }

  Future<void> _startNewDcimAlbum(BuildContext context) async {
    showToast(context, "Select photos, then tap Move to album");
    Bus.instance.fire(
      TabChangedEvent(dcimTabIndex, TabChangedEventSource.collectionsPage),
    );
  }

  Widget _buildGridView(
    BuildContext context,
    List<DeviceCollection> deviceCollections,
    bool showNewAlbum,
  ) {
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final int albumsCountInCrossAxis = max(screenWidth ~/ maxThumbnailWidth, 3);

    final double totalCrossAxisSpacing =
        (albumsCountInCrossAxis - 1) * crossAxisSpacing;
    final double sideOfThumbnail =
        (screenWidth - totalCrossAxisSpacing - horizontalPadding) /
        albumsCountInCrossAxis;
    final double gridItemTextHeight = _gridItemTextHeight(context);

    return SliverPadding(
      padding: const EdgeInsets.only(
        top: 8,
        left: horizontalPadding / 2,
        right: horizontalPadding / 2,
      ),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: albumsCountInCrossAxis,
          mainAxisSpacing: 24,
          crossAxisSpacing: crossAxisSpacing,
          childAspectRatio:
              sideOfThumbnail / (sideOfThumbnail + gridItemTextHeight),
        ),
        delegate: SliverChildBuilderDelegate((BuildContext context, int index) {
          if (showNewAlbum && index == 0) {
            return NewAlbumRowItemWidget(
              height: sideOfThumbnail,
              width: sideOfThumbnail,
              label: context.strings.newAlbum,
              onTap: _startNewDcimAlbum,
            );
          }
          final deviceCollection =
              deviceCollections[showNewAlbum ? index - 1 : index];
          return DeviceFolderRowItem(
            deviceCollection,
            sideOfThumbnail: sideOfThumbnail,
            onLongPress: _onLongPressFor(deviceCollection),
          );
        }, childCount: deviceCollections.length + (showNewAlbum ? 1 : 0)),
      ),
    );
  }

  Widget _buildListView(
    List<DeviceCollection> deviceCollections,
    bool showNewAlbum,
  ) {
    return SliverPadding(
      padding: const EdgeInsets.only(top: 8, left: 8, right: 8),
      sliver: SliverList.builder(
        itemBuilder: (context, index) {
          final Widget item;
          if (showNewAlbum && index == 0) {
            item = NewAlbumListItemWidget(
              label: context.strings.newAlbum,
              onTap: _startNewDcimAlbum,
            );
          } else {
            final deviceCollection =
                deviceCollections[showNewAlbum ? index - 1 : index];
            item = DeviceFolderListItem(
              deviceCollection,
              onLongPress: _onLongPressFor(deviceCollection),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: listItemSpacing / 2),
            child: item,
          );
        },
        itemCount: deviceCollections.length + (showNewAlbum ? 1 : 0),
      ),
    );
  }

  double _gridItemTextHeight(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return (_thumbnailToTextSpacing +
            _scaledLineHeight(textScaler, TextStyles.body) +
            _titleToSubtitleSpacing +
            _scaledLineHeight(textScaler, TextStyles.mini))
        .ceilToDouble();
  }

  double _scaledLineHeight(TextScaler textScaler, TextStyle style) {
    final fontSize = style.fontSize ?? 14;
    return textScaler.scale(fontSize) * (style.height ?? 1);
  }
}

class _DeviceFoldersSectionHeader extends StatelessWidget {
  final String title;
  final int? count;
  final bool isExpanded;
  final VoidCallback? onTap;

  const _DeviceFoldersSectionHeader({
    required this.title,
    this.count,
    this.isExpanded = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    final header = Padding(
      padding: const EdgeInsets.only(left: 8, right: 8, top: 16),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyles.h2.copyWith(
              color: getEnteTextTheme(context).largeBold.color,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Text(
              "$count",
              style: TextStyles.body.copyWith(color: colors.textLight),
            ),
          ],
          if (onTap != null) ...[
            const Spacer(),
            HugeIcon(
              icon: isExpanded
                  ? HugeIcons.strokeRoundedArrowDown01
                  : HugeIcons.strokeRoundedArrowRight01,
              size: 20,
              color: colors.textLight,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return header;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: header,
    );
  }
}
