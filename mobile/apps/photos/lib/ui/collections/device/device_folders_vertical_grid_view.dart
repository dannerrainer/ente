import 'dart:async';
import "dart:math";

import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_pure_utils/ente_pure_utils.dart";
import "package:ente_strings/ente_strings.dart";
import 'package:ente_ui/components/loading_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:photos/core/configuration.dart';
import 'package:photos/core/event_bus.dart';
import 'package:photos/db/device_files_db.dart';
import 'package:photos/db/files_db.dart';
import 'package:photos/events/backup_folders_updated_event.dart';
import 'package:photos/events/local_photos_updated_event.dart';
import "package:photos/events/tab_changed_event.dart";
import 'package:photos/models/device_collection.dart';
import "package:photos/models/home_tab.dart";
import "package:photos/service_locator.dart";
import "package:photos/services/dcim_folders_service.dart";
import "package:photos/settings/local_settings.dart";
import "package:photos/theme/ente_theme.dart";
import "package:photos/ui/collections/album/new_list_item.dart";
import "package:photos/ui/collections/album/new_row_item.dart";
import "package:photos/ui/collections/device/device_folder_list_item.dart";
import "package:photos/ui/collections/device/device_folder_row_item.dart";
import "package:photos/ui/collections/device/local_favourites_album.dart";
import "package:photos/ui/collections/device/move_to_dcim_album.dart";
import 'package:photos/ui/components/searchable_appbar.dart';
import "package:photos/ui/notification/toast.dart";
import "package:photos/ui/tabs/albums/empty_states/on_device_empty_state.dart";
import 'package:photos/ui/viewer/gallery/empty_state.dart';
import "package:photos/utils/device_collection_sort_util.dart";

class DeviceFolderVerticalGridView extends StatefulWidget {
  final Widget? appTitle;
  final String? tag;
  final bool startInSearchMode;
  const DeviceFolderVerticalGridView({
    this.appTitle,
    this.tag,
    this.startInSearchMode = false,
    super.key,
  });

  @override
  State<DeviceFolderVerticalGridView> createState() =>
      _DeviceFolderVerticalGridViewState();
}

class _DeviceFolderVerticalGridViewState
    extends State<DeviceFolderVerticalGridView> {
  String _searchQuery = "";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: <Widget>[
          SearchableAppBar(
            title: widget.appTitle ?? const SizedBox.shrink(),
            heroTag: widget.tag ?? "",
            autoActivateSearch: widget.startInSearchMode,
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            onSearch: (value) {
              setState(() {
                _searchQuery = value;
              });
            },
            onSearchClosed: () {
              if (_searchQuery.isNotEmpty) {
                setState(() {
                  _searchQuery = "";
                });
              }
            },
          ),
          DeviceFolderVerticalGridSliver(searchQuery: _searchQuery),
        ],
      ),
    );
  }
}

class DeviceFolderVerticalGridSliver extends StatefulWidget {
  final String searchQuery;
  final AlbumViewType albumViewType;
  final AlbumSortKey sortKey;
  final AlbumSortDirection sortDirection;
  final bool showEmptyState;
  final double topPadding;
  final double bottomPadding;
  final Widget? sectionHeader;
  final Widget? emptyStateSliver;

  /// Splits the folders into DCIM albums, other folders and hidden folders.
  final bool showDcimSections;

  const DeviceFolderVerticalGridSliver({
    required this.searchQuery,
    this.albumViewType = AlbumViewType.grid,
    this.sortKey = AlbumSortKey.newestPhoto,
    this.sortDirection = AlbumSortDirection.ascending,
    this.showEmptyState = true,
    this.topPadding = 16,
    this.bottomPadding = 200,
    this.sectionHeader,
    this.emptyStateSliver,
    this.showDcimSections = false,
    super.key,
  });

  @override
  State<DeviceFolderVerticalGridSliver> createState() =>
      _DeviceFolderVerticalGridViewBodyState();
}

