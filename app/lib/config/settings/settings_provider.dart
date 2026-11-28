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

  Future<void> toggleTheme() async {
    final next =
        state.themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    await setThemeMode(next);
  }

  Future<void> setLocaleCode(String localeCode) async {
    final normalized = localeCode == 'en' ? 'en' : 'fa';
    state = state.copyWith(localeCode: normalized);
    await ref.read(settingsRepositoryProvider).saveLocaleCode(normalized);
  }

  Future<void> toggleLocale() async {
    await setLocaleCode(state.localeCode == 'fa' ? 'en' : 'fa');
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

  Future<void> setWindowsConnectionMode(WindowsConnectionMode mode) async {
    state = state.copyWith(windowsConnectionMode: mode);
    await ref.read(settingsRepositoryProvider).saveWindowsConnectionMode(mode);
  }

  Future<void> setLaunchOnStartup(bool enabled) async {
    state = state.copyWith(launchOnStartup: enabled);
    await ref.read(settingsRepositoryProvider).saveLaunchOnStartup(enabled);
    await ref.read(windowBridgeProvider).setLaunchOnStartup(enabled);
  }

  Future<void> setAutoConnectOnLaunch(bool enabled) async {
    state = state.copyWith(autoConnectOnLaunch: enabled);
    await ref.read(settingsRepositoryProvider).saveAutoConnectOnLaunch(enabled);
  }

  Future<void> setAnonymousDiagnosticsEnabled(bool enabled) async {
    state = state.copyWith(anonymousDiagnosticsEnabled: enabled);
    await ref
        .read(settingsRepositoryProvider)
        .saveAnonymousDiagnosticsEnabled(enabled);
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
