import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences extends ChangeNotifier {
  AppPreferences._(this._disk) {
    mode =
        ThemeMode.values
            .where((e) => e.name == _disk.getString('appearance'))
            .firstOrNull ??
        ThemeMode.system;
    showSensitiveMaterials = _disk.getBool('showSensitiveMaterials') ?? false;
    final saved = _disk.getString('language');
    language = saved == 'zh' || saved == 'en' ? saved! : 'system';
  }
  final SharedPreferences _disk;
  late ThemeMode mode;
  late String language;
  late bool showSensitiveMaterials;
  Locale? get locale => language == 'system' ? null : Locale(language);
  static Future<AppPreferences> load() async =>
      AppPreferences._(await SharedPreferences.getInstance());
  Future<void> setAppearance(ThemeMode value) async {
    if (!await _disk.setString('appearance', value.name)) {
      throw StateError('Preferences unavailable');
    }
    mode = value;
    notifyListeners();
  }

  Future<void> setShowSensitiveMaterials(bool value) async {
    if (!await _disk.setBool('showSensitiveMaterials', value)) {
      throw StateError('Preferences unavailable');
    }
    showSensitiveMaterials = value;
    notifyListeners();
  }

  Future<void> setLanguage(String value) async {
    if (!{'system', 'en', 'zh'}.contains(value)) {
      throw ArgumentError.value(value);
    }
    if (!await _disk.setString('language', value)) {
      throw StateError('Preferences unavailable');
    }
    language = value;
    notifyListeners();
  }
}
