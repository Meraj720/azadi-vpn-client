import 'dart:async';
import 'dart:io';

import 'package:azadi_vpn/app.dart';
import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/vpn/stage1_relays.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/ui/desktop/desktop_home_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_servers_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_settings_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/theme/azadi_colors.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _NoopRemoteConfigController extends RemoteConfigController {
  @override
  RemoteConfigState build() =>
      RemoteConfigState(config: RemoteConfigPayload.defaults());

  @override
  Future<RemoteConfigPayload> ensureConfigReadyForConnect({
    bool requireGlobalNodes = false,
    bool Function()? isCancelled,
  }) async =>
      state.config;

  @override
  Future<void> onVpnConnected() async {}
}

class _DelayedWarmPingAdapter
    implements VpnEngineAdapter, LiveLatencyMeasurableAdapter {
  _DelayedWarmPingAdapter({
    required this.coldHandshakeMs,
    required this.onMeasureWarm,
  });

  final int coldHandshakeMs;
  final Future<int?> Function() onMeasureWarm;
  int disconnectCalls = 0;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates =>
      const Stream<VpnEngineStatusUpdate>.empty();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    return VpnConnectResult(
      transportLabel: 'Aether MASQUE (TUN)',
      latencyMs: coldHandshakeMs,
    );
  }

  @override
  Future<int?> measureLiveLatencyMs() => onMeasureWarm();

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }
}

class _ShutdownTestableWindowBridge extends PlatformWindowBridge {
  final StreamController<void> _shutdownTestController =
      StreamController<void>.broadcast();
  bool cleanupCompletedNotified = false;
  bool? lastStartupEnabled;
  bool? lastStartupSilentInTray;

  @override
  Stream<void> get systemShutdownEvents => _shutdownTestController.stream;

  void emitShutdownEvent() => _shutdownTestController.add(null);

  @override
  Future<void> notifyShutdownCleanupComplete() async {
    cleanupCompletedNotified = true;
  }

  @override
  Future<bool> setLaunchOnStartup(
    bool enabled, {
    bool silentInTray = true,
  }) async {
    lastStartupEnabled = enabled;
    lastStartupSilentInTray = silentInTray;
    return true;
  }

  @override
  void dispose() {
    _shutdownTestController.close();
    super.dispose();
  }
}

