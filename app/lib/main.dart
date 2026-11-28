import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'config/settings/app_settings.dart';
import 'config/settings/settings_provider.dart';
import 'config/settings/settings_repository.dart';
import 'platform/window/window_bridge.dart';
import 'platform/windows/windows_system_proxy_manager.dart';
import 'ui/theme/azadi_typography.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final repository = SettingsRepository(prefs);
  final initialSettings = repository.load();
  final windowBridge = PlatformWindowBridge();
  final startedMinimized = await windowBridge.isStartedMinimized();

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    // Recover system WinINET proxy cleanly if a prior crash left a backup.
    await WindowsSystemProxyManager().restoreBackupIfPresent();
  }

  if (!startedMinimized &&
      !initialSettings.skipSplashScreen &&
      initialSettings.windowsSplashMode == WindowsSplashMode.floatingCard) {
    await windowBridge.enterSplashFloatingCard();
  }

  await AzadiFontLoader.loadIfPresent();

  runApp(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(repository),
        windowBridgeProvider.overrideWithValue(windowBridge),
      ],
      child: AzadiApp(startedMinimized: startedMinimized),
    ),
  );
}
