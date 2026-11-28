import 'package:material_ui/material_ui.dart';

/// Selectable Windows desktop splash presentation modes from
/// `docs/02-visual-identity.md` Section 9 and `assets/azadi-splash-studio.html`.
enum WindowsSplashMode {
  inWindowSeamless,
  floatingCard,
}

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
    this.windowsSplashMode = WindowsSplashMode.inWindowSeamless,
    this.skipSplashScreen = false,
    this.smartRouteEnabled = true,
    this.vpnDisclosureAccepted = false,
  });

  final ThemeMode themeMode;
  final String localeCode;

  /// Connection, disconnection, error, and notification sounds (default: true).
  final bool audioConnectionAndAlerts;

  /// Cold-start 1.7s splash chime (default: false).
  final bool audioSplashChime;

  /// Subtle UI toggle & server switch clicks (default: true).
  final bool audioTactileClicks;

  /// Windows splash window style (default: inWindowSeamless 960x640).
  final WindowsSplashMode windowsSplashMode;

  /// When true, bypasses the 1.7s Flutter Portal Awakening overlay on startup.
  final bool skipSplashScreen;

  /// Routes Iranian domains/IPs (`geoip-ir` / `geosite-ir`) and LAN direct.
  final bool smartRouteEnabled;

  /// Tracks explicit acceptance of the Google Play prominent VPN disclosure.
  final bool vpnDisclosureAccepted;

  Locale get locale => Locale(localeCode == 'en' ? 'en' : 'fa');

  bool get isPersian => locale.languageCode == 'fa';

  AppSettings copyWith({
    ThemeMode? themeMode,
    String? localeCode,
    bool? audioConnectionAndAlerts,
    bool? audioSplashChime,
    bool? audioTactileClicks,
    WindowsSplashMode? windowsSplashMode,
    bool? skipSplashScreen,
    bool? smartRouteEnabled,
    bool? vpnDisclosureAccepted,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      localeCode: localeCode ?? this.localeCode,
      audioConnectionAndAlerts:
          audioConnectionAndAlerts ?? this.audioConnectionAndAlerts,
      audioSplashChime: audioSplashChime ?? this.audioSplashChime,
      audioTactileClicks: audioTactileClicks ?? this.audioTactileClicks,
      windowsSplashMode: windowsSplashMode ?? this.windowsSplashMode,
      skipSplashScreen: skipSplashScreen ?? this.skipSplashScreen,
      smartRouteEnabled: smartRouteEnabled ?? this.smartRouteEnabled,
      vpnDisclosureAccepted:
          vpnDisclosureAccepted ?? this.vpnDisclosureAccepted,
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
            other.audioTactileClicks == audioTactileClicks &&
            other.windowsSplashMode == windowsSplashMode &&
            other.skipSplashScreen == skipSplashScreen &&
            other.smartRouteEnabled == smartRouteEnabled &&
            other.vpnDisclosureAccepted == vpnDisclosureAccepted);
  }

  @override
  int get hashCode => Object.hash(
        themeMode,
        localeCode,
        audioConnectionAndAlerts,
        audioSplashChime,
        audioTactileClicks,
        windowsSplashMode,
        skipSplashScreen,
        smartRouteEnabled,
        vpnDisclosureAccepted,
      );
}
