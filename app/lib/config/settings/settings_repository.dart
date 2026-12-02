import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';

/// Persists non-sensitive UI, audio, and connection preferences locally on device.
class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferences _prefs;

  static const String _keyThemeMode = 'appearance.themeMode';
  static const String _keyLocaleCode = 'appearance.localeCode';
  static const String _keyAudioConnectionAndAlerts =
      'audio.connectionAndAlerts';
  static const String _keyAudioSplashChime = 'audio.splashChime';
  static const String _keyAudioTactileClicks = 'audio.tactileClicks';
  static const String _keyWindowsSplashMode = 'appearance.windowsSplashMode';
  static const String _keySkipSplashScreen = 'appearance.skipSplashScreen';
  static const String _keySmartRouteEnabled = 'vpn.smartRouteEnabled';
  static const String _keyVpnDisclosureAccepted = 'vpn.disclosureAccepted';
  static const String _keyWindowsConnectionMode = 'windows.connectionMode';
  static const String _keyCloseButtonBehavior = 'windows.closeButtonBehavior';
  static const String _keyLaunchOnStartup = 'windows.launchOnStartup';
  static const String _keyWindowsStartupMode = 'windows.startupMode';
  static const String _keyAutoConnectOnLaunch = 'vpn.autoConnectOnLaunch';
  static const String _keyAnonymousDiagnostics =
      'telemetry.anonymousDiagnosticsEnabled';
  static const String _keyRemoteConfigJson = 'remote.verifiedConfigJson';
  static const String _keyRemoteConfigSig = 'remote.verifiedSigText';
  static const String _keyDismissedAnnouncements =
      'remote.dismissedAnnouncementIds';
  static const String _keyAdHistoryPrefix = 'remote.adHistory.';
  static const String _keyPreferredRelayId = 'vpn.preferredRelayId';
  static const String _keyFavoriteRelayIds = 'vpn.favoriteRelayIds';
  static const String _keyCustomDnsServer = 'vpn.customDnsServer';

  AppSettings load() {
    final themeString = _prefs.getString(_keyThemeMode);
    final themeMode = switch (themeString) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    final localeCode = _prefs.getString(_keyLocaleCode);
    final normalizedLocale = localeCode == 'fa' ? 'fa' : 'en';

    final splashModeString = _prefs.getString(_keyWindowsSplashMode);
    final windowsSplashMode = splashModeString == 'floating-card'
        ? WindowsSplashMode.floatingCard
        : WindowsSplashMode.inWindowSeamless;

    final connModeString = _prefs.getString(_keyWindowsConnectionMode);
    final windowsConnectionMode = switch (connModeString) {
      'system-proxy' => WindowsConnectionMode.systemProxy,
      'local-proxy' => WindowsConnectionMode.localProxy,
      _ => WindowsConnectionMode.tun,
    };

    final closeBehaviorString = _prefs.getString(_keyCloseButtonBehavior);
    final closeButtonBehavior = switch (closeBehaviorString) {
      'minimize_to_tray' => CloseButtonBehavior.minimizeToTray,
      'quit_completely' => CloseButtonBehavior.quitCompletely,
      _ => CloseButtonBehavior.askEveryTime,
    };

    final startupModeString = _prefs.getString(_keyWindowsStartupMode);
    final windowsStartupMode = startupModeString == 'open-window'
        ? WindowsStartupMode.openWindow
        : WindowsStartupMode.silentInTray;

    return AppSettings(
      themeMode: themeMode,
      localeCode: normalizedLocale,
      audioConnectionAndAlerts:
          _prefs.getBool(_keyAudioConnectionAndAlerts) ?? true,
      audioSplashChime: _prefs.getBool(_keyAudioSplashChime) ?? true,
      audioTactileClicks: _prefs.getBool(_keyAudioTactileClicks) ?? false,
      windowsSplashMode: windowsSplashMode,
      skipSplashScreen: _prefs.getBool(_keySkipSplashScreen) ?? false,
      smartRouteEnabled: _prefs.getBool(_keySmartRouteEnabled) ?? true,
      vpnDisclosureAccepted: _prefs.getBool(_keyVpnDisclosureAccepted) ?? false,
      windowsConnectionMode: windowsConnectionMode,
      closeButtonBehavior: closeButtonBehavior,
      launchOnStartup: _prefs.getBool(_keyLaunchOnStartup) ?? false,
      windowsStartupMode: windowsStartupMode,
      autoConnectOnLaunch: _prefs.getBool(_keyAutoConnectOnLaunch) ?? false,
      anonymousDiagnosticsEnabled:
          _prefs.getBool(_keyAnonymousDiagnostics) ?? true,
      preferredRelayId: _prefs.getString(_keyPreferredRelayId) ?? 'auto',
      favoriteRelayIds:
          _prefs.getStringList(_keyFavoriteRelayIds) ?? const <String>[],
      customDnsServer: _prefs.getString(_keyCustomDnsServer) ?? '1.1.1.1',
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
    await _prefs.setString(_keyLocaleCode, localeCode == 'fa' ? 'fa' : 'en');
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

  Future<void> saveWindowsSplashMode(WindowsSplashMode mode) async {
    final value = switch (mode) {
      WindowsSplashMode.inWindowSeamless => 'in-window-seamless',
      WindowsSplashMode.floatingCard => 'floating-card',
    };
    await _prefs.setString(_keyWindowsSplashMode, value);
  }

  Future<void> saveSkipSplashScreen(bool skip) async {
    await _prefs.setBool(_keySkipSplashScreen, skip);
  }

  Future<void> saveSmartRouteEnabled(bool enabled) async {
    await _prefs.setBool(_keySmartRouteEnabled, enabled);
  }

  Future<void> saveVpnDisclosureAccepted(bool accepted) async {
    await _prefs.setBool(_keyVpnDisclosureAccepted, accepted);
  }

  Future<void> saveWindowsConnectionMode(WindowsConnectionMode mode) async {
    final value = switch (mode) {
      WindowsConnectionMode.tun => 'tun',
      WindowsConnectionMode.systemProxy => 'system-proxy',
      WindowsConnectionMode.localProxy => 'local-proxy',
    };
    await _prefs.setString(_keyWindowsConnectionMode, value);
  }

  Future<void> saveLaunchOnStartup(bool enabled) async {
    await _prefs.setBool(_keyLaunchOnStartup, enabled);
  }

  Future<void> saveWindowsStartupMode(WindowsStartupMode mode) async {
    final value = switch (mode) {
      WindowsStartupMode.silentInTray => 'silent-in-tray',
      WindowsStartupMode.openWindow => 'open-window',
    };
    await _prefs.setString(_keyWindowsStartupMode, value);
  }

  Future<void> saveAutoConnectOnLaunch(bool enabled) async {
    await _prefs.setBool(_keyAutoConnectOnLaunch, enabled);
  }

  Future<void> saveAnonymousDiagnosticsEnabled(bool enabled) async {
    await _prefs.setBool(_keyAnonymousDiagnostics, enabled);
  }

  Future<void> savePreferredRelayId(String relayId) async {
    await _prefs.setString(_keyPreferredRelayId, relayId);
  }

  Future<void> saveFavoriteRelayIds(List<String> ids) async {
    await _prefs.setStringList(_keyFavoriteRelayIds, ids);
  }

  Future<void> saveCustomDnsServer(String dnsServer) async {
    await _prefs.setString(_keyCustomDnsServer, dnsServer);
  }

  Future<void> saveCloseButtonBehavior(CloseButtonBehavior behavior) async {
    final value = switch (behavior) {
      CloseButtonBehavior.askEveryTime => 'ask_every_time',
      CloseButtonBehavior.minimizeToTray => 'minimize_to_tray',
      CloseButtonBehavior.quitCompletely => 'quit_completely',
    };
    await _prefs.setString(_keyCloseButtonBehavior, value);
  }

  ({String configJson, String signatureText})? loadVerifiedRemoteConfigCache() {
    final jsonText = _prefs.getString(_keyRemoteConfigJson);
    final sigText = _prefs.getString(_keyRemoteConfigSig);
    if (jsonText == null ||
        jsonText.isEmpty ||
        sigText == null ||
        sigText.isEmpty) {
      return null;
    }
    return (configJson: jsonText, signatureText: sigText);
  }

  Future<void> saveVerifiedRemoteConfigCache({
    required String configJson,
    required String signatureText,
  }) async {
    await _prefs.setString(_keyRemoteConfigJson, configJson);
    await _prefs.setString(_keyRemoteConfigSig, signatureText);
  }

  List<String> loadDismissedAnnouncementIds() {
    return _prefs.getStringList(_keyDismissedAnnouncements) ?? const <String>[];
  }

  Future<void> addDismissedAnnouncementId(String id) async {
    final current = loadDismissedAnnouncementIds().toList(growable: true);
    if (!current.contains(id)) {
      current.add(id);
      if (current.length > 50) {
        current.removeRange(0, current.length - 50);
      }
      await _prefs.setStringList(_keyDismissedAnnouncements, current);
    }
  }

  List<int> loadAdImpressionEpochs(String campaignId) {
    final raw =
        _prefs.getStringList('$_keyAdHistoryPrefix$campaignId') ?? const <String>[];
    return raw.map(int.tryParse).whereType<int>().toList(growable: false);
  }

  Future<void> recordAdImpressionEpoch(String campaignId, int epochMs) async {
    final cutoff = epochMs - const Duration(days: 7).inMilliseconds;
    final list = loadAdImpressionEpochs(campaignId)
        .where((e) => e >= cutoff)
        .map((e) => e.toString())
        .toList(growable: true)
      ..add(epochMs.toString());
    await _prefs.setStringList('$_keyAdHistoryPrefix$campaignId', list);
  }
}
