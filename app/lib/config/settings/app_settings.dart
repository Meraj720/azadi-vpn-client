import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import '../../core/vpn/vpn_routing_options.dart';
export '../../core/vpn/vpn_routing_options.dart';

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
    this.localeCode = 'system',
    this.audioConnectionAndAlerts = true,
    this.audioSplashChime = true,
    this.audioTactileClicks = false,
    this.windowsSplashMode = WindowsSplashMode.inWindowSeamless,
    this.skipSplashScreen = false,
    this.smartRouteEnabled = true,
    this.vpnDisclosureAccepted = false,
    this.quickSettingsTilePromptShown = false,
    this.windowsConnectionMode = WindowsConnectionMode.tun,
    this.closeButtonBehavior = CloseButtonBehavior.askEveryTime,
    this.launchOnStartup = false,
    this.windowsStartupMode = WindowsStartupMode.silentInTray,
    this.autoConnectOnLaunch = false,
    this.killSwitchEnabled = false,
    this.anonymousDiagnosticsEnabled = true,
    this.preferredRelayId = 'auto',
    this.favoriteRelayIds = const <String>[],
    this.customDnsServer = '1.1.1.1',
    this.routeMode = AzadiRouteMode.smartConnect,
    this.aetherProtocol = AetherProtocol.masqueAuto,
    this.exitCountryCode = 'auto',
    this.aetherScanMode = AetherScanMode.turbo,
    this.dpiNoise = DpiNoiseProfile.firewall,
    this.tlsFragmentEnabled = false,
    this.tlsFragmentSize = '8-16',
    this.tlsFragmentDelay = '2-10',
    this.echEnabled = false,
    this.ipPreference = AetherIpPreference.v4,
    this.customMtu = 1280,
    this.upstreamProxyUrl = '',
    this.lastSuccessfulMasqueVariant = 'quic',
    this.splitTunnelingEnabled = false,
    this.splitTunnelingMode = 'bypass',
    this.splitTunnelingApps = const <String>[],
    this.splitTunnelingDomains = const <String>[],
    this.splitTunnelingIps = const <String>[],
    this.splitTunnelingExcludeLan = true,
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

  /// True once the Android post-first-connect Quick Settings Tile prompt has
  /// been displayed (or skipped because the tile was already added).
  final bool quickSettingsTilePromptShown;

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

  /// Blocks non-tunnel traffic on Windows TUN if the tunnel drops unexpectedly.
  final bool killSwitchEnabled;

  /// Opt-in/out toggle (`Anonymous Diagnostics`, zero-IP/zero-PII).
  final bool anonymousDiagnosticsEnabled;

  /// Stage 1 relay/engine preference (`auto` or engine/emergency key).
  final String preferredRelayId;

  /// User-starred Stage 1 relay IDs stored locally.
  final List<String> favoriteRelayIds;

  /// Encrypted DNS resolver selected in Settings (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`).
  final String customDnsServer;

  /// Stage 1 free plan route mode (`smartConnect`, `autoDirect` Turbo, or `globalReality`).
  final AzadiRouteMode routeMode;

  /// Aether core protocol (`masqueAuto`, `masqueH3`, `masqueH2`, `gool`, `mim`, `wireguard`).
  final AetherProtocol aetherProtocol;

  /// Exit country ISO code (`auto` or `DE`, `NL`, `US`, ...).
  final String exitCountryCode;

  /// Aether endpoint scanning mode (`turbo` default, `balanced`, `thorough`, `verified`, `ironclad`).
  final AetherScanMode aetherScanMode;

  /// Aether DPI noise obfuscation profile (`firewall` default for MASQUE).
  final DpiNoiseProfile dpiNoise;

  /// Enables TLS ClientHello fragmentation (`--fragment`).
  final bool tlsFragmentEnabled;

  /// TLS fragment chunk size (`--fragment-size`, default `8-16`).
  final String tlsFragmentSize;

  /// TLS fragment inter-chunk delay ms (`--fragment-delay`, default `2-10`).
  final String tlsFragmentDelay;

  /// Enables Encrypted Client Hello (`--ech auto` + `--enable-ech-grease`).
  final bool echEnabled;

  /// IP family priority (`v4`, `both`, `v6`).
  final AetherIpPreference ipPreference;

  /// Custom TUN MTU (`1200..1500`, default `1280`).
  final int customMtu;

  /// Optional upstream proxy (`--upstream`, e.g. `socks5://127.0.0.1:1080`).
  final String upstreamProxyUrl;

  /// Persisted fastest MASQUE carrier (`quic`, `h2`, `h2_frag`) to avoid
  /// repeating 30s QUIC timeouts on QUIC-blocked ISPs.
  final String lastSuccessfulMasqueVariant;

  /// Enables per-app (`.exe` on Windows TUN) and domain/IP Split Tunneling.
  final bool splitTunnelingEnabled;

  /// `'bypass'` = selected items bypass VPN; `'only'` = only selected items
  /// route through VPN (`route.final = direct`).
  final String splitTunnelingMode;

  /// Validated `.exe` process names included in Split Tunneling rules.
  final List<String> splitTunnelingApps;

  /// Validated domain suffixes (`example.com`, `.ir`) in Split Tunneling rules.
  final List<String> splitTunnelingDomains;

  /// Validated IPv4 / IPv4 CIDR entries in Split Tunneling rules.
  final List<String> splitTunnelingIps;

  /// Excludes private/RFC1918 LAN ranges from the tunnel during Split Tunneling.
  final bool splitTunnelingExcludeLan;

  /// Resolves `'system'`, `'en'`, or `'fa'` into `'en'` or `'fa'`. When set to
  /// `'system'`, follows OS language `'fa'` -> RTL Persian, otherwise `'en'` LTR.
  static String resolveEffectiveLocaleCode(
    String settingLocaleCode, {
    Locale? platformLocale,
  }) {
    if (settingLocaleCode == 'fa') return 'fa';
    if (settingLocaleCode == 'en') return 'en';
    final sys = platformLocale ?? PlatformDispatcher.instance.locale;
    return sys.languageCode.toLowerCase() == 'fa' ? 'fa' : 'en';
  }

  String get effectiveLocaleCode => resolveEffectiveLocaleCode(localeCode);

  Locale get locale => Locale(effectiveLocaleCode);

  bool get isPersian => locale.languageCode == 'fa';

  /// True when the user selected Free Smart Connect mode (Turbo -> Global fallback).
  bool get isSmartConnect =>
      preferredRelayId == 'auto' &&
      routeMode == AzadiRouteMode.smartConnect;

  /// True when the user selected Free Turbo mode (direct Aether MASQUE only).
  bool get isTurboMode =>
      preferredRelayId == 'auto' &&
      routeMode == AzadiRouteMode.autoDirect;

  /// True when the user selected Free Global (Anti-Sanction & AI) mode
  /// routed directly via `sing-box` `VLESS + XTLS-Vision + Reality`.
  bool get isGlobalAntiSanction =>
      preferredRelayId == 'auto' &&
      routeMode == AzadiRouteMode.globalReality;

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
    bool? quickSettingsTilePromptShown,
    WindowsConnectionMode? windowsConnectionMode,
    CloseButtonBehavior? closeButtonBehavior,
    bool? launchOnStartup,
    WindowsStartupMode? windowsStartupMode,
    bool? autoConnectOnLaunch,
    bool? killSwitchEnabled,
    bool? anonymousDiagnosticsEnabled,
    String? preferredRelayId,
    List<String>? favoriteRelayIds,
    String? customDnsServer,
    AzadiRouteMode? routeMode,
    AetherProtocol? aetherProtocol,
    String? exitCountryCode,
    AetherScanMode? aetherScanMode,
    DpiNoiseProfile? dpiNoise,
    bool? tlsFragmentEnabled,
    String? tlsFragmentSize,
    String? tlsFragmentDelay,
    bool? echEnabled,
    AetherIpPreference? ipPreference,
    int? customMtu,
    String? upstreamProxyUrl,
    String? lastSuccessfulMasqueVariant,
    bool? splitTunnelingEnabled,
    String? splitTunnelingMode,
    List<String>? splitTunnelingApps,
    List<String>? splitTunnelingDomains,
    List<String>? splitTunnelingIps,
    bool? splitTunnelingExcludeLan,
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
      quickSettingsTilePromptShown:
          quickSettingsTilePromptShown ?? this.quickSettingsTilePromptShown,
      windowsConnectionMode:
          windowsConnectionMode ?? this.windowsConnectionMode,
      closeButtonBehavior: closeButtonBehavior ?? this.closeButtonBehavior,
      launchOnStartup: launchOnStartup ?? this.launchOnStartup,
      windowsStartupMode: windowsStartupMode ?? this.windowsStartupMode,
      autoConnectOnLaunch: autoConnectOnLaunch ?? this.autoConnectOnLaunch,
      killSwitchEnabled: killSwitchEnabled ?? this.killSwitchEnabled,
      anonymousDiagnosticsEnabled:
          anonymousDiagnosticsEnabled ?? this.anonymousDiagnosticsEnabled,
      preferredRelayId: preferredRelayId ?? this.preferredRelayId,
      favoriteRelayIds: favoriteRelayIds ?? this.favoriteRelayIds,
      customDnsServer: customDnsServer ?? this.customDnsServer,
      routeMode: routeMode ?? this.routeMode,
      aetherProtocol: aetherProtocol ?? this.aetherProtocol,
      exitCountryCode: exitCountryCode ?? this.exitCountryCode,
      aetherScanMode: aetherScanMode ?? this.aetherScanMode,
      dpiNoise: dpiNoise ?? this.dpiNoise,
      tlsFragmentEnabled: tlsFragmentEnabled ?? this.tlsFragmentEnabled,
      tlsFragmentSize: tlsFragmentSize ?? this.tlsFragmentSize,
      tlsFragmentDelay: tlsFragmentDelay ?? this.tlsFragmentDelay,
      echEnabled: echEnabled ?? this.echEnabled,
      ipPreference: ipPreference ?? this.ipPreference,
      customMtu: customMtu ?? this.customMtu,
      upstreamProxyUrl: upstreamProxyUrl ?? this.upstreamProxyUrl,
      lastSuccessfulMasqueVariant:
          lastSuccessfulMasqueVariant ?? this.lastSuccessfulMasqueVariant,
      splitTunnelingEnabled:
          splitTunnelingEnabled ?? this.splitTunnelingEnabled,
      splitTunnelingMode: splitTunnelingMode ?? this.splitTunnelingMode,
      splitTunnelingApps: splitTunnelingApps ?? this.splitTunnelingApps,
      splitTunnelingDomains:
          splitTunnelingDomains ?? this.splitTunnelingDomains,
      splitTunnelingIps: splitTunnelingIps ?? this.splitTunnelingIps,
      splitTunnelingExcludeLan:
          splitTunnelingExcludeLan ?? this.splitTunnelingExcludeLan,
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
            other.quickSettingsTilePromptShown == quickSettingsTilePromptShown &&
            other.windowsConnectionMode == windowsConnectionMode &&
            other.closeButtonBehavior == closeButtonBehavior &&
            other.launchOnStartup == launchOnStartup &&
            other.windowsStartupMode == windowsStartupMode &&
            other.autoConnectOnLaunch == autoConnectOnLaunch &&
            other.killSwitchEnabled == killSwitchEnabled &&
            other.anonymousDiagnosticsEnabled == anonymousDiagnosticsEnabled &&
            other.preferredRelayId == preferredRelayId &&
            _listEquals(other.favoriteRelayIds, favoriteRelayIds) &&
            other.customDnsServer == customDnsServer &&
            other.routeMode == routeMode &&
            other.aetherProtocol == aetherProtocol &&
            other.exitCountryCode == exitCountryCode &&
            other.aetherScanMode == aetherScanMode &&
            other.dpiNoise == dpiNoise &&
            other.tlsFragmentEnabled == tlsFragmentEnabled &&
            other.tlsFragmentSize == tlsFragmentSize &&
            other.tlsFragmentDelay == tlsFragmentDelay &&
            other.echEnabled == echEnabled &&
            other.ipPreference == ipPreference &&
            other.customMtu == customMtu &&
            other.upstreamProxyUrl == upstreamProxyUrl &&
            other.lastSuccessfulMasqueVariant == lastSuccessfulMasqueVariant &&
            other.splitTunnelingEnabled == splitTunnelingEnabled &&
            other.splitTunnelingMode == splitTunnelingMode &&
            _listEquals(other.splitTunnelingApps, splitTunnelingApps) &&
            _listEquals(other.splitTunnelingDomains, splitTunnelingDomains) &&
            _listEquals(other.splitTunnelingIps, splitTunnelingIps) &&
            other.splitTunnelingExcludeLan == splitTunnelingExcludeLan);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
        themeMode,
        localeCode,
        audioConnectionAndAlerts,
        audioSplashChime,
        audioTactileClicks,
        windowsSplashMode,
        skipSplashScreen,
        smartRouteEnabled,
        vpnDisclosureAccepted,
        quickSettingsTilePromptShown,
        windowsConnectionMode,
        closeButtonBehavior,
        launchOnStartup,
        windowsStartupMode,
        autoConnectOnLaunch,
        killSwitchEnabled,
        anonymousDiagnosticsEnabled,
        preferredRelayId,
        Object.hashAll(favoriteRelayIds),
        customDnsServer,
        routeMode,
        aetherProtocol,
        exitCountryCode,
        aetherScanMode,
        dpiNoise,
        tlsFragmentEnabled,
        tlsFragmentSize,
        tlsFragmentDelay,
        echEnabled,
        ipPreference,
        customMtu,
        upstreamProxyUrl,
        lastSuccessfulMasqueVariant,
        splitTunnelingEnabled,
        splitTunnelingMode,
        Object.hashAll(splitTunnelingApps),
        Object.hashAll(splitTunnelingDomains),
        Object.hashAll(splitTunnelingIps),
        splitTunnelingExcludeLan,
      ]);

  static bool _listEquals(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
