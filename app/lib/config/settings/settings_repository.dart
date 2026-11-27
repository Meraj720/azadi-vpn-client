import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';

/// Persists non-sensitive UI and audio preferences locally on device.
class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  static const String _keyThemeMode = 'appearance.themeMode';
  static const String _keyLocaleCode = 'appearance.localeCode';
  static const String _keyAudioConnectionAndAlerts =
      'audio.connectionAndAlerts';
  static const String _keyAudioSplashChime = 'audio.splashChime';
  static const String _keyAudioTactileClicks = 'audio.tactileClicks';

  AppSettings load() {
    final themeString = _prefs.getString(_keyThemeMode);
    final themeMode = switch (themeString) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };

    final localeCode = _prefs.getString(_keyLocaleCode);
    final normalizedLocale = localeCode == 'en' ? 'en' : 'fa';

    return AppSettings(
      themeMode: themeMode,
      localeCode: normalizedLocale,
      audioConnectionAndAlerts:
          _prefs.getBool(_keyAudioConnectionAndAlerts) ?? true,
      audioSplashChime: _prefs.getBool(_keyAudioSplashChime) ?? false,
      audioTactileClicks: _prefs.getBool(_keyAudioTactileClicks) ?? true,
    );
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
    await _prefs.setString(_keyThemeMode, value);
  }

  Future<void> saveLocaleCode(String localeCode) async {
    await _prefs.setString(_keyLocaleCode, localeCode == 'en' ? 'en' : 'fa');
  }

  Future<void> saveAudioConnectionAndAlerts(bool enabled) async {
    await _prefs.setBool(_keyAudioConnectionAndAlerts, enabled);
  }

  Future<void> saveAudioSplashChime(bool enabled) async {
    await _prefs.setBool(_keyAudioSplashChime, enabled);
  }

  Future<void> saveAudioTactileClicks(bool enabled) async {
    await _prefs.setBool(_keyAudioTactileClicks, enabled);
  }
}
