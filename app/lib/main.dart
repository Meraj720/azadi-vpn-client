import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'config/settings/app_settings.dart';
import 'config/settings/settings_provider.dart';
import 'config/settings/settings_repository.dart';
import 'core/audio/audio_service.dart';
import 'core/audio/sound_effect.dart';
import 'core/remote_config/telemetry_service.dart';
import 'platform/window/window_bridge.dart';
import 'platform/windows/windows_system_proxy_manager.dart';
import 'ui/shared/azadi_tower_vector.dart';
import 'ui/theme/azadi_typography.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final repository = SettingsRepository(prefs);
  final initialSettings = repository.load();
  final windowBridge = PlatformWindowBridge();
  final startedMinimized = await windowBridge.isStartedMinimized();

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    // Recover system WinINET proxy cleanly in the background so startup never
    // stalls Splash Frame 1 on disk/registry work (connect() also checks).
    unawaited(
      Future<void>.delayed(
        const Duration(milliseconds: 500),
        () => WindowsSystemProxyManager().restoreBackupIfPresent(),
      ),
    );
  }

  if (!startedMinimized &&
      !initialSettings.skipSplashScreen &&
      initialSettings.windowsSplashMode == WindowsSplashMode.floatingCard) {
    await windowBridge.enterSplashFloatingCard();
  }

  await AzadiFontLoader.loadIfPresent();
  AzadiTowerVector.precomputeMetrics();

  final container = ProviderContainer(
    overrides: [
      settingsRepositoryProvider.overrideWithValue(repository),
      windowBridgeProvider.overrideWithValue(windowBridge),
    ],
  );

  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.windows &&
      !startedMinimized &&
      !initialSettings.skipSplashScreen &&
      initialSettings.audioSplashChime) {
    await container
        .read(platformAudioBridgeProvider)
        .preloadEffect(AzadiSoundEffect.splash);
  }

  // Scrubbed IP/PII-free crash capture strictly gated behind user setting.
  void reportGlobalErrorSafely(Object error, StackTrace? stack) {
    try {
      if (!container.read(settingsProvider).anonymousDiagnosticsEnabled) {
        return;
      }
      unawaited(
        container
            .read(telemetryServiceProvider)
            .sendCrashReport(error: error, stackTrace: stack)
            .catchError((Object _) => false),
      );
    } on Object {
      // Never let telemetry trigger a secondary error loop.
    }
  }

  final originalFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    originalFlutterError?.call(details);
    reportGlobalErrorSafely(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    reportGlobalErrorSafely(error, stack);
    return false;
  };

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: AzadiApp(startedMinimized: startedMinimized),
    ),
  );
}
