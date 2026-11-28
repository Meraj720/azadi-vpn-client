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
import 'ui/desktop/desktop_about_screen.dart';
import 'ui/desktop/desktop_home_screen.dart';
import 'ui/desktop/desktop_logs_screen.dart';
import 'ui/desktop/desktop_servers_screen.dart';
import 'ui/desktop/desktop_settings_screen.dart';
import 'ui/desktop/desktop_shell.dart';
import 'ui/desktop/desktop_tray_popover.dart';
import 'ui/mobile/mobile_home_screen.dart';
import 'ui/mobile/mobile_servers_screen.dart';
import 'ui/mobile/mobile_settings_screen.dart';
import 'ui/mobile/mobile_shell.dart';
import 'ui/screens/splash_screen.dart';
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
  DesktopNavTab _desktopTab = DesktopNavTab.home;
  MobileNavTab _mobileTab = MobileNavTab.home;
  late bool _showSplash;
  int _splashRunKey = 0;
  WindowsTrayService? _trayService;
  ProviderSubscription<VpnSessionState>? _vpnSub;
  ProviderSubscription<AppSettings>? _settingsSub;
  StreamSubscription<DesktopWindowSurfaceMode>? _windowModeSub;
  DesktopWindowSurfaceMode _surfaceMode = DesktopWindowSurfaceMode.mainWindow;
  bool _postSplashPromptsScheduled = false;
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final initialSettings = ref.read(settingsProvider);
    _showSplash =
        !widget.startedMinimized && !initialSettings.skipSplashScreen;

    final windowBridge = ref.read(windowBridgeProvider);
    _surfaceMode = windowBridge.currentSurfaceMode;
    _windowModeSub = windowBridge.windowModeChanges.listen((mode) {
      if (!mounted) return;
      setState(() => _surfaceMode = mode);
    });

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
    unawaited(_windowModeSub?.cancel());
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

  bool get _isDesktopLayout =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final updateEval = ref.watch(appUpdateEvaluationProvider);
    final locale = settings.locale;

    if (!_showSplash) {
      _schedulePostSplashDialogsIfReady();
    }

    Widget buildMainSurface() {
      if (updateEval.isUpdateBlocked) {
        return ForcedUpdateBlockingScreen(evaluation: updateEval);
      }

      if (_isDesktopLayout) {
        if (_surfaceMode == DesktopWindowSurfaceMode.trayPopover) {
          return DesktopTrayPopoverWindow(
            onOpenSettingsInMainWindow: () {
              setState(() => _desktopTab = DesktopNavTab.settings);
            },
            onQuitRequested: _handleQuitFromTray,
          );
        }
        return DesktopShell(
          selectedTab: _desktopTab,
          onSelectTab: (tab) {
            if (_desktopTab == tab) return;
            ref.read(audioServiceProvider).playFireAndForget(
                  AzadiSoundEffect.tap,
                  settings: settings,
                );
            setState(() => _desktopTab = tab);
          },
          onReplaySplash: _replaySplash,
          onQuitRequested: _handleQuitFromTray,
          child: IndexedStack(
            index: _desktopTab.index,
            children: [
              DesktopHomeScreen(
                onOpenServers: () =>
                    setState(() => _desktopTab = DesktopNavTab.servers),
              ),
              const DesktopServersScreen(),
              const DesktopSettingsScreen(),
              const DesktopLogsScreen(),
              const DesktopAboutScreen(),
            ],
          ),
        );
      }

      return MobileShell(
        selectedTab: _mobileTab,
        onSelectTab: (tab) => setState(() => _mobileTab = tab),
        onReplaySplash: _replaySplash,
        child: IndexedStack(
          index: _mobileTab.index,
          children: [
            MobileHomeScreen(
              onOpenServers: () =>
                  setState(() => _mobileTab = MobileNavTab.servers),
            ),
            const MobileServersScreen(),
            const MobileSettingsScreen(),
          ],
        ),
      );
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
          buildMainSurface(),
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
