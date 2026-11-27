import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/settings/app_settings.dart';
import 'config/settings/settings_provider.dart';
import 'core/audio/audio_service.dart';
import 'core/audio/sound_effect.dart';
import 'core/constants/brand_constants.dart';
import 'core/l10n/app_localizations.dart';
import 'platform/window/window_bridge.dart';
import 'ui/icons/azadi_icon.dart';
import 'ui/icons/azadi_icons.dart';
import 'ui/screens/m1_home_shell.dart';
import 'ui/screens/m1_settings_shell.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/theme/azadi_colors.dart';
import 'ui/theme/azadi_theme.dart';

class AzadiApp extends ConsumerStatefulWidget {
  const AzadiApp({super.key});

  @override
  ConsumerState<AzadiApp> createState() => _AzadiAppState();
}

class _AzadiAppState extends ConsumerState<AzadiApp> {
  int _selectedTab = 0;
  late bool _showSplash;
  int _splashRunKey = 0;

  @override
  void initState() {
    super.initState();
    _showSplash = !ref.read(settingsProvider).skipSplashScreen;
  }

  Future<void> _replaySplash() async {
    final settings = ref.read(settingsProvider);
    if (settings.windowsSplashMode == WindowsSplashMode.floatingCard) {
      await ref.read(windowBridgeProvider).enterSplashFloatingCard();
    }
    if (!mounted) return;
    setState(() {
      _splashRunKey++;
      _showSplash = true;
    });
  }

  Future<void> _handleBeforeSplashHandoff() async {
    final settings = ref.read(settingsProvider);
    if (settings.windowsSplashMode == WindowsSplashMode.floatingCard) {
      await ref.read(windowBridgeProvider).enterMainWindow();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final locale = settings.locale;

    return MaterialApp(
      title: BrandConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AzadiTheme.build(brightness: Brightness.light, locale: locale),
      darkTheme: AzadiTheme.build(brightness: Brightness.dark, locale: locale),
      themeMode: settings.themeMode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Stack(
        fit: StackFit.expand,
        children: [
          _M1ScaffoldShell(
            selectedIndex: _selectedTab,
            onSelectIndex: (index) {
              ref.read(audioServiceProvider).playFireAndForget(
                    AzadiSoundEffect.tap,
                    settings: settings,
                  );
              setState(() => _selectedTab = index);
            },
            onReplaySplash: _replaySplash,
          ),
          if (_showSplash)
            Positioned.fill(
              child: AzadiSplashOverlay(
                key: ValueKey<int>(_splashRunKey),
                onBeforeHandoff: _handleBeforeSplashHandoff,
                onCompleted: () {
                  if (!mounted) return;
                  setState(() => _showSplash = false);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _M1ScaffoldShell extends ConsumerWidget {
  const _M1ScaffoldShell({
    required this.selectedIndex,
    required this.onSelectIndex,
    required this.onReplaySplash,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectIndex;
  final VoidCallback onReplaySplash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final audio = ref.read(audioServiceProvider);
    final palette = context.azadiColors;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            tooltip: l10n.themeModeLabel,
            onPressed: () {
              audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
              notifier.toggleTheme();
            },
            icon: AzadiIcon(
              settings.themeMode == ThemeMode.dark
                  ? AzadiIconId.themeSun
                  : AzadiIconId.themeMoon,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: l10n.languageLabel,
            onPressed: () {
              audio.playFireAndForget(AzadiSoundEffect.tap, settings: settings);
              notifier.toggleLocale();
            },
            icon: const AzadiIcon(AzadiIconId.language, size: 20),
          ),
          const SizedBox(width: 8),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: palette.borderStrong),
        ),
      ),
      body: IndexedStack(
        index: selectedIndex,
        children: [
          M1HomeShell(onReplaySplash: onReplaySplash),
          const M1SettingsShell(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelectIndex,
        destinations: [
          NavigationDestination(
            icon: const AzadiIcon(AzadiIconId.homePortal, size: 24),
            selectedIcon: const AzadiIcon(
              AzadiIconId.homePortal,
              size: 24,
              state: AzadiIconState.active,
            ),
            label: l10n.navHome,
          ),
          NavigationDestination(
            icon: const AzadiIcon(AzadiIconId.settings, size: 24),
            selectedIcon: const AzadiIcon(
              AzadiIconId.settings,
              size: 24,
              state: AzadiIconState.active,
            ),
            label: l10n.navSettings,
          ),
        ],
      ),
    );
  }
}
