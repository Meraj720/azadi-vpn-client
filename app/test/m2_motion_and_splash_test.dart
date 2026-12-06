import 'package:azadi_vpn/app.dart';
import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/ui/screens/splash_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_tower_vector.dart';
import 'package:azadi_vpn/ui/shared/svg_path_parser.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:azadi_vpn/ui/widgets/connect_button/azadi_connect_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAudioBridge extends PlatformAudioBridge {
  final List<AzadiSoundEffect> played = [];

  @override
  Future<bool> play(AzadiSoundEffect effect) async {
    played.add(effect);
    return true;
  }

  @override
  Future<void> dispose() async {}
}

class _RecordingWindowBridge extends PlatformWindowBridge {
  final List<String> calls = [];

  @override
  Future<void> enterSplashFloatingCard() async {
    calls.add('setSplashFloatingCard');
  }

  @override
  Future<void> enterMainWindow() async {
    calls.add('setMainWindow');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SVG Path Parser & Shared Tower Geometry', () {
    test('parses all Azadi Tower and Wordmark vector paths cleanly', () {
      expect(AzadiTowerVector.tunnelClip.getBounds().isEmpty, isFalse);
      expect(AzadiTowerVector.frontBody.getBounds().isEmpty, isFalse);
      expect(AzadiTowerVector.tunnelSteps.length, 6);
      expect(AzadiTowerVector.crownWindows.length, 5);
      expect(AzadiTowerVector.legRibPaths.length, 4);
      expect(AzadiTowerVector.wingPulsePaths.length, 4);
      expect(AzadiWordmarkVector.signalWaves.length, 3);
      expect(AzadiWordmarkVector.letterD.fillType, PathFillType.evenOdd);
      expect(AzadiWordmarkVector.letterP.fillType, PathFillType.evenOdd);

      final compactArc = parseSvgPathData(
        'M 12.96 96.5 A 5.4 5.4 0 11 17.04 96.5 Z',
      );
      expect(compactArc.getBounds().isEmpty, isFalse);
    });
  });

  group('M2 Settings Persistence', () {
    test('defaults & persists windowsSplashMode and skipSplashScreen', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final initial = repo.load();
      expect(initial.windowsSplashMode, WindowsSplashMode.inWindowSeamless);
      expect(initial.skipSplashScreen, isFalse);

      await repo.saveWindowsSplashMode(WindowsSplashMode.floatingCard);
      await repo.saveSkipSplashScreen(true);

      final reloaded = repo.load();
      expect(reloaded.windowsSplashMode, WindowsSplashMode.floatingCard);
      expect(reloaded.skipSplashScreen, isTrue);
    });
  });

  group('VPN 4-State Machine & Audio Wiring', () {
    test('UnconfiguredVpnEngineAdapter refuses fake connections', () async {
      const adapter = UnconfiguredVpnEngineAdapter();
      await expectLater(adapter.connect(), throwsStateError);
    });

    test('transitions across all 4 states and triggers exact audio rules',
        () async {
      SharedPreferences.setMockInitialValues({'audio.tactileClicks': true});
      final prefs = await SharedPreferences.getInstance();
      final audioBridge = _RecordingAudioBridge();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          platformAudioBridgeProvider.overrideWithValue(audioBridge),
          vpnEngineAdapterProvider
              .overrideWithValue(const UnconfiguredVpnEngineAdapter()),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.idle);

      // Tap to connect -> tap SFX, enters connecting; cancels with ONLY tap (Decision #3).
      await ctrl.handlePrimaryTap();
      expect(
        container.read(vpnControllerProvider).status,
        VpnConnectionStatus.connecting,
      );
      await ctrl.handlePrimaryTap();
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.idle);
      expect(audioBridge.played, [AzadiSoundEffect.tap, AzadiSoundEffect.tap]);

      // Jump to connected -> connected SFX, then disconnect -> disconnected SFX.
      audioBridge.played.clear();
      ctrl.debugSetState(VpnConnectionStatus.connected);
      expect(
        container.read(vpnControllerProvider).status,
        VpnConnectionStatus.connected,
      );
      expect(audioBridge.played, [AzadiSoundEffect.connected]);

      await ctrl.disconnect();
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.idle);
      expect(
        audioBridge.played,
        [AzadiSoundEffect.connected, AzadiSoundEffect.disconnected],
      );

      // Jump to error -> error SFX.
      audioBridge.played.clear();
      ctrl.debugSetState(VpnConnectionStatus.error);
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.error);
      expect(audioBridge.played, [AzadiSoundEffect.error]);
    });

    test('debug simulation runs 600ms + 2500ms timeline & timer format', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final audioBridge = _RecordingAudioBridge();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          platformAudioBridgeProvider.overrideWithValue(audioBridge),
          vpnEngineAdapterProvider
              .overrideWithValue(const UnconfiguredVpnEngineAdapter()),
        ],
      );
      addTearDown(container.dispose);

      expect(formatSessionDuration(3725), '01:02:05');

      final ctrl = container.read(vpnControllerProvider.notifier);
      await ctrl.debugRunSimulation(succeed: false);
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.idle);

      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(
        container.read(vpnControllerProvider).status,
        VpnConnectionStatus.connecting,
      );

      await Future<void>.delayed(const Duration(milliseconds: 2600));
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.error);
      expect(audioBridge.played, [AzadiSoundEffect.error]);
    });
  });

  group('Squircle Connect Button & Splash Choreography', () {
    testWidgets('AzadiConnectButton paints all 4 states & reduced-motion mode',
        (tester) async {
      var taps = 0;
      for (final status in VpnConnectionStatus.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AzadiTheme.build(
              brightness: Brightness.dark,
              locale: const Locale('en'),
            ),
            home: Scaffold(
              body: Center(
                child: AzadiConnectButton(
                  status: status,
                  transitionSeq: status.index + 1,
                  semanticLabel: 'Connect',
                  onPressed: () => taps++,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
      }

      await tester.tap(find.byType(AzadiConnectButton));
      expect(taps, 1);

      // Verify prefers-reduced-motion builds cleanly without running loop errors.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AzadiTheme.build(
              brightness: Brightness.light,
              locale: const Locale('fa'),
            ),
            home: Scaffold(
              body: AzadiConnectButton(
                status: VpnConnectionStatus.connected,
                transitionSeq: 10,
                semanticLabel: 'اتصال',
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
    });

    testWidgets(
        'AzadiConnectButton loops ONLY in connecting and stops in idle/connected/error or TickerMode false',
        (tester) async {
      Widget buildButton(
        VpnConnectionStatus status, {
        bool tickersEnabled = true,
        int seq = 1,
      }) {
        return TickerMode(
          enabled: tickersEnabled,
          child: MaterialApp(
            theme: AzadiTheme.build(
              brightness: Brightness.dark,
              locale: const Locale('en'),
            ),
            home: Scaffold(
              body: Center(
                child: AzadiConnectButton(
                  status: status,
                  transitionSeq: seq,
                  semanticLabel: 'Connect',
                  onPressed: () {},
                ),
              ),
            ),
          ),
        );
      }

      // Idle settles with zero repeating frames.
      await tester.pumpWidget(buildButton(VpnConnectionStatus.idle, seq: 1));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Connected plays one-shot transition bursts then settles with zero frames.
      await tester
          .pumpWidget(buildButton(VpnConnectionStatus.connected, seq: 2));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Error plays one-shot shake then settles with zero frames.
      await tester.pumpWidget(buildButton(VpnConnectionStatus.error, seq: 3));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Connecting actively schedules continuous frames while visible.
      await tester
          .pumpWidget(buildButton(VpnConnectionStatus.connecting, seq: 4));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.hasScheduledFrame, isTrue);

      // Hiding in tray (TickerMode false) freezes connecting loop immediately.
      await tester.pumpWidget(
        buildButton(
          VpnConnectionStatus.connecting,
          tickersEnabled: false,
          seq: 4,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets(
        'Splash plays 1.7s Portal Awakening, handles floating-card window bridge, and hands off',
        (tester) async {
      tester.view.physicalSize = const Size(960, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.binding.setSurfaceSize(const Size(1120, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        SharedPreferences.setMockInitialValues({
          'appearance.localeCode': 'fa',
          'appearance.windowsSplashMode': 'floating-card',
          'audio.splashChime': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final audioBridge = _RecordingAudioBridge();
        final windowBridge = _RecordingWindowBridge();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider.overrideWithValue(audioBridge),
              windowBridgeProvider.overrideWithValue(windowBridge),
            ],
            child: const AzadiApp(),
          ),
        );

        await tester.pump();
        expect(find.byType(AzadiSplashOverlay), findsOneWidget);
        expect(find.text('v1.0.0 • NO-LOGS • ENCRYPTED'), findsOneWidget);
        expect(find.text('راه‌اندازی سرویس هسته شبکه...'), findsOneWidget);
        expect(audioBridge.played, [AzadiSoundEffect.splash]);

        await tester.pump(const Duration(milliseconds: 850));
        expect(find.text('بررسی رابط TUN ویندوز...'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 800));
        expect(find.text('آماده اتصال امن'), findsOneWidget);

        // Complete 1700ms splash timeline + 450ms crossfade handoff
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(windowBridge.calls, ['setMainWindow']);
        expect(find.byType(AzadiSplashOverlay), findsNothing);
        expect(find.byType(AzadiConnectButton), findsOneWidget);

        // Expand kDebugMode overlay dock to access M2DebugControllerBar cleanly
        expect(find.text('خنثی'), findsNothing);
        await tester.tap(find.text('DEBUG'));
        await tester.pump();
        expect(find.text('خنثی'), findsOneWidget);

        // Replay Splash from M2 debug bar in floating-card mode
        await tester.tap(find.text('پخش مجدد Splash (1.7s)'));
        await tester.pump();
        await tester.pump();
        expect(
          windowBridge.calls,
          ['setMainWindow', 'setSplashFloatingCard'],
        );
        expect(find.byType(AzadiSplashOverlay), findsOneWidget);

        // Advance through replay 1700ms + 450ms handoff
        await tester.pump(const Duration(milliseconds: 1750));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(AzadiSplashOverlay), findsNothing);
        expect(
          windowBridge.calls,
          ['setMainWindow', 'setSplashFloatingCard', 'setMainWindow'],
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
        'Splash honors skipSplashScreen=true and prefers-reduced-motion 150ms fade',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.skipSplashScreen': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final audioBridge = _RecordingAudioBridge();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(audioBridge),
          ],
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(AzadiSplashOverlay), findsNothing);
      expect(audioBridge.played, isEmpty);

      // Verify reduced-motion splash completes via calm 150ms + 150ms handoff
      SharedPreferences.setMockInitialValues({
        'appearance.skipSplashScreen': false,
      });
      final prefs2 = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs2)),
              platformAudioBridgeProvider.overrideWithValue(audioBridge),
            ],
            child: const AzadiApp(),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(AzadiSplashOverlay), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(AzadiSplashOverlay), findsNothing);
    });

    testWidgets(
        'startedMinimized=true disables Splash overlay and splash audio chime',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'appearance.skipSplashScreen': false,
        'audio.splashChime': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final audioBridge = _RecordingAudioBridge();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(audioBridge),
          ],
          child: const AzadiApp(startedMinimized: true),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(AzadiSplashOverlay), findsNothing);
      expect(audioBridge.played, isEmpty);
    });
  });
}
