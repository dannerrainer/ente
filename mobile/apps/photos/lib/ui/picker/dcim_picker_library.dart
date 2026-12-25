import "package:photo_manager/photo_manager.dart";
import "package:photos/settings/dcim_settings.dart";
import "package:photos/ui/device_picker/device_media_library.dart";

/// Limits the "all photos" album of the picker to the DCIM folder, until
/// [showAll] is set. Leaves out the albums that are hidden in the app.
class DcimPickerLibrary extends PhotoManagerDeviceLibrary {
  DcimPickerLibrary({super.requestType});

  bool showAll = false;

  @override
  Future<List<AssetPathEntity>> albums() async {
    final albums = await super.albums();
    final hiddenIDs = dcimSettings.hiddenDeviceFolderIDs();
    return [
      for (final album in albums)
        if (album.isAll)
          showAll ? album : _onlyDcim(album)
        else if (!hiddenIDs.contains(album.id))
          album,
    ];
  }

  AssetPathEntity _onlyDcim(AssetPathEntity recent) {
    const columns = CustomColumns.android;
    final types = [
      if (requestType.containsImage()) 1,
      if (requestType.containsVideo()) 3,
    ];
    return recent.copyWith(
      name: "DCIM",
      filterOption: CustomFilter.sql(
        where:
            "${columns.mediaType} IN (${types.join(',')}) AND "
            "_data LIKE '%/DCIM/%'",
        orderBy: [OrderByItem.desc(columns.createDate)],
      ),
    );
  }
}
