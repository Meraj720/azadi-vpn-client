import 'package:material_ui/material_ui.dart';

/// Selectable Windows desktop splash presentation modes from
/// `docs/02-visual-identity.md` Section 9 and `assets/azadi-splash-studio.html`.
enum WindowsSplashMode {
  inWindowSeamless,
  floatingCard,
}

/// Windows connection modes supported via `sing-box` (`docs/02` §12.1 & `docs/04`).
enum WindowsConnectionMode {
  tun,
  systemProxy,
  localProxy,
}

/// Behavior when clicking the desktop window close (`×`) button.
enum CloseButtonBehavior {
  askEveryTime,
  minimizeToTray,
  quitCompletely,
}

/// Windows startup presentation mode when Launch on Windows Startup is enabled.
enum WindowsStartupMode {
  silentInTray,
  openWindow,
}

/// Local-only persisted user settings for Azadi VPN.
///
/// Strictly device-local (per `docs/05-security-privacy-threat-model.md`).
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.localeCode = 'en',
    this.audioConnectionAndAlerts = true,
    this.audioSplashChime = true,
    this.audioTactileClicks = false,
    this.windowsSplashMode = WindowsSplashMode.inWindowSeamless,
    this.skipSplashScreen = false,
    this.smartRouteEnabled = true,
    this.vpnDisclosureAccepted = false,
    this.windowsConnectionMode = WindowsConnectionMode.tun,
    this.closeButtonBehavior = CloseButtonBehavior.askEveryTime,
    this.launchOnStartup = false,
    this.windowsStartupMode = WindowsStartupMode.silentInTray,
    this.autoConnectOnLaunch = false,
    this.anonymousDiagnosticsEnabled = true,
    this.preferredRelayId = 'auto',
    this.favoriteRelayIds = const <String>[],
    this.customDnsServer = '1.1.1.1',
  });

  final ThemeMode themeMode;
  final String localeCode;

  /// Connection, disconnection, error, and notification sounds (default: true).
  final bool audioConnectionAndAlerts;

  /// Cold-start 1.7s splash chime (default: true).
  final bool audioSplashChime;

  /// Subtle UI toggle & server switch clicks (default: false).
  final bool audioTactileClicks;

  /// Windows splash window style (default: inWindowSeamless 1140x740).
  final WindowsSplashMode windowsSplashMode;

  /// When true, bypasses the 1.7s Flutter Portal Awakening overlay on startup.
  final bool skipSplashScreen;

  /// Routes Iranian domains/IPs (`geoip-ir` / `geosite-ir`) and LAN direct.
  final bool smartRouteEnabled;

  /// Tracks explicit acceptance of the Google Play prominent VPN disclosure.
  final bool vpnDisclosureAccepted;

  /// Windows traffic capture mode: TUN (default), System Proxy, or Local Proxy.
  final WindowsConnectionMode windowsConnectionMode;

  /// Action taken when the user clicks the desktop `×` close button.
  final CloseButtonBehavior closeButtonBehavior;

  /// Registers `AzadiVPN` under `HKCU\...\Run` on Windows.
  final bool launchOnStartup;

  /// Controls whether Windows startup runs silently in System Tray (`--minimized`)
  /// or opens the main desktop window normally.
  final WindowsStartupMode windowsStartupMode;

  /// Automatically initiates VPN connection when the app starts.
  final bool autoConnectOnLaunch;

  /// Opt-in/out toggle (`Anonymous Diagnostics`, zero-IP/zero-PII).
  final bool anonymousDiagnosticsEnabled;

  /// Stage 1 relay/engine preference (`auto` or engine/emergency key).
  final String preferredRelayId;

  /// User-starred Stage 1 relay IDs stored locally.
  final List<String> favoriteRelayIds;

  /// Encrypted DNS resolver selected in Settings (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`).
  final String customDnsServer;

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
    WindowsConnectionMode? windowsConnectionMode,
    CloseButtonBehavior? closeButtonBehavior,
    bool? launchOnStartup,
    WindowsStartupMode? windowsStartupMode,
    bool? autoConnectOnLaunch,
    bool? anonymousDiagnosticsEnabled,
    String? preferredRelayId,
    List<String>? favoriteRelayIds,
    String? customDnsServer,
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
      windowsConnectionMode:
          windowsConnectionMode ?? this.windowsConnectionMode,
      closeButtonBehavior: closeButtonBehavior ?? this.closeButtonBehavior,
      launchOnStartup: launchOnStartup ?? this.launchOnStartup,
      windowsStartupMode: windowsStartupMode ?? this.windowsStartupMode,
      autoConnectOnLaunch: autoConnectOnLaunch ?? this.autoConnectOnLaunch,
      anonymousDiagnosticsEnabled:
          anonymousDiagnosticsEnabled ?? this.anonymousDiagnosticsEnabled,
      preferredRelayId: preferredRelayId ?? this.preferredRelayId,
      favoriteRelayIds: favoriteRelayIds ?? this.favoriteRelayIds,
      customDnsServer: customDnsServer ?? this.customDnsServer,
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
            other.vpnDisclosureAccepted == vpnDisclosureAccepted &&
            other.windowsConnectionMode == windowsConnectionMode &&
            other.closeButtonBehavior == closeButtonBehavior &&
            other.launchOnStartup == launchOnStartup &&
            other.windowsStartupMode == windowsStartupMode &&
            other.autoConnectOnLaunch == autoConnectOnLaunch &&
            other.anonymousDiagnosticsEnabled == anonymousDiagnosticsEnabled &&
            other.preferredRelayId == preferredRelayId &&
            _listEquals(other.favoriteRelayIds, favoriteRelayIds) &&
            other.customDnsServer == customDnsServer);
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
        windowsConnectionMode,
        closeButtonBehavior,
        launchOnStartup,
        windowsStartupMode,
        autoConnectOnLaunch,
        anonymousDiagnosticsEnabled,
        preferredRelayId,
        Object.hashAll(favoriteRelayIds),
        customDnsServer,
      );

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
