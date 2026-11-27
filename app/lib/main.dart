import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'config/settings/settings_provider.dart';
import 'config/settings/settings_repository.dart';
import 'ui/theme/azadi_typography.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  await AzadiFontLoader.loadIfPresent();

  runApp(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
      ],
      child: const AzadiApp(),
    ),
  );
}
