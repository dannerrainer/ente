import "package:photos/service_locator.dart";
import "package:shared_preferences/shared_preferences.dart";

DcimSettings get dcimSettings => DcimSettings(ServiceLocator.instance.prefs);

class DcimSettings {
  static const _kHiddenDeviceFolderIDs = "ls.hidden_device_folder_ids";
  static const _kMemoriesOnlyFromDcim = "ls.memories_only_from_dcim";

  final SharedPreferences _prefs;

  DcimSettings(this._prefs);

  bool get memoriesOnlyFromDcim =>
      _prefs.getBool(_kMemoriesOnlyFromDcim) ?? false;

  Future<void> setMemoriesOnlyFromDcim(bool value) async {
    await _prefs.setBool(_kMemoriesOnlyFromDcim, value);
  }

  Set<String> hiddenDeviceFolderIDs() =>
      (_prefs.getStringList(_kHiddenDeviceFolderIDs) ?? const []).toSet();

  Future<void> setDeviceFolderHidden(
    String pathID, {
    required bool hidden,
  }) async {
    final ids = hiddenDeviceFolderIDs();
    if (hidden) {
      ids.add(pathID);
    } else {
      ids.remove(pathID);
    }
    await _prefs.setStringList(_kHiddenDeviceFolderIDs, ids.toList());
  }
}
