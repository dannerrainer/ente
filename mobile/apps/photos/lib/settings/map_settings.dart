import "package:photos/service_locator.dart";
import "package:shared_preferences/shared_preferences.dart";

MapSettings get mapSettings => MapSettings(ServiceLocator.instance.prefs);

class MapSettings {
  static const _kShowHeatmap = "ls.map_show_heatmap";

  final SharedPreferences _prefs;

  MapSettings(this._prefs);

  bool get showHeatmap => _prefs.getBool(_kShowHeatmap) ?? true;

  Future<void> setShowHeatmap(bool value) async {
    await _prefs.setBool(_kShowHeatmap, value);
  }
}
