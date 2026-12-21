import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../platform/window/window_bridge.dart';
import 'app_settings.dart';
import 'settings_repository.dart';

/// Must be overridden in `ProviderScope` at app startup with an initialized repository.
final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  throw UnimplementedError(
    'settingsRepositoryProvider must be overridden in main.dart',
  );
});

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    return ref.watch(settingsRepositoryProvider).load();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await ref.read(settingsRepositoryProvider).saveThemeMode(mode);
  }

  Future<void> toggleTheme({Brightness? resolvedBrightness}) async {
    final isCurrentlyDark = switch (state.themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => (resolvedBrightness ?? Brightness.dark) == Brightness.dark,
    };
    await setThemeMode(isCurrentlyDark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> setLocaleCode(String localeCode) async {
    final normalized = switch (localeCode) {
      'en' => 'en',
      'fa' => 'fa',
      _ => 'system',
    };
    state = state.copyWith(localeCode: normalized);
    await ref.read(settingsRepositoryProvider).saveLocaleCode(normalized);
  }

  Future<void> toggleLocale() async {
    await setLocaleCode(state.effectiveLocaleCode == 'fa' ? 'en' : 'fa');
  }

  Future<void> setAudioConnectionAndAlerts(bool enabled) async {
    state = state.copyWith(audioConnectionAndAlerts: enabled);
    await ref
        .read(settingsRepositoryProvider)
        .saveAudioConnectionAndAlerts(enabled);
  }

  Future<void> setAudioSplashChime(bool enabled) async {
    state = state.copyWith(audioSplashChime: enabled);
    await ref.read(settingsRepositoryProvider).saveAudioSplashChime(enabled);
  }

  Future<void> setAudioTactileClicks(bool enabled) async {
    state = state.copyWith(audioTactileClicks: enabled);
    await ref.read(settingsRepositoryProvider).saveAudioTactileClicks(enabled);
  }

  Future<void> setWindowsSplashMode(WindowsSplashMode mode) async {
    state = state.copyWith(windowsSplashMode: mode);
    await ref.read(settingsRepositoryProvider).saveWindowsSplashMode(mode);
  }

  Future<void> setSkipSplashScreen(bool skip) async {
    state = state.copyWith(skipSplashScreen: skip);
    await ref.read(settingsRepositoryProvider).saveSkipSplashScreen(skip);
  }

  Future<void> setSmartRouteEnabled(bool enabled) async {
    state = state.copyWith(smartRouteEnabled: enabled);
    await ref.read(settingsRepositoryProvider).saveSmartRouteEnabled(enabled);
  }

  Future<void> setVpnDisclosureAccepted(bool accepted) async {
    state = state.copyWith(vpnDisclosureAccepted: accepted);
    await ref
        .read(settingsRepositoryProvider)
        .saveVpnDisclosureAccepted(accepted);
  }

  Future<void> setQuickSettingsTilePromptShown(bool shown) async {
    state = state.copyWith(quickSettingsTilePromptShown: shown);
    await ref
        .read(settingsRepositoryProvider)
        .saveQuickSettingsTilePromptShown(shown);
  }

  Future<void> setWindowsConnectionMode(WindowsConnectionMode mode) async {
    state = state.copyWith(windowsConnectionMode: mode);
    await ref.read(settingsRepositoryProvider).saveWindowsConnectionMode(mode);
  }

  Future<void> setCloseButtonBehavior(CloseButtonBehavior behavior) async {
    state = state.copyWith(closeButtonBehavior: behavior);
    await ref
        .read(settingsRepositoryProvider)
        .saveCloseButtonBehavior(behavior);
  }

  Future<void> setLaunchOnStartup(bool enabled) async {
    final enablingFromOff = !state.launchOnStartup && enabled;
    final nextSkipSplash = enablingFromOff ? true : state.skipSplashScreen;
    state = state.copyWith(
      launchOnStartup: enabled,
      skipSplashScreen: nextSkipSplash,
    );
    final repo = ref.read(settingsRepositoryProvider);
    await repo.saveLaunchOnStartup(enabled);
    if (enablingFromOff) {
      await repo.saveSkipSplashScreen(true);
    }
    await ref.read(windowBridgeProvider).setLaunchOnStartup(
          enabled,
          silentInTray:
              state.windowsStartupMode == WindowsStartupMode.silentInTray,
        );
  }

  Future<void> setWindowsStartupMode(WindowsStartupMode mode) async {
    state = state.copyWith(windowsStartupMode: mode);
    await ref.read(settingsRepositoryProvider).saveWindowsStartupMode(mode);
    if (state.launchOnStartup) {
      await ref.read(windowBridgeProvider).setLaunchOnStartup(
            true,
            silentInTray: mode == WindowsStartupMode.silentInTray,
          );
    }
  }

  Future<void> setAutoConnectOnLaunch(bool enabled) async {
    state = state.copyWith(autoConnectOnLaunch: enabled);
    await ref.read(settingsRepositoryProvider).saveAutoConnectOnLaunch(enabled);
  }

  Future<void> setKillSwitchEnabled(bool enabled) async {
    state = state.copyWith(killSwitchEnabled: enabled);
    await ref.read(settingsRepositoryProvider).saveKillSwitchEnabled(enabled);
  }

  Future<void> setAnonymousDiagnosticsEnabled(bool enabled) async {
    state = state.copyWith(anonymousDiagnosticsEnabled: enabled);
    await ref
        .read(settingsRepositoryProvider)
        .saveAnonymousDiagnosticsEnabled(enabled);
  }

  Future<void> setPreferredRelayId(String relayId) async {
    final normalized = relayId.trim().isEmpty ? 'auto' : relayId.trim();
    state = state.copyWith(preferredRelayId: normalized);
    await ref.read(settingsRepositoryProvider).savePreferredRelayId(normalized);
  }

  Future<void> toggleFavoriteRelay(String relayId) async {
    final list = state.favoriteRelayIds.toList(growable: true);
    if (list.contains(relayId)) {
      list.remove(relayId);
    } else {
      list.add(relayId);
    }
    state = state.copyWith(favoriteRelayIds: List<String>.unmodifiable(list));
    await ref.read(settingsRepositoryProvider).saveFavoriteRelayIds(list);
  }

  Future<void> setCustomDnsServer(String dnsServer) async {
    const allowed = <String>{'1.1.1.1', '8.8.8.8', '9.9.9.9'};
    final normalized = allowed.contains(dnsServer) ? dnsServer : '1.1.1.1';
    state = state.copyWith(customDnsServer: normalized);
    await ref.read(settingsRepositoryProvider).saveCustomDnsServer(normalized);
  }

  Future<void> setRouteMode(AzadiRouteMode mode) async {
    state = state.copyWith(routeMode: mode);
    await ref.read(settingsRepositoryProvider).saveRouteMode(mode);
  }

  Future<void> setAetherProtocol(AetherProtocol protocol) async {
    state = state.copyWith(aetherProtocol: protocol);
    await ref.read(settingsRepositoryProvider).saveAetherProtocol(protocol);
  }

  Future<void> setExitCountryCode(String code) async {
    final normalized = AzadiCountries.normalizeCode(code);
    state = state.copyWith(exitCountryCode: normalized);
    await ref.read(settingsRepositoryProvider).saveExitCountryCode(normalized);
  }

  Future<void> setAetherScanMode(AetherScanMode mode) async {
    state = state.copyWith(aetherScanMode: mode);
    await ref.read(settingsRepositoryProvider).saveAetherScanMode(mode);
  }

  Future<void> setDpiNoise(DpiNoiseProfile profile) async {
    state = state.copyWith(dpiNoise: profile);
    await ref.read(settingsRepositoryProvider).saveDpiNoise(profile);
  }

  Future<void> setTlsFragmentEnabled(bool enabled) async {
    state = state.copyWith(tlsFragmentEnabled: enabled);
    await ref.read(settingsRepositoryProvider).saveTlsFragmentEnabled(enabled);
  }

  Future<void> setTlsFragmentSize(String raw) async {
    final clean = VpnOptionValidators.sanitizeFragmentSpec(
      raw,
      fallback: '8-16',
    );
    state = state.copyWith(tlsFragmentSize: clean);
    await ref.read(settingsRepositoryProvider).saveTlsFragmentSize(clean);
  }

  Future<void> setTlsFragmentDelay(String raw) async {
    final clean = VpnOptionValidators.sanitizeFragmentSpec(
      raw,
      fallback: '2-10',
    );
    state = state.copyWith(tlsFragmentDelay: clean);
    await ref.read(settingsRepositoryProvider).saveTlsFragmentDelay(clean);
  }

  Future<void> setEchEnabled(bool enabled) async {
    state = state.copyWith(echEnabled: enabled);
    await ref.read(settingsRepositoryProvider).saveEchEnabled(enabled);
  }

  Future<void> setIpPreference(AetherIpPreference pref) async {
    state = state.copyWith(ipPreference: pref);
    await ref.read(settingsRepositoryProvider).saveIpPreference(pref);
  }

  Future<void> setCustomMtu(int mtu) async {
    final clamped = mtu.clamp(1200, 1500);
    state = state.copyWith(customMtu: clamped);
    await ref.read(settingsRepositoryProvider).saveCustomMtu(clamped);
  }

  Future<void> setUpstreamProxyUrl(String raw) async {
    final clean = VpnOptionValidators.sanitizeUpstreamProxyUrl(raw);
    state = state.copyWith(upstreamProxyUrl: clean);
    await ref.read(settingsRepositoryProvider).saveUpstreamProxyUrl(clean);
  }

  Future<void> setLastSuccessfulMasqueVariant(String variant) async {
    final normalized = switch (variant) {
      'h2' || 'mim_h2' => 'h2',
      'h2_frag' => 'h2_frag',
      _ => 'quic',
    };
    if (state.lastSuccessfulMasqueVariant == normalized) return;
    state = state.copyWith(lastSuccessfulMasqueVariant: normalized);
    await ref
        .read(settingsRepositoryProvider)
        .saveLastSuccessfulMasqueVariant(normalized);
  }

  /// Selects and persists a Stage 1 Free Plan routing mode (`Smart Connect`,
  /// `Turbo`, or `Global`) while normalizing manual relay/exit overrides.
  Future<void> selectFreePlanMode(AzadiRouteMode mode) async {
    state = state.copyWith(
      preferredRelayId: 'auto',
      routeMode: mode,
      aetherProtocol: AetherProtocol.masqueAuto,
      exitCountryCode: 'auto',
    );
    final repo = ref.read(settingsRepositoryProvider);
    await repo.savePreferredRelayId('auto');
    await repo.saveRouteMode(mode);
    await repo.saveAetherProtocol(AetherProtocol.masqueAuto);
    await repo.saveExitCountryCode('auto');
  }

  /// Selects **Smart Connect** — tries `Turbo` (`Aether MASQUE`) first and
  /// automatically falls back to `Global` (`VLESS + Reality`) when available.
  Future<void> selectFreeSmartPlan() =>
      selectFreePlanMode(AzadiRouteMode.smartConnect);

  /// Selects **Turbo** — direct `Aether MASQUE` without `--exit-loc`.
  Future<void> selectFreeTurboPlan() =>
      selectFreePlanMode(AzadiRouteMode.autoDirect);

  /// Selects **Global** — direct `sing-box` `VLESS + XTLS-Vision + Reality`
  /// from signed `global_nodes` / local override.
  Future<void> selectFreeGlobalPlan() =>
      selectFreePlanMode(AzadiRouteMode.globalReality);

  Future<void> setSplitTunnelingConfig({
    required bool enabled,
    required String mode,
    required List<String> apps,
    required List<String> domains,
    required List<String> ips,
    bool excludeLan = true,
  }) async {
    final normalizedMode =
        VpnOptionValidators.normalizeSplitTunnelingMode(mode);
    final sanitizedApps =
        VpnOptionValidators.sanitizeSplitTunnelingAppsForPlatform(apps);
    final sanitizedDomains = VpnOptionValidators.sanitizeDomainRules(domains);
    final sanitizedIps = VpnOptionValidators.sanitizeIpCidrRules(ips);
    state = state.copyWith(
      splitTunnelingEnabled: enabled,
      splitTunnelingMode: normalizedMode,
      splitTunnelingApps: sanitizedApps,
      splitTunnelingDomains: sanitizedDomains,
      splitTunnelingIps: sanitizedIps,
      splitTunnelingExcludeLan: excludeLan,
    );
    final repo = ref.read(settingsRepositoryProvider);
    await repo.saveSplitTunnelingEnabled(enabled);
    await repo.saveSplitTunnelingMode(normalizedMode);
    await repo.saveSplitTunnelingApps(sanitizedApps);
    await repo.saveSplitTunnelingDomains(sanitizedDomains);
    await repo.saveSplitTunnelingIps(sanitizedIps);
    await repo.saveSplitTunnelingExcludeLan(excludeLan);
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
