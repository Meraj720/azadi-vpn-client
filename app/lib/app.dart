import 'dart:async';
import 'dart:io';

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
import 'core/remote_config/remote_config_service.dart';
import 'core/remote_config/telemetry_service.dart';
import 'core/remote_config/update_service.dart';
import 'core/telemetry/in_memory_log_store.dart';
import 'core/vpn/geo_rules_updater_service.dart';
import 'core/vpn/stage1_relays.dart';
import 'core/vpn/vpn_controller.dart';
import 'core/vpn/vpn_state.dart';
import 'platform/android/android_vpn_engine_adapter.dart';
import 'platform/window/window_bridge.dart';
import 'platform/windows/windows_tray_service.dart';
import 'ui/desktop/desktop_about_screen.dart';
import 'ui/desktop/desktop_home_screen.dart';
import 'ui/desktop/desktop_logs_screen.dart';
import 'ui/desktop/desktop_servers_screen.dart';
import 'ui/desktop/desktop_settings_screen.dart';
import 'ui/desktop/desktop_shell.dart';
import 'ui/desktop/desktop_tray_popover.dart';
import 'ui/icons/azadi_icons.dart';
import 'ui/mobile/mobile_home_screen.dart';
import 'ui/mobile/mobile_servers_screen.dart';
import 'ui/mobile/mobile_settings_screen.dart';
import 'ui/mobile/mobile_shell.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/theme/azadi_theme.dart';
import 'ui/widgets/remote/announcement_banner_card.dart';
import 'ui/widgets/remote/azadi_in_app_toast.dart';
import 'ui/widgets/remote/popup_ad_dialog.dart';
import 'ui/widgets/remote/update_gate_widgets.dart';
import 'ui/widgets/remote/video_ad_modal.dart';
import 'ui/widgets/vpn/quick_settings_tile_dialog.dart';

class AzadiApp extends ConsumerStatefulWidget {
  const AzadiApp({
    super.key,
    this.startedMinimized = false,
  });

  final bool startedMinimized;

  @override
  ConsumerState<AzadiApp> createState() => _AzadiAppState();
}

