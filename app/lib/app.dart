import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'config/settings/app_settings.dart';
import 'config/settings/settings_provider.dart';
import 'core/audio/audio_service.dart';
import 'core/audio/sound_effect.dart';
import 'core/constants/brand_constants.dart';
import 'core/l10n/app_localizations.dart';
import 'core/remote_config/ad_manager.dart';
import 'core/remote_config/announcement_service.dart';
import 'core/remote_config/remote_config_models.dart';
import 'core/remote_config/telemetry_service.dart';
import 'core/remote_config/update_service.dart';
import 'core/vpn/vpn_controller.dart';
import 'core/vpn/vpn_state.dart';
import 'platform/window/window_bridge.dart';
import 'platform/windows/windows_tray_service.dart';
import 'ui/icons/azadi_icon.dart';
import 'ui/icons/azadi_icons.dart';
import 'ui/screens/m1_home_shell.dart';
import 'ui/screens/m1_settings_shell.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/theme/azadi_colors.dart';
import 'ui/theme/azadi_theme.dart';
import 'ui/widgets/remote/announcement_banner_card.dart';
import 'ui/widgets/remote/popup_ad_dialog.dart';
import 'ui/widgets/remote/update_gate_widgets.dart';
import 'ui/widgets/remote/video_ad_modal.dart';

class AzadiApp extends ConsumerStatefulWidget {
  const AzadiApp({
    super.key,
    this.startedMinimized = false,
  });

  final bool startedMinimized;

  @override
  ConsumerState<AzadiApp> createState() => _AzadiAppState();
}

class _AzadiAppState extends ConsumerState<AzadiApp> {
  int _selectedTab = 0;
  late bool _showSplash;
  int _splashRunKey = 0;
  WindowsTrayService? _trayService;
  ProviderSubscription<VpnSessionState>? _vpnSub;
  ProviderSubscription<AppSettings>? _settingsSub;
  bool _postSplashPromptsScheduled = false;
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final initialSettings = ref.read(settingsProvider);
    _showSplash =
        !widget.startedMinimized && !initialSettings.skipSplashScreen;

    _initDesktopAndAutoConnect(initialSettings);
  }

  void _initDesktopAndAutoConnect(AppSettings initialSettings) {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final windowBridge = ref.read(windowBridgeProvider);
      final tray = WindowsTrayService(
        windowBridge: windowBridge,
        onPrimaryAction: () =>
            ref.read(vpnControllerProvider.notifier).handlePrimaryTap(),
        onSelectMode: (mode) =>
            ref.read(settingsProvider.notifier).setWindowsConnectionMode(mode),
        onQuitRequested: _handleQuitFromTray,
      );
      _trayService = tray;

      unawaited(
        tray.initialize(
          initialVpnState: ref.read(vpnControllerProvider),
          initialSettings: initialSettings,
        ),
      );

      _vpnSub = ref.listenManual<VpnSessionState>(
        vpnControllerProvider,
        (prev, next) {
          unawaited(
            tray.updateState(
              vpnState: next,
              settings: ref.read(settingsProvider),
            ),
          );
        },
      );

      _settingsSub = ref.listenManual<AppSettings>(
        settingsProvider,
        (prev, next) {
          unawaited(
            tray.updateState(
              vpnState: ref.read(vpnControllerProvider),
              settings: next,
            ),
          );
        },
      );
    }

    if (initialSettings.autoConnectOnLaunch &&
        ref.read(vpnEngineAdapterProvider).isConfigured &&
        (defaultTargetPlatform != TargetPlatform.android ||
            initialSettings.vpnDisclosureAccepted)) {
      Future<void>.microtask(() {
        if (!mounted) return;
        unawaited(ref.read(vpnControllerProvider.notifier).handlePrimaryTap());
      });
    }

    Future<void>.microtask(() {
      if (!mounted) return;
      unawaited(ref.read(telemetryServiceProvider).sendAppActiveOnce());
    });
  }

  void _schedulePostSplashDialogsIfReady() {
    if (_showSplash ||
        widget.startedMinimized ||
        _postSplashPromptsScheduled ||
        !mounted) {
      return;
    }
    final evaluation = ref.read(appUpdateEvaluationProvider);
    if (evaluation.isUpdateBlocked) return;

    _postSplashPromptsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ctx = _navKey.currentContext;
      if (!mounted || ctx == null || !ctx.mounted) return;

      final announcements = ref.read(activeAnnouncementsProvider);
      for (final ann in announcements) {
        if (ann.displayMode == AnnouncementDisplayMode.modal) {
          await showRemoteAnnouncementModal(
            context: ctx,
            ref: ref,
            announcement: ann,
          );
          return;
        }
      }

      if (!mounted || !ctx.mounted) return;
      final eligibleAd = ref.read(nextEligiblePopupAdProvider);
      if (eligibleAd == null) return;
      ref.read(adManagerProvider).markShownInSession();

      switch (eligibleAd) {
        case EligibleImagePopupAd(:final ad):
          await showDialog<void>(
            context: ctx,
            barrierDismissible: true,
            builder: (_) => ImagePopupAdDialog(ad: ad),
          );
        case EligibleVideoPopupAd(:final ad):
          await showDialog<void>(
            context: ctx,
            barrierDismissible: false,
            builder: (_) => VideoPopupAdModal(ad: ad),
          );
      }
    });
  }

  Future<void> _handleQuitFromTray() async {
    await ref.read(vpnControllerProvider.notifier).disconnect();
    await _trayService?.dispose();
    _trayService = null;
    await ref.read(windowBridgeProvider).quitApp();
  }

  @override
  void dispose() {
    _vpnSub?.close();
    _settingsSub?.close();
    unawaited(_trayService?.dispose());
    super.dispose();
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
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    final locale = settings.locale;

    if (!_showSplash) {
      _schedulePostSplashDialogsIfReady();
    }

    return MaterialApp(
      navigatorKey: _navKey,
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
          if (updateEval.isUpdateBlocked)
            ForcedUpdateBlockingScreen(evaluation: updateEval)
          else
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