Widget _wrapApp(
  ProviderContainer container,
  Widget child, {
  Brightness brightness = Brightness.dark,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AzadiTheme.build(
        brightness: brightness,
        locale: const Locale('en'),
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M7.6 Item 1 — Eliminate initial cold-handshake high ping spike', () {
    testWidgets(
      'Connected enters loading spinner (never displays 820ms cold spike) and transitions directly to warm 1-RTT',
      (tester) async {
        tester.view.physicalSize = const Size(1140, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final warmCompleter = Completer<int?>();

        final adapter = _DelayedWarmPingAdapter(
          coldHandshakeMs: 820,
          onMeasureWarm: () => warmCompleter.future,
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              SettingsRepository(prefs),
            ),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            remoteConfigProvider.overrideWith(_NoopRemoteConfigController.new),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
            stage1TcpPingProbeProvider.overrideWithValue(
              (_, _, _) async => 55,
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapApp(container, DesktopHomeScreen(onOpenServers: () {})),
        );
        await tester.pump();

        // Connect: cold handshake returned 820ms, warm 1-RTT is still in flight.
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
        await tester.pump();

        final connectedState = container.read(vpnControllerProvider);
        expect(connectedState.isConnected, isTrue);
        expect(connectedState.latencyMs, isNull);
        expect(connectedState.isRefreshingLatency, isTrue);

        // Capsule MUST show loading spinner and NEVER flash 820 ms or stale pre-connect ping.
        expect(find.text('820 ms'), findsNothing);
        expect(find.text('55 ms'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AzadiLatencyCapsule),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        // First real warm 1-RTT completes -> displays 118 ms directly and stops spinner.
        warmCompleter.complete(118);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(vpnControllerProvider).latencyMs, 118);
        expect(
          container.read(vpnControllerProvider).isRefreshingLatency,
          isFalse,
        );
        expect(find.text('118 ms'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AzadiLatencyCapsule),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );
      },
    );
  });

  group('M7.6 Item 2 — Windows Shutdown / Restart / Sign-Out clean teardown', () {
    test('Windows service & runner handle PRESHUTDOWN, SHUTDOWN, WM_QUERYENDSESSION, WM_ENDSESSION, and boot cleanup', () {
      final svcMain = File('windows/service/main.cpp').readAsStringSync();
      expect(svcMain, contains('SERVICE_ACCEPT_SHUTDOWN'));
      expect(svcMain, contains('SERVICE_ACCEPT_PRESHUTDOWN'));
      expect(svcMain, contains('SERVICE_CONTROL_SHUTDOWN'));
      expect(svcMain, contains('SERVICE_CONTROL_PRESHUTDOWN'));
      expect(svcMain, contains('SERVICE_CONFIG_PRESHUTDOWN_INFO'));
      expect(svcMain, contains('RequestShutdown()'));
      expect(svcMain, contains('g_runner->StopAll()'));

      final coreRunner =
          File('windows/service/core_runner.cpp').readAsStringSync();
      expect(coreRunner, contains('CleanupStaleWfpSubLayerLocked()'));
      expect(coreRunner, contains('shutting_down_.store(false)'));
      expect(coreRunner, contains('status_.status = "idle"'));
      expect(coreRunner, contains('FlushWindowsDnsCache()'));

      final runnerWin =
          File('windows/runner/flutter_window.cpp').readAsStringSync();
      expect(runnerWin, contains('case WM_QUERYENDSESSION:'));
      expect(runnerWin, contains('case WM_ENDSESSION:'));
      expect(runnerWin, contains('ShutdownBlockReasonCreate'));
      expect(runnerWin, contains('BeginSystemShutdownCleanup()'));
      expect(runnerWin, contains('WaitAndFallbackSystemShutdownCleanup()'));
      expect(runnerWin, contains('EmergencyClearAzadiSystemProxyIfActive()'));
      expect(runnerWin, contains('EmergencyStopAzadiServicePipe()'));
      // Close button (X) must remain strictly HideWindowToTray() when !allow_quit_.
      expect(runnerWin, contains('case WM_CLOSE:'));
      expect(runnerWin, contains('HideWindowToTray();'));
    });

    testWidgets(
      'AzadiApp cleanly disconnects active VPN and notifies runner on Windows system shutdown event',
      (tester) async {
        tester.view.physicalSize = const Size(1140, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.skipSplashScreen': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final bridge = _ShutdownTestableWindowBridge();
        final adapter = _DelayedWarmPingAdapter(
          coldHandshakeMs: 300,
          onMeasureWarm: () async => 90,
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              SettingsRepository(prefs),
            ),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            remoteConfigProvider.overrideWith(_NoopRemoteConfigController.new),
            windowBridgeProvider.overrideWithValue(bridge),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
            stage1TcpPingProbeProvider.overrideWithValue(
              (_, _, _) async => null,
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const AzadiApp(),
          ),
        );
        await tester.pump();

        // Connect VPN first.
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(vpnControllerProvider).isConnected, isTrue);

        // Simulate Windows WM_QUERYENDSESSION / WM_ENDSESSION event.
        bridge.emitShutdownEvent();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(adapter.disconnectCalls, 1);
        expect(container.read(vpnControllerProvider).isIdle, isTrue);
        expect(bridge.cleanupCompletedNotified, isTrue);
      },
    );
  });

  group('M7.6 Item 3 — Zero flash on previously selected card in Servers', () {
    test('activeCardSurface and activeCardBorder are 100% opaque in Dark and Light palettes (no alpha-lerp flash)', () {
      for (final palette in const <AzadiPaletteExtension>[
        AzadiPaletteExtension.dark,
        AzadiPaletteExtension.light,
      ]) {
        expect(palette.activeCardSurface.a, 1.0);
        expect(palette.activeCardBorder.a, 1.0);
        expect(palette.cardSurface.a, 1.0);
        expect(palette.borderStrong.a, 1.0);

        // Midpoint lerp between activeCardSurface and cardSurface stays strictly
        // between endpoints on every RGB channel and remains 100% opaque.
        final mid =
            Color.lerp(palette.activeCardSurface, palette.cardSurface, 0.5)!;
        expect(mid.a, 1.0);
        final minG = palette.activeCardSurface.g < palette.cardSurface.g
            ? palette.activeCardSurface.g
            : palette.cardSurface.g;
        final maxG = palette.activeCardSurface.g > palette.cardSurface.g
            ? palette.activeCardSurface.g
            : palette.cardSurface.g;
        expect(mid.g, inInclusiveRange(minG - 0.005, maxG + 0.005));
      }
    });

    testWidgets(
      'Switching Smart Connect -> Turbo -> Global in DesktopServersScreen uses opaque card fills and zero InkWell',
      (tester) async {
        tester.view.physicalSize = const Size(1140, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              SettingsRepository(prefs),
            ),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            remoteConfigProvider.overrideWith(_NoopRemoteConfigController.new),
            stage1TcpPingProbeProvider.overrideWithValue(
              (_, _, _) async => null,
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapApp(container, const DesktopServersScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.byType(InkWell), findsNothing);
        expect(
          container.read(settingsProvider).routeMode,
          AzadiRouteMode.smartConnect,
        );

        // Switch Smart Connect -> Turbo -> Global and verify single-step selection & opaque fills.
        await tester.tap(find.byKey(const ValueKey<String>('free_plan_turbo')));
        await tester.pump(const Duration(milliseconds: 75));
        expect(
          container.read(settingsProvider).routeMode,
          AzadiRouteMode.autoDirect,
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('free_plan_global')),
        );
        await tester.pump(const Duration(milliseconds: 75));
        expect(
          container.read(settingsProvider).routeMode,
          AzadiRouteMode.globalReality,
        );
        await tester.pumpAndSettle();

        // Confirm every Free Plan card's AzadiSurfaceCard uses opaque background & border.
        for (final key in const <String>[
          'free_plan_smart',
          'free_plan_turbo',
          'free_plan_global',
        ]) {
          final surface = tester.widget<AzadiSurfaceCard>(
            find.descendant(
              of: find.byKey(ValueKey<String>(key)),
              matching: find.byType(AzadiSurfaceCard),
            ),
          );
          expect(surface.backgroundColor?.a, 1.0);
          expect(surface.borderColor?.a, 1.0);
        }
      },
    );
  });

  group('M7.6 Item 4 — Auto-enable Skip Splash Screen on Launch on Windows Startup', () {
    testWidgets(
      'Enabling Launch on Startup auto-enables & persists Skip Splash; manual uncheck and turning Startup off work freely',
      (tester) async {
        tester.view.physicalSize = const Size(1140, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);
        final bridge = _ShutdownTestableWindowBridge();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            remoteConfigProvider.overrideWith(_NoopRemoteConfigController.new),
            windowBridgeProvider.overrideWithValue(bridge),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _wrapApp(container, const DesktopSettingsScreen()),
        );
        await tester.pumpAndSettle();

        expect(container.read(settingsProvider).launchOnStartup, isFalse);
        expect(container.read(settingsProvider).skipSplashScreen, isFalse);

        // 1) Turning Launch on Startup ON (false -> true) auto-enables & persists Skip Splash.
        await container
            .read(settingsProvider.notifier)
            .setLaunchOnStartup(true);
        await tester.pumpAndSettle();

        expect(container.read(settingsProvider).launchOnStartup, isTrue);
        expect(container.read(settingsProvider).skipSplashScreen, isTrue);
        expect(repo.load().launchOnStartup, isTrue);
        expect(repo.load().skipSplashScreen, isTrue);

        // 2) User remains free to manually turn Skip Splash OFF later.
        await container
            .read(settingsProvider.notifier)
            .setSkipSplashScreen(false);
        await tester.pumpAndSettle();

        expect(container.read(settingsProvider).launchOnStartup, isTrue);
        expect(container.read(settingsProvider).skipSplashScreen, isFalse);
        expect(repo.load().skipSplashScreen, isFalse);

        // 3) Re-enable Skip Splash, then turn Launch on Startup OFF -> must NOT force Skip Splash OFF.
        await container
            .read(settingsProvider.notifier)
            .setSkipSplashScreen(true);
        await container
            .read(settingsProvider.notifier)
            .setLaunchOnStartup(false);
        await tester.pumpAndSettle();

        expect(container.read(settingsProvider).launchOnStartup, isFalse);
        expect(container.read(settingsProvider).skipSplashScreen, isTrue);
        expect(repo.load().skipSplashScreen, isTrue);
      },
    );
  });
}
