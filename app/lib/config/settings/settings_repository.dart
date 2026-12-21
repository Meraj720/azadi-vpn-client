import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';

/// Persists non-sensitive UI, audio, and connection preferences locally on device.
class SettingsRepository {
  SettingsRepository(
    this._prefs, {
    this.readWindowsDefaultLocale,
  });

  final SharedPreferences _prefs;
  final String? Function()? readWindowsDefaultLocale;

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
  static const String _keyQuickSettingsTilePromptShown =
      'android.quickSettingsTilePromptShown';
  static const String _keyWindowsConnectionMode = 'windows.connectionMode';
  static const String _keyCloseButtonBehavior = 'windows.closeButtonBehavior';
  static const String _keyLaunchOnStartup = 'windows.launchOnStartup';
  static const String _keyWindowsStartupMode = 'windows.startupMode';
  static const String _keyAutoConnectOnLaunch = 'vpn.autoConnectOnLaunch';
  static const String _keyKillSwitchEnabled = 'vpn.killSwitchEnabled';
  static const String _keyAnonymousDiagnostics =
      'telemetry.anonymousDiagnosticsEnabled';
  static const String _keyRemoteConfigJson = 'remote.verifiedConfigJson';
  static const String _keyRemoteConfigSig = 'remote.verifiedSigText';
  static const String _keyRemoteLastValidRevision =
      'remote.v2.lastValidRevision';
  static const String _keyRemoteLastNotifiedRevision =
      'remote.v2.lastNotifiedRevision';
  static const String _keyRemoteCohortId = 'remote.v2.cohortId';
  static const String _keyRemoteCohortWeek = 'remote.v2.cohortWeekEpoch';
  static const String _keyDismissedAnnouncements =
      'remote.dismissedAnnouncementIds';
  static const String _keyAdHistoryPrefix = 'remote.adHistory.';
  static const String _keyPreferredRelayId = 'vpn.preferredRelayId';
  static const String _keyFavoriteRelayIds = 'vpn.favoriteRelayIds';
  static const String _keyCustomDnsServer = 'vpn.customDnsServer';
  static const String _keyRouteMode = 'vpn.routeMode';
  static const String _keyAetherProtocol = 'vpn.aetherProtocol';
  static const String _keyExitCountryCode = 'vpn.exitCountryCode';
  static const String _keyAetherScanMode = 'vpn.aetherScanMode';
  static const String _keyDpiNoise = 'vpn.dpiNoise';
  static const String _keyTlsFragmentEnabled = 'vpn.tlsFragmentEnabled';
  static const String _keyTlsFragmentSize = 'vpn.tlsFragmentSize';
  static const String _keyTlsFragmentDelay = 'vpn.tlsFragmentDelay';
  static const String _keyEchEnabled = 'vpn.echEnabled';
  static const String _keyIpPreference = 'vpn.ipPreference';
  static const String _keyCustomMtu = 'vpn.customMtu';
  static const String _keyUpstreamProxyUrl = 'vpn.upstreamProxyUrl';
  static const String _keyLastMasqueVariant = 'vpn.lastSuccessfulMasqueVariant';
  static const String _keyGeoRulesLastUpdatedMs = 'vpn.geoRulesLastUpdatedMs';
  static const String _keySplitTunnelingEnabled = 'vpn.splitTunnelingEnabled';
  static const String _keySplitTunnelingMode = 'vpn.splitTunnelingMode';
  static const String _keySplitTunnelingApps = 'vpn.splitTunnelingApps';
  static const String _keySplitTunnelingDomains = 'vpn.splitTunnelingDomains';
  static const String _keySplitTunnelingIps = 'vpn.splitTunnelingIps';
  static const String _keySplitTunnelingExcludeLan =
      'vpn.splitTunnelingExcludeLan';
  static const String _keySmartConnectWinners = 'vpn.smartConnectWinners';
  static const String _keyMasqueVariantsByNetwork =
      'vpn.masqueVariantsByNetwork';

