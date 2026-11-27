import 'package:material_ui/material_ui.dart';

/// Local-only persisted user settings for Azadi VPN.
///
/// Strictly device-local (per `docs/05-security-privacy-threat-model.md`).
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.localeCode = 'fa',
    this.audioConnectionAndAlerts = true,
    this.audioSplashChime = false,
    this.audioTactileClicks = true,
  });

  final ThemeMode themeMode;
  final String localeCode;

  /// Connection, disconnection, error, and notification sounds (default: true).
  final bool audioConnectionAndAlerts;

  /// Cold-start 1.7s splash chime (default: false).
  final bool audioSplashChime;

  /// Subtle UI toggle & server switch clicks (default: true).
  final bool audioTactileClicks;

  Locale get locale => Locale(localeCode == 'en' ? 'en' : 'fa');

  bool get isPersian => locale.languageCode == 'fa';

  AppSettings copyWith({
    ThemeMode? themeMode,
    String? localeCode,
    bool? audioConnectionAndAlerts,
    bool? audioSplashChime,
    bool? audioTactileClicks,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      audioConnectionAndAlerts:
          audioConnectionAndAlerts ?? this.audioConnectionAndAlerts,
      audioSplashChime: audioSplashChime ?? this.audioSplashChime,
      audioTactileClicks: audioTactileClicks ?? this.audioTactileClicks,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AppSettings &&
            other.themeMode == themeMode &&
            other.localeCode == localeCode &&
            other.audioConnectionAndAlerts == audioConnectionAndAlerts &&
            other.audioSplashChime == audioSplashChime &&
            other.audioTactileClicks == audioTactileClicks);
  }

  @override
  int get hashCode => Object.hash(
        themeMode,
        localeCode,
        audioConnectionAndAlerts,
        audioSplashChime,
        audioTactileClicks,
      );
}
