import "package:ente_components/ente_components.dart";
import "package:ente_components/hugeicons.dart";
import "package:ente_strings/ente_strings.dart";
import "package:material_ui/material_ui.dart";
import "package:photos/db/device_files_db.dart";
import "package:photos/db/files_db.dart";
import "package:photos/services/dcim_folders_service.dart";

typedef ExcludableAlbum = ({String pathID, String name, int count});

/// Device folders that the gallery shows, sorted by name.
Future<List<ExcludableAlbum>> loadExcludableAlbums({
  required bool onlyDcim,
}) async {
  final service = DcimFoldersService.instance;
  final dcimPathIDs = await service.dcimPathIDs();
  final dcimAlbumPaths = await service.dcimAlbumPaths();
  final collections = await FilesDB.instance.getDeviceCollections();
  return [
    for (final collection in collections)
      if (collection.count > 0 &&
          (!onlyDcim || dcimPathIDs.contains(collection.id)))
        (
          pathID: collection.id,
          name:
              dcimAlbumName(dcimAlbumPaths[collection.id] ?? "") ??
              collection.name,
          count: collection.count,
        ),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

class ExcludeAlbumsButton extends StatelessWidget {
  final int excludedCount;
  final VoidCallback onTap;

  const ExcludeAlbumsButton({
    required this.excludedCount,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.componentColors;
    final isActive = excludedCount > 0;
    return IconButton(
      tooltip: "Exclude albums",
      onPressed: onTap,
      icon: Badge.count(
        count: excludedCount,
        isLabelVisible: isActive,
        backgroundColor: colors.primary,
        child: HugeIcon(
          icon: HugeIcons.strokeRoundedFilterHorizontal,
          size: 20,
          color: isActive ? colors.primary : colors.textLight,
        ),
      ),
    );
  }
}

/// Lets the user pick the albums to exclude. Pops with the new set of path IDs.
class ExcludeAlbumsSheet extends StatefulWidget {
  final List<ExcludableAlbum> albums;
  final Set<String> excludedPathIDs;

  const ExcludeAlbumsSheet({
    required this.albums,
    required this.excludedPathIDs,
    super.key,
  });

  @override
  State<ExcludeAlbumsSheet> createState() => _ExcludeAlbumsSheetState();
}

class _ExcludeAlbumsSheetState extends State<ExcludeAlbumsSheet> {
  late final Set<String> _excluded = {...widget.excludedPathIDs};

  void _toggle(String pathID) {
    setState(() {
      if (!_excluded.remove(pathID)) _excluded.add(pathID);
    });
  }

  @override
  Widget build(BuildContext context) {
    return BottomSheetComponent(
      title: "Exclude albums",
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.5,
        ),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: widget.albums.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (_, index) {
            final album = widget.albums[index];
            return MenuComponent(
              title: album.name,
              subtitle: "${album.count}",
              trailing: CheckboxComponent(
                selected: _excluded.contains(album.pathID),
                onChanged: (_) => _toggle(album.pathID),
              ),
              onTap: () => _toggle(album.pathID),
            );
          },
        ),
      ),
      actions: [
        ButtonComponent(
          label: context.strings.apply,
          onTap: () => Navigator.of(context).pop(_excluded),
        ),
        ButtonComponent(
          label: "Clear",
          variant: ButtonComponentVariant.secondary,
          isDisabled: _excluded.isEmpty && widget.excludedPathIDs.isEmpty,
          onTap: () => Navigator.of(context).pop(<String>{}),
        ),
      ],
    );
  }
}