  /// Reads `default_locale.txt` next to the running Windows executable
  /// (written by the Inno Setup installer). Returns `'fa'`, `'en'`, or `null`.
  static String? readDefaultLocaleFileNextToExecutable({
    String? executablePath,
  }) {
    try {
      final resolved = executablePath ?? Platform.resolvedExecutable;
      if (resolved.trim().isEmpty) return null;
      final dir = File(resolved).parent;
      final file = File(
        '${dir.path}${Platform.pathSeparator}default_locale.txt',
      );
      if (!file.existsSync()) return null;
      final raw = file.readAsStringSync().trim().toLowerCase();
      if (raw == 'fa' || raw == 'en') return raw;
      return null;
    } on Object {
      return null;
    }
  }

  AppSettings load() {
    final themeString = _prefs.getString(_keyThemeMode);
    final themeMode = switch (themeString) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    final localeCode = _prefs.getString(_keyLocaleCode);
    final String normalizedLocale;
    if (localeCode == 'en' || localeCode == 'fa') {
      normalizedLocale = localeCode!;
    } else if (localeCode != null) {
      normalizedLocale = 'system';
    } else if (!kIsWeb &&
        (Platform.isWindows || readWindowsDefaultLocale != null)) {
      final installerLocale = readWindowsDefaultLocale != null
          ? readWindowsDefaultLocale!()
          : readDefaultLocaleFileNextToExecutable();
      normalizedLocale = switch (installerLocale?.trim().toLowerCase()) {
        'fa' => 'fa',
        'en' => 'en',
        _ => 'system',
      };
    } else {
      normalizedLocale = 'system';
    }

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
      quickSettingsTilePromptShown:
          _prefs.getBool(_keyQuickSettingsTilePromptShown) ?? false,
      windowsConnectionMode: windowsConnectionMode,
      closeButtonBehavior: closeButtonBehavior,
      launchOnStartup: _prefs.getBool(_keyLaunchOnStartup) ?? false,
      windowsStartupMode: windowsStartupMode,
      autoConnectOnLaunch: _prefs.getBool(_keyAutoConnectOnLaunch) ?? false,
      killSwitchEnabled: _prefs.getBool(_keyKillSwitchEnabled) ?? false,
      anonymousDiagnosticsEnabled:
          _prefs.getBool(_keyAnonymousDiagnostics) ?? true,
      preferredRelayId: _prefs.getString(_keyPreferredRelayId) ?? 'auto',
      favoriteRelayIds:
          _prefs.getStringList(_keyFavoriteRelayIds) ?? const <String>[],
      customDnsServer: _prefs.getString(_keyCustomDnsServer) ?? '1.1.1.1',
      routeMode:
          AzadiRouteMode.fromStorageKey(_prefs.getString(_keyRouteMode)),
      aetherProtocol: AetherProtocol.fromStorageKey(
        _prefs.getString(_keyAetherProtocol),
      ),
      exitCountryCode:
          AzadiCountries.normalizeCode(_prefs.getString(_keyExitCountryCode)),
      aetherScanMode:
          AetherScanMode.fromCliValue(_prefs.getString(_keyAetherScanMode)),
      dpiNoise: DpiNoiseProfile.fromCliValue(_prefs.getString(_keyDpiNoise)),
      tlsFragmentEnabled: _prefs.getBool(_keyTlsFragmentEnabled) ?? false,
      tlsFragmentSize: VpnOptionValidators.sanitizeFragmentSpec(
        _prefs.getString(_keyTlsFragmentSize),
        fallback: '8-16',
      ),
      tlsFragmentDelay: VpnOptionValidators.sanitizeFragmentSpec(
        _prefs.getString(_keyTlsFragmentDelay),
        fallback: '2-10',
      ),
      echEnabled: _prefs.getBool(_keyEchEnabled) ?? false,
      ipPreference:
          AetherIpPreference.fromCliValue(_prefs.getString(_keyIpPreference)),
      customMtu: (_prefs.getInt(_keyCustomMtu) ?? 1280).clamp(1200, 1500),
      upstreamProxyUrl: VpnOptionValidators.sanitizeUpstreamProxyUrl(
        _prefs.getString(_keyUpstreamProxyUrl),
      ),
      lastSuccessfulMasqueVariant: switch (
          _prefs.getString(_keyLastMasqueVariant)) {
        'h2' => 'h2',
        'h2_frag' => 'h2_frag',
        _ => 'quic',
      },
      splitTunnelingEnabled: _prefs.getBool(_keySplitTunnelingEnabled) ?? false,
      splitTunnelingMode: VpnOptionValidators.normalizeSplitTunnelingMode(
        _prefs.getString(_keySplitTunnelingMode),
      ),
      splitTunnelingApps: VpnOptionValidators.sanitizeSplitTunnelingAppsForPlatform(
        _prefs.getStringList(_keySplitTunnelingApps) ?? const <String>[],
      ),
      splitTunnelingDomains: VpnOptionValidators.sanitizeDomainRules(
        _prefs.getStringList(_keySplitTunnelingDomains) ?? const <String>[],
      ),
      splitTunnelingIps: VpnOptionValidators.sanitizeIpCidrRules(
        _prefs.getStringList(_keySplitTunnelingIps) ?? const <String>[],
      ),
      splitTunnelingExcludeLan:
          _prefs.getBool(_keySplitTunnelingExcludeLan) ?? true,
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
    final normalized = switch (localeCode) {
      'en' => 'en',
      'fa' => 'fa',
      _ => 'system',
    };
    await _prefs.setString(_keyLocaleCode, normalized);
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

  Future<void> saveQuickSettingsTilePromptShown(bool shown) async {
    await _prefs.setBool(_keyQuickSettingsTilePromptShown, shown);
  }

  /// Zero-PII map of SHA-256 network keys -> last winning Smart Connect transport.
  Map<String, String> loadSmartConnectWinners() {
    final raw = _prefs.getString(_keySmartConnectWinners);
    if (raw == null || raw.trim().isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, String>{};
      final out = <String, String>{};
      for (final entry in decoded.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) {
          out[k] = v;
        }
      }
      return out;
    } on Object {
      return const <String, String>{};
    }
  }