class _AzadiAppState extends ConsumerState<AzadiApp>
    with WidgetsBindingObserver {
  DesktopNavTab _desktopTab = DesktopNavTab.home;
  MobileNavTab _mobileTab = MobileNavTab.home;
  late bool _showSplash;
  late bool _mountMainSurface;
  int _splashRunKey = 0;
  WindowsTrayService? _trayService;
  ProviderSubscription<VpnSessionState>? _vpnSub;
  ProviderSubscription<AppSettings>? _settingsSub;
  ProviderSubscription<VpnConnectionStatus>? _geoRulesVpnSub;
  ProviderSubscription<VpnConnectionStatus>? _quickTilePromptVpnSub;
  ProviderSubscription<(String, AzadiRouteMode)>? _pingModeSub;
  ProviderSubscription<RemoteConfigPayload>? _remotePingSub;
  ProviderSubscription<int?>? _remoteUpdatedRevSub;
  StreamSubscription<DesktopWindowSurfaceMode>? _windowModeSub;
  StreamSubscription<void>? _systemShutdownSub;
  DesktopWindowSurfaceMode _surfaceMode = DesktopWindowSurfaceMode.mainWindow;
  bool _postSplashPromptsScheduled = false;
  bool _isQuitting = false;
  bool _isHandlingSystemShutdown = false;
  bool _autoConnectTriggered = false;
  bool _deferredServicesStarted = false;
  Timer? _deferredServicesTimer;
  Timer? _serversUpdatedToastTimer;
  Timer? _quickTilePromptTimer;
  bool _quickTilePromptInFlight = false;
  final Set<int> _shownServerUpdateRevisions = <int>{};
  int? _pendingServerUpdateRevision;
  bool _serversUpdatedToastVisible = false;
  bool _serversUpdatedToastWasConnected = false;
  final GlobalKey<NavigatorState> _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialSettings = ref.read(settingsProvider);
    _showSplash =
        !widget.startedMinimized && !initialSettings.skipSplashScreen;
    _mountMainSurface = !_showSplash;

    // Eagerly hydrate any already-active native VPN tunnel (e.g. Android
    // AzadiVpnService surviving a Recents swipe) and warm the signed remote
    // config cache/fetcher immediately in the background before Splash ends.
    Future<void>.microtask(() {
      if (!mounted) return;
      ref.read(remoteConfigProvider);
      unawaited(ref.read(vpnControllerProvider.notifier).syncNativeStatus());
    });

    final windowBridge = ref.read(windowBridgeProvider);
    if (widget.startedMinimized) {
      windowBridge.setWindowVisible(false);
    }
    _surfaceMode = windowBridge.currentSurfaceMode;
    _windowModeSub = windowBridge.windowModeChanges.listen((mode) {
      if (!mounted) return;
      setState(() {
        _surfaceMode = mode;
        if (mode != DesktopWindowSurfaceMode.mainWindow) {
          _mountMainSurface = true;
        }
      });
    });
    _systemShutdownSub = windowBridge.systemShutdownEvents.listen((_) {
      unawaited(_handleWindowsSystemShutdown());
    });

    _remoteUpdatedRevSub = ref.listenManual<int?>(
      remoteConfigProvider.select((r) => r.lastUpdatedRevision),
      (prev, next) {
        if (next == null || next <= 0 || prev == next) return;
        _handleRemoteConfigRevisionUpdated(next);
      },
    );

    _quickTilePromptVpnSub = ref.listenManual<VpnConnectionStatus>(
      vpnControllerProvider.select((s) => s.status),
      (prev, next) {
        if (!mounted ||
            kIsWeb ||
            defaultTargetPlatform != TargetPlatform.android) {
          return;
        }
        if (prev == VpnConnectionStatus.connecting &&
            next == VpnConnectionStatus.connected) {
          _scheduleQuickSettingsTilePromptIfEligible();
        }
      },
    );

    if (!_showSplash) {
      if (!widget.startedMinimized &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.windows) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            unawaited(windowBridge.revealSplashWindow());
          }
        });
      }
      _startDeferredStartupServices();
      _triggerAutoConnectIfEnabled();
    } else {
      // Fallback safeguard so deferred services always run even if splash
      // handoff is interrupted in an automated harness.
      _deferredServicesTimer = Timer(
        const Duration(milliseconds: 4500),
        _startDeferredStartupServices,
      );
    }
  }

  void _startDeferredStartupServices() {
    if (_deferredServicesStarted || !mounted) return;
    _deferredServicesStarted = true;
    _deferredServicesTimer?.cancel();
    _deferredServicesTimer = null;

    final initialSettings = ref.read(settingsProvider);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final windowBridge = ref.read(windowBridgeProvider);
      final tray = WindowsTrayService(
        windowBridge: windowBridge,
        onPrimaryAction: () =>
            ref.read(vpnControllerProvider.notifier).handlePrimaryTap(),
        onSelectMode: (mode) => ref
            .read(vpnControllerProvider.notifier)
            .switchWindowsConnectionMode(mode),
        onQuitRequested: _forceQuit,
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

    if (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST')) {
      _geoRulesVpnSub = ref.listenManual<VpnConnectionStatus>(
        vpnControllerProvider.select((s) => s.status),
        (prev, next) {
          if (next == VpnConnectionStatus.connected &&
              prev != VpnConnectionStatus.connected) {
            Future<void>.delayed(const Duration(seconds: 3), () async {
              if (!mounted) return;
              if (ref.read(vpnControllerProvider).isConnected) {
                final updated = await ref
                    .read(geoRulesUpdaterServiceProvider)
                    .updateIfDue(isVpnConnected: true);
                if (updated && mounted) {
                  ref.read(inMemoryLogStoreProvider.notifier).add(
                        level: AzadiLogLevel.info,
                        module: 'route',
                        message:
                            'Updated geoip-ir.srs & geosite-ir.srs atomically.',
                      );
                }
              }
            });
          }
        },
      );
    }

    Future<void>.microtask(() {
      if (!mounted) return;
      unawaited(ref.read(telemetryServiceProvider).sendAppActiveOnce());
      _measureStartupSelectedPing(ref.read(remoteConfigProvider).config);
    });

    _pingModeSub = ref.listenManual<(String, AzadiRouteMode)>(
      settingsProvider.select((s) => (s.preferredRelayId, s.routeMode)),
      (prev, next) {
        if (!mounted || prev == next) return;
        _measureStartupSelectedPing(ref.read(remoteConfigProvider).config);
      },
    );

    _remotePingSub = ref.listenManual<RemoteConfigPayload>(
      remoteConfigProvider.select((r) => r.config),
      (prev, next) {
        if (!mounted || prev == next) return;
        _measureStartupSelectedPing(next);
      },
    );
  }

  void _measureStartupSelectedPing(RemoteConfigPayload config) {
    if (!mounted) return;
    if (ref.read(vpnControllerProvider).isConnected) return;
    final settings = ref.read(settingsProvider);
    unawaited(
      ref.read(stage1RelaysProvider.notifier).measureSelectedRelayPing(
            remoteConfig: config,
            routeMode: settings.routeMode,
            preferredRelayId: settings.preferredRelayId,
          ),
    );
  }

  void _handleRemoteConfigRevisionUpdated(int revision) {
    if (!mounted || _shownServerUpdateRevisions.contains(revision)) return;
    if (_showSplash) {
      _pendingServerUpdateRevision = revision;
      return;
    }
    _showServersUpdatedToastForRevision(revision);
  }

  void _showServersUpdatedToastForRevision(int revision) {
    if (!mounted || _shownServerUpdateRevisions.contains(revision)) return;
    _shownServerUpdateRevisions.add(revision);
    _pendingServerUpdateRevision = null;
    _serversUpdatedToastTimer?.cancel();
    final isConnectedNow = ref.read(vpnControllerProvider).isConnected;
    setState(() {
      _serversUpdatedToastWasConnected = isConnectedNow;
      _serversUpdatedToastVisible = true;
    });
    _serversUpdatedToastTimer = Timer(
      const Duration(milliseconds: 3500),
      _dismissServersUpdatedToast,
    );
  }

  void _dismissServersUpdatedToast() {
    _serversUpdatedToastTimer?.cancel();
    _serversUpdatedToastTimer = null;
    if (!mounted || !_serversUpdatedToastVisible) return;
    setState(() => _serversUpdatedToastVisible = false);
  }

  void _scheduleQuickSettingsTilePromptIfEligible() {
    if (!mounted ||
        _quickTilePromptInFlight ||
        ref.read(settingsProvider).quickSettingsTilePromptShown) {
      return;
    }
    _quickTilePromptTimer?.cancel();
    _quickTilePromptTimer = Timer(
      const Duration(milliseconds: 650),
      () => unawaited(_maybeShowQuickSettingsTilePrompt()),
    );
  }

  Future<void> _maybeShowQuickSettingsTilePrompt() async {
    if (!mounted || _quickTilePromptInFlight || _showSplash) return;
    if (ref.read(settingsProvider).quickSettingsTilePromptShown) return;
    if (ref.read(appUpdateEvaluationProvider).isUpdateBlocked) return;

    _quickTilePromptInFlight = true;
    try {
      final status = await ref
          .read(androidVpnBridgeProvider)
          .getQuickSettingsTileStatus();
      if (!mounted || !status.supported) return;
      if (status.isAdded) {
        await ref
            .read(settingsProvider.notifier)
            .setQuickSettingsTilePromptShown(true);
        return;
      }

      final ctx = _navKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      await ref
          .read(settingsProvider.notifier)
          .setQuickSettingsTilePromptShown(true);
      if (!mounted || !ctx.mounted) return;

      final accepted = await showQuickSettingsTilePromptDialog(ctx);
      if (accepted && mounted && ctx.mounted) {
        await requestAddQuickSettingsTileWithUiFeedback(
          context: ctx,
          ref: ref,
        );
      }
    } finally {
      _quickTilePromptInFlight = false;
    }
  }

  void _triggerAutoConnectIfEnabled() {
    if (_autoConnectTriggered || !mounted) return;
    final settings = ref.read(settingsProvider);
    if (settings.autoConnectOnLaunch &&
        ref.read(vpnEngineAdapterProvider).isConfigured &&
        (defaultTargetPlatform != TargetPlatform.android ||
            settings.vpnDisclosureAccepted)) {
      _autoConnectTriggered = true;
      Future<void>.microtask(() {
        if (!mounted) return;
        unawaited(ref.read(vpnControllerProvider.notifier).connectIfIdle());
      });
    }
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

  Future<void> _handleWindowsSystemShutdown() async {
    if (_isHandlingSystemShutdown || _isQuitting) return;
    _isHandlingSystemShutdown = true;
    try {
      final vpnState = ref.read(vpnControllerProvider);
      if (vpnState.isConnected || vpnState.isConnecting) {
        await ref
            .read(vpnControllerProvider.notifier)
            .disconnect()
            .timeout(const Duration(milliseconds: 2200));
      }
    } on Object {
      // Never block Windows OS shutdown/restart/sign-out on teardown errors.
    } finally {
      _isHandlingSystemShutdown = false;
      await ref.read(windowBridgeProvider).notifyShutdownCleanupComplete();
    }
  }

  Future<void> _forceQuit() async {
    if (_isQuitting) return;
    _isQuitting = true;
    try {
      await ref
          .read(vpnControllerProvider.notifier)
          .disconnect()
          .timeout(const Duration(seconds: 6));
    } on Object {
      // Never block user-requested exit if tunnel teardown stalls.
    }
    try {
      await _trayService?.dispose();
    } on Object {
      // Ignore native tray teardown exceptions on exit.
    } finally {
      _trayService = null;
    }
    await ref.read(windowBridgeProvider).quitApp();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(vpnControllerProvider.notifier).syncNativeStatus());
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        ref.invalidate(androidQuickSettingsTileStatusProvider);
      }
      if (!_isDesktopLayout) {
        ref.read(windowBridgeProvider).setWindowVisible(true);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (!_isDesktopLayout) {
        PaintingBinding.instance.imageCache.clear();
        ref.read(windowBridgeProvider).setWindowVisible(false);
      }
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (mounted && ref.read(settingsProvider).localeCode == 'system') {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deferredServicesTimer?.cancel();
    _deferredServicesTimer = null;
    _serversUpdatedToastTimer?.cancel();
    _serversUpdatedToastTimer = null;
    _quickTilePromptTimer?.cancel();
    _quickTilePromptTimer = null;
    _vpnSub?.close();
    _settingsSub?.close();
    _geoRulesVpnSub?.close();
    _quickTilePromptVpnSub?.close();
    _pingModeSub?.close();
    _remotePingSub?.close();
    _remoteUpdatedRevSub?.close();
    unawaited(_windowModeSub?.cancel());
    unawaited(_systemShutdownSub?.cancel());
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
      _mountMainSurface = false;
      _showSplash = true;
    });
  }

  Future<void> _handleBeforeSplashHandoff() async {
    if (mounted && !_mountMainSurface) {
      setState(() => _mountMainSurface = true);
    }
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
    ref.listen<bool>(windowVisibilityProvider, (prev, visible) {
      if (prev != false && !visible && _isDesktopLayout) {
        PaintingBinding.instance.imageCache.clear();
      }
    });

    final settings = ref.watch(settingsProvider);
    final isWindowVisible = ref.watch(windowVisibilityProvider);
    final locale = settings.locale;

    if (!_showSplash) {
      _schedulePostSplashDialogsIfReady();
    }

    Widget buildMainSurface() {
      final updateEval = ref.watch(appUpdateEvaluationProvider);
      if (updateEval.isUpdateBlocked) {
        return ForcedUpdateBlockingScreen(evaluation: updateEval);
      }

      if (_isDesktopLayout) {
        if (_surfaceMode == DesktopWindowSurfaceMode.trayPopover) {
          return DesktopTrayPopoverWindow(
            onOpenSettingsInMainWindow: () {
              setState(() => _desktopTab = DesktopNavTab.settings);
            },
            onQuitRequested: _forceQuit,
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
          onQuitRequested: _forceQuit,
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

    return TickerMode(
      enabled: isWindowVisible,
      child: MaterialApp(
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
            LayoutBuilder(
              builder: (context, constraints) {
                if (_showSplash &&
                    (!_mountMainSurface ||
                        (constraints.maxWidth < 720 &&
                            constraints.maxHeight < 480))) {
                  return const ColoredBox(color: Color(0xFF090E1C));
                }
                return buildMainSurface();
              },
            ),
            if (!_showSplash &&
                _surfaceMode == DesktopWindowSurfaceMode.mainWindow)
              Positioned(
                top: _isDesktopLayout ? 68 : 64,
                left: 16,
                right: 16,
                child: SafeArea(
                  bottom: false,
                  child: IgnorePointer(
                    ignoring: !_serversUpdatedToastVisible,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Builder(
                        builder: (toastContext) {
                          final toastL10n = AppLocalizations.of(toastContext);
                          final toastMessage = _serversUpdatedToastWasConnected
                              ? toastL10n.serversUpdatedToastConnected
                              : toastL10n.serversUpdatedToastDisconnected;
                          return AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, -0.25),
                                  end: Offset.zero,
                                ).animate(animation),
                                child: child,
                              ),
                            ),
                            child: _serversUpdatedToastVisible
                                ? AzadiInAppToastCard(
                                    key: const Key('servers_updated_toast'),
                                    message: toastMessage,
                                    iconId: AzadiIconId.refreshPing,
                                    onDismiss: _dismissServersUpdatedToast,
                                  )
                                : const SizedBox.shrink(),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            if (_showSplash)
              Positioned.fill(
                child: AzadiSplashOverlay(
                  key: ValueKey<int>(_splashRunKey),
                  onBeforeHandoff: _handleBeforeSplashHandoff,
                  onCompleted: () {
                    if (!mounted) return;
                    setState(() {
                      _mountMainSurface = true;
                      _showSplash = false;
                    });
                    _startDeferredStartupServices();
                    _triggerAutoConnectIfEnabled();
                    final pendingRev = _pendingServerUpdateRevision;
                    if (pendingRev != null) {
                      _showServersUpdatedToastForRevision(pendingRev);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