class _DeviceFolderVerticalGridViewBodyState
    extends State<DeviceFolderVerticalGridSliver> {
  static List<DeviceCollection>? _cachedDeviceCollections;
  static int? _cachedUserID;
  static Set<String> _cachedDcimAlbumPathIDs = {};
  bool _canMoveToDcimAlbum = false;
  bool _showHiddenFolders = false;

  StreamSubscription<BackupFoldersUpdatedEvent>? _backupFoldersUpdatedEvent;
  StreamSubscription<LocalPhotosUpdatedEvent>? _localFilesSubscription;
  late Future<List<DeviceCollection>> _deviceCollectionsFuture;
  final logger = Logger((_DeviceFolderVerticalGridViewBodyState).toString());
  final _debouncer = Debouncer(
    const Duration(milliseconds: 1500),
    executionInterval: const Duration(seconds: 4),
  );
  static const maxThumbnailWidth = 224.0;
  static const horizontalPadding = 16.0;
  static const crossAxisSpacing = 8.0;
  static const listItemSpacing = 8.0;
  static const _thumbnailToTextSpacing = 8.0;
  static const _titleToSubtitleSpacing = 4.0;

  @override
  void initState() {
    super.initState();
    _deviceCollectionsFuture = _loadDeviceCollections();
    if (widget.showDcimSections) {
      canMoveToDcimAlbum().then((canMove) {
        if (mounted && canMove) setState(() => _canMoveToDcimAlbum = true);
      }).ignore();
    }
    _backupFoldersUpdatedEvent = Bus.instance
        .on<BackupFoldersUpdatedEvent>()
        .listen((_) {
          _refreshDeviceCollections();
        });
    _localFilesSubscription = Bus.instance.on<LocalPhotosUpdatedEvent>().listen(
      (_) {
        _debouncer.run(() async {
          _refreshDeviceCollections();
        });
      },
    );
  }

  Future<List<DeviceCollection>> _loadDeviceCollections() async {
    final userID = Configuration.instance.getUserID();
    final deviceCollections = await FilesDB.instance.getDeviceCollections(
      includeCoverThumbnail: true,
    );
    if (widget.showDcimSections) {
      final dcimAlbumPaths = await DcimFoldersService.instance.dcimAlbumPaths();
      _cachedDcimAlbumPathIDs = dcimAlbumPaths.keys.toSet();
    }
    final favourites = await loadLocalFavouritesCollection();
    if (favourites != null) deviceCollections.add(favourites);
    _cachedDeviceCollections = deviceCollections;
    _cachedUserID = userID;
    return deviceCollections;
  }

  void _refreshDeviceCollections() {
    if (!mounted) {
      return;
    }
    setState(() {
      _deviceCollectionsFuture = _loadDeviceCollections();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (backupPreferenceService.hasSkippedOnboardingPermission) {
      if (widget.emptyStateSliver != null) {
        return widget.emptyStateSliver!;
      }
      return widget.showEmptyState
          ? SliverFillRemaining(
              child: OnDeviceEmptyState.permission(
                onFoldersSelected: () {
                  _refreshDeviceCollections();
                },
              ),
            )
          : const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    return FutureBuilder<List<DeviceCollection>>(
      future: _deviceCollectionsFuture,
      initialData: _cachedUserID == Configuration.instance.getUserID()
          ? _cachedDeviceCollections
          : null,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          List<DeviceCollection> deviceCollections = snapshot.data!.toList();
          final hasDeviceCollections = deviceCollections.isNotEmpty;
          if (widget.searchQuery.isNotEmpty) {
            final String query = widget.searchQuery.toLowerCase();
            deviceCollections = deviceCollections
                .where(
                  (deviceCollection) =>
                      deviceCollection.name.toLowerCase().contains(query),
                )
                .toList();
          }
          sortDeviceCollections(
            deviceCollections,
            widget.sortKey,
            widget.sortDirection,
          );
          moveLocalFavouritesFirst(deviceCollections);

          if (deviceCollections.isEmpty) {
            if (widget.emptyStateSliver != null) {
              return widget.emptyStateSliver!;
            }
            return widget.showEmptyState
                ? SliverFillRemaining(
                    child: !hasDeviceCollections
                        ? const OnDeviceEmptyState.noFolders()
                        : Padding(
                            padding: const EdgeInsets.all(22),
                            child: EmptyState(
                              text: context.strings.noResultsFound,
                            ),
                          ),
                  )
                : const SliverToBoxAdapter(child: SizedBox.shrink());
          }

          if (widget.showDcimSections) {
            return _buildDcimSections(context, deviceCollections);
          }
          final contentSliver = _buildFolders(
            context,
            deviceCollections,
            topPadding: widget.topPadding,
            bottomPadding: widget.bottomPadding,
          );
          if (widget.sectionHeader == null) {
            return contentSliver;
          }
          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(child: widget.sectionHeader!),
              contentSliver,
            ],
          );
        } else if (snapshot.hasError) {
          logger.severe("failed to load device gallery", snapshot.error);
          return widget.showEmptyState
              ? SliverFillRemaining(
                  child: Center(
                    child: Text(context.strings.failedToLoadAlbums),
                  ),
                )
              : const SliverToBoxAdapter(child: SizedBox.shrink());
        } else {
          return widget.showEmptyState
              ? const SliverFillRemaining(child: EnteLoadingWidget())
              : const SliverToBoxAdapter(child: SizedBox.shrink());
        }
      },
    );
  }

  Widget _buildDcimSections(
    BuildContext context,
    List<DeviceCollection> deviceCollections,
  ) {
    final hiddenIDs = localSettings.hiddenDeviceFolderIDs();
    final albums = <DeviceCollection>[];
    final otherFolders = <DeviceCollection>[];
    final hiddenFolders = <DeviceCollection>[];
    for (final deviceCollection in deviceCollections) {
      if (hiddenIDs.contains(deviceCollection.id)) {
        hiddenFolders.add(deviceCollection);
      } else if (_cachedDcimAlbumPathIDs.contains(deviceCollection.id) ||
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
    double topPadding = 8,
    double bottomPadding = 0,
    bool showNewAlbum = false,
  }) {
    return widget.albumViewType == AlbumViewType.grid
        ? _buildGridView(
            context,
            deviceCollections,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            showNewAlbum: showNewAlbum,
          )
        : _buildListView(
            deviceCollections,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            showNewAlbum: showNewAlbum,
          );
  }

  void Function(BuildContext context)? _onLongPressFor(
    DeviceCollection deviceCollection,
  ) {
    if (!widget.showDcimSections ||
        isLocalFavouritesCollection(deviceCollection)) {
      return null;
    }
    return (itemContext) =>
        _showFolderVisibilityMenu(itemContext, deviceCollection);
  }

  Future<void> _showFolderVisibilityMenu(
    BuildContext itemContext,
    DeviceCollection deviceCollection,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final isHidden = localSettings.hiddenDeviceFolderIDs().contains(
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
    await localSettings.setDeviceFolderHidden(
      deviceCollection.id,
      hidden: hide,
    );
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
    List<DeviceCollection> deviceCollections, {
    required double topPadding,
    required double bottomPadding,
    required bool showNewAlbum,
  }) {
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final int albumsCountInCrossAxis = max(screenWidth ~/ maxThumbnailWidth, 3);

    final double totalCrossAxisSpacing =
        (albumsCountInCrossAxis - 1) * crossAxisSpacing;
    final double sideOfThumbnail =
        (screenWidth - totalCrossAxisSpacing - horizontalPadding) /
        albumsCountInCrossAxis;
    final double gridItemTextHeight = _gridItemTextHeight(context);

    return SliverPadding(
      padding: EdgeInsets.only(
        top: topPadding,
        left: horizontalPadding / 2,
        right: horizontalPadding / 2,
        bottom: bottomPadding,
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
    List<DeviceCollection> deviceCollections, {
    required double topPadding,
    required double bottomPadding,
    required bool showNewAlbum,
  }) {
    return SliverPadding(
      padding: EdgeInsets.only(
        top: topPadding,
        left: 8,
        right: 8,
        bottom: bottomPadding,
      ),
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

  @override
  void dispose() {
    _backupFoldersUpdatedEvent?.cancel();
    _localFilesSubscription?.cancel();
    _debouncer.cancelDebounceTimer();
    super.dispose();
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