  Future<void> saveSmartConnectWinners(Map<String, String> winners) async {
    await _prefs.setString(_keySmartConnectWinners, jsonEncode(winners));
  }

  /// Zero-PII map of SHA-256 network keys -> last winning MASQUE carrier
  /// (`quic`, `h2`, or `h2_frag`) so UDP-blocked Wi-Fi and UDP-open cellular
  /// networks each remember their own fastest transport independently.
  Map<String, String> loadMasqueVariantsByNetwork() {
    final raw = _prefs.getString(_keyMasqueVariantsByNetwork);
    if (raw == null || raw.trim().isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, String>{};
      final out = <String, String>{};
      for (final entry in decoded.entries) {
        final k = entry.key.toString().trim();
        final v = entry.value?.toString().trim().toLowerCase() ?? '';
        if (k.isNotEmpty && (v == 'quic' || v == 'h2' || v == 'h2_frag')) {
          out[k] = v;
        }
      }
      return out;
    } on Object {
      return const <String, String>{};
    }
  }

  Future<void> saveMasqueVariantsByNetwork(Map<String, String> variants) async {
    await _prefs.setString(_keyMasqueVariantsByNetwork, jsonEncode(variants));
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

  Future<void> saveKillSwitchEnabled(bool enabled) async {
    await _prefs.setBool(_keyKillSwitchEnabled, enabled);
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

  Future<void> saveRouteMode(AzadiRouteMode mode) async {
    await _prefs.setString(_keyRouteMode, mode.storageKey);
  }

  Future<void> saveAetherProtocol(AetherProtocol protocol) async {
    await _prefs.setString(_keyAetherProtocol, protocol.storageKey);
  }

  Future<void> saveExitCountryCode(String code) async {
    await _prefs.setString(
      _keyExitCountryCode,
      AzadiCountries.normalizeCode(code),
    );
  }

  Future<void> saveAetherScanMode(AetherScanMode mode) async {
    await _prefs.setString(_keyAetherScanMode, mode.cliValue);
  }

  Future<void> saveDpiNoise(DpiNoiseProfile profile) async {
    await _prefs.setString(_keyDpiNoise, profile.cliValue);
  }

  Future<void> saveTlsFragmentEnabled(bool enabled) async {
    await _prefs.setBool(_keyTlsFragmentEnabled, enabled);
  }

  Future<void> saveTlsFragmentSize(String spec) async {
    await _prefs.setString(_keyTlsFragmentSize, spec);
  }

  Future<void> saveTlsFragmentDelay(String spec) async {
    await _prefs.setString(_keyTlsFragmentDelay, spec);
  }

  Future<void> saveEchEnabled(bool enabled) async {
    await _prefs.setBool(_keyEchEnabled, enabled);
  }

  Future<void> saveIpPreference(AetherIpPreference pref) async {
    await _prefs.setString(_keyIpPreference, pref.cliValue);
  }

  Future<void> saveCustomMtu(int mtu) async {
    await _prefs.setInt(_keyCustomMtu, mtu.clamp(1200, 1500));
  }

  Future<void> saveUpstreamProxyUrl(String url) async {
    await _prefs.setString(_keyUpstreamProxyUrl, url);
  }

  Future<void> saveLastSuccessfulMasqueVariant(String variant) async {
    await _prefs.setString(_keyLastMasqueVariant, variant);
  }

  Future<void> saveSplitTunnelingEnabled(bool enabled) async {
    await _prefs.setBool(_keySplitTunnelingEnabled, enabled);
  }

  Future<void> saveSplitTunnelingMode(String mode) async {
    await _prefs.setString(
      _keySplitTunnelingMode,
      VpnOptionValidators.normalizeSplitTunnelingMode(mode),
    );
  }

  Future<void> saveSplitTunnelingApps(List<String> apps) async {
    await _prefs.setStringList(
      _keySplitTunnelingApps,
      VpnOptionValidators.sanitizeSplitTunnelingAppsForPlatform(apps),
    );
  }

  Future<void> saveSplitTunnelingDomains(List<String> domains) async {
    await _prefs.setStringList(
      _keySplitTunnelingDomains,
      VpnOptionValidators.sanitizeDomainRules(domains),
    );
  }

  Future<void> saveSplitTunnelingIps(List<String> ips) async {
    await _prefs.setStringList(
      _keySplitTunnelingIps,
      VpnOptionValidators.sanitizeIpCidrRules(ips),
    );
  }

  Future<void> saveSplitTunnelingExcludeLan(bool excludeLan) async {
    await _prefs.setBool(_keySplitTunnelingExcludeLan, excludeLan);
  }

  int? loadGeoRulesLastUpdatedMs() => _prefs.getInt(_keyGeoRulesLastUpdatedMs);

  Future<void> saveGeoRulesLastUpdatedMs(int timestampMs) async {
    await _prefs.setInt(_keyGeoRulesLastUpdatedMs, timestampMs);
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

  int loadLastValidRevision() => _prefs.getInt(_keyRemoteLastValidRevision) ?? 0;

  Future<void> saveLastValidRevision(int revision) async {
    if (revision <= 0) return;
    final current = loadLastValidRevision();
    if (revision > current) {
      await _prefs.setInt(_keyRemoteLastValidRevision, revision);
    }
  }

  int loadLastNotifiedRevision() =>
      _prefs.getInt(_keyRemoteLastNotifiedRevision) ?? 0;

  Future<void> saveLastNotifiedRevision(int revision) async {
    if (revision <= 0) return;
    final current = loadLastNotifiedRevision();
    if (revision > current) {
      await _prefs.setInt(_keyRemoteLastNotifiedRevision, revision);
    }
  }

  /// Ephemeral, non-PII random cohort token rotated every 7 days for v2
  /// Control Plane Subset Partitioning (`docs/08` §5).
  Future<String> loadOrRotateWeeklyCohortId({DateTime? nowUtc}) async {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final weekEpoch = now.millisecondsSinceEpoch ~/ const Duration(days: 7).inMilliseconds;
    final savedWeek = _prefs.getInt(_keyRemoteCohortWeek) ?? -1;
    final savedId = _prefs.getString(_keyRemoteCohortId) ?? '';
    if (savedWeek == weekEpoch &&
        RegExp(r'^[A-Za-z0-9_-]{12,64}$').hasMatch(savedId)) {
      return savedId;
    }

    final rng = Random.secure();
    const alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-';
    final nextId = List<String>.generate(
      24,
      (_) => alphabet[rng.nextInt(alphabet.length)],
    ).join();
    await _prefs.setInt(_keyRemoteCohortWeek, weekEpoch);
    await _prefs.setString(_keyRemoteCohortId, nextId);
    return nextId;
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
