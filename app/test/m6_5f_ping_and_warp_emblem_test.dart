import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/telemetry/live_traffic_monitor.dart';
import 'package:azadi_vpn/core/vpn/socks5_health_prober.dart';
import 'package:azadi_vpn/core/vpn/stage1_relays.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/ui/desktop/desktop_home_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_servers_screen.dart';
import 'package:azadi_vpn/ui/icons/azadi_icon.dart';
import 'package:azadi_vpn/ui/icons/azadi_icons.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_servers_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/shared/country_flag_icon.dart';
import 'package:azadi_vpn/ui/shared/vpn_routing_ui_helpers.dart';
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

class _FakeLiveTelemetryNotifier extends LiveTrafficMonitorNotifier {
  _FakeLiveTelemetryNotifier(this._fixed);
  final LiveTelemetryState _fixed;

  @override
  LiveTelemetryState build() => _fixed;
}

class _LiveWarmLatencyAdapter
    implements VpnEngineAdapter, LiveLatencyMeasurableAdapter {
  _LiveWarmLatencyAdapter({
    this.initialColdLatencyMs = 1561,
    this.warmSequence = const <int>[260, 215],
    this.transportLabel = 'Aether MASQUE (TUN)',
  });

  final int initialColdLatencyMs;
  final List<int> warmSequence;
  final String transportLabel;
  int warmCallCount = 0;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    onProgress?.call(transportLabel);
    return VpnConnectResult(
      transportLabel: transportLabel,
      latencyMs: initialColdLatencyMs,
      warpStage: WarpConnectionStage.connected,
    );
  }

  @override
  Future<int?> measureLiveLatencyMs() async {
    final idx = warmCallCount < warmSequence.length
        ? warmCallCount
        : warmSequence.length - 1;
    warmCallCount++;
    return warmSequence[idx];
  }
}

class _ControllableWindowBridge extends PlatformWindowBridge {
  final StreamController<bool> _visibilityController =
      StreamController<bool>.broadcast();
  bool _visible = true;

  @override
  bool get isWindowVisible => _visible;

  void emitVisibility(bool visible) {
    _visible = visible;
    _visibilityController.add(visible);
  }

  @override
  Stream<bool> get windowVisibilityChanges => _visibilityController.stream;

  @override
  Future<void> dispose() async {
    await _visibilityController.close();
    super.dispose();
  }
}

RemoteConfigPayload _buildRichStage1Config() {
  return RemoteConfigPayload.tryParse(<String, Object?>{
    'schema_version': 1,
    'feature_flags': <String, Object?>{
      'emergency_rescue_enabled': true,
    },
    'vpn_routing': <String, Object?>{
      'clean_warp_endpoints': <String>['162.159.193.1:443'],
      'global_nodes': <Map<String, Object?>>[
        <String, Object?>{
          'id': 'de-1',
          'country': 'DE',
          'server': '203.0.113.50',
          'server_port': 8443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.microsoft.com',
          'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        },
      ],
      'emergency_nodes': <Map<String, Object?>>[
        <String, Object?>{
          'id': 'rescue-nl',
          'type': 'vless',
          'server': '198.51.100.10',
          'server_port': 443,
          'uuid': '11111111-2222-4333-8444-555555555555',
        },
      ],
    },
  })!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 1 Ping Lifecycle & Warm Refresh Architecture', () {
    test(
      'App open (Disconnected) measures ONLY currently selected target once, not full list',
      () async {
        final probedTargets = <String>[];
        final container = ProviderContainer(
          overrides: [
            stage1TcpPingProbeProvider.overrideWithValue((host, port, _) async {
              probedTargets.add('$host:$port');
              if (host == '203.0.113.50') return 180;
              if (host == '198.51.100.10') return 310;
              return 95;
            }),
          ],
        );
        addTearDown(container.dispose);

        final cfg = _buildRichStage1Config();
        final notifier = container.read(stage1RelaysProvider.notifier);

        // Selected mode: WARP -> probes only Cloudflare endpoint, not Global/Emergency.
        await notifier.measureSelectedRelayPing(
          remoteConfig: cfg,
          routeMode: AzadiRouteMode.autoDirect,
          preferredRelayId: 'auto',
        );
        expect(probedTargets, <String>['162.159.193.1:443']);
        expect(
          container.read(stage1RelaysProvider).pingsMs['aether_masque'],
          95,
        );
        expect(
          container.read(stage1RelaysProvider).pingsMs['global_reality'],
          isNull,
        );
        expect(
          container.read(stage1RelaysProvider).pingsMs['emergency:rescue-nl'],
          isNull,
        );

        // Selected mode: Global -> probes only Global node, not Emergency.
        probedTargets.clear();
        await notifier.measureSelectedRelayPing(
          remoteConfig: cfg,
          routeMode: AzadiRouteMode.globalReality,
          preferredRelayId: 'auto',
        );
        expect(probedTargets, <String>['203.0.113.50:8443']);
        expect(
          container.read(stage1RelaysProvider).pingsMs['global_reality'],
          180,
        );
        expect(
          container.read(stage1RelaysProvider).pingsMs['emergency:rescue-nl'],
          isNull,
        );
      },
    );

    test(
      'Servers open enforces 30s debounce cache and blocks direct probes while Connected',
      () async {
        var now = DateTime.utc(2026, 12, 13, 12, 0, 0);
        final probedTargets = <String>[];
        var nextPing = 120;

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(_LiveWarmLatencyAdapter()),
            stage1TcpPingProbeProvider.overrideWithValue((host, port, _) async {
              probedTargets.add('$host:$port');
              return nextPing;
            }),
          ],
        );
        addTearDown(container.dispose);

        final cfg = _buildRichStage1Config();
        final notifier = container.read(stage1RelaysProvider.notifier)
          ..setClockForTesting(() => now);

        // First Servers open -> measures WARP, Global & Emergency.
        await notifier.runPingTests(remoteConfig: cfg, force: false);
        expect(probedTargets.length, 3);
        expect(
          container.read(stage1RelaysProvider).pingsMs['aether_masque'],
          120,
        );

        // Second Servers open after 15s -> served from 30s cache (0 probes).
        probedTargets.clear();
        nextPing = 88;
        now = now.add(const Duration(seconds: 15));
        await notifier.runPingTests(remoteConfig: cfg, force: false);
        expect(probedTargets, isEmpty);
        expect(
          container.read(stage1RelaysProvider).pingsMs['aether_masque'],
          120,
        );

        // Third Servers open after 31s -> cache expired, refreshes cleanly.
        now = now.add(const Duration(seconds: 16));
        await notifier.runPingTests(remoteConfig: cfg, force: false);
        expect(probedTargets.length, 3);
        expect(
          container.read(stage1RelaysProvider).pingsMs['aether_masque'],
          88,
        );

        // Connect tunnel -> direct probes MUST be blocked while Connected
        // so active server is never probed to fake `1 ms / 2 ms`.
        probedTargets.clear();
        nextPing = 1;
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
        expect(container.read(vpnControllerProvider).isConnected, isTrue);

        await notifier.runPingTests(remoteConfig: cfg, force: true);
        await notifier.measureSelectedRelayPing(
          remoteConfig: cfg,
          routeMode: AzadiRouteMode.autoDirect,
          preferredRelayId: 'auto',
          force: true,
        );
        expect(probedTargets, isEmpty);
        expect(
          container.read(stage1RelaysProvider).pingsMs['aether_masque'],
          88,
        );
      },
    );

    test(
      'Connected tunnel replaces cold 1561ms at 1.5s warm probe, refreshes periodically while visible, and pauses in background/tray',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);
        final adapter = _LiveWarmLatencyAdapter(
          initialColdLatencyMs: 1561,
          warmSequence: const <int>[275, 230, 195],
        );
        final windowBridge = _ControllableWindowBridge();
        addTearDown(windowBridge.dispose);

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            windowBridgeProvider.overrideWithValue(windowBridge),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(vpnControllerProvider.notifier);
        await ctrl.handlePrimaryTap();

        // Connected skips cold 1561ms spike and runs immediate first warm 1-RTT probe.
        expect(container.read(vpnControllerProvider).isConnected, isTrue);
        expect(container.read(vpnControllerProvider).latencyMs, isNot(1561));
        expect(ctrl.isWarmLatencyTimerActiveForTesting, isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(container.read(vpnControllerProvider).latencyMs, 275);
        expect(container.read(vpnControllerProvider).isRefreshingLatency, isFalse);
        expect(adapter.warmCallCount, 1);

        // Hiding window (Tray / Android background) immediately stops periodic timer.
        windowBridge.emitVisibility(false);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(container.read(windowVisibilityProvider), isFalse);
        expect(ctrl.isWarmLatencyTimerActiveForTesting, isFalse);

        // Returning visible immediately resumes timer and probes fresh RTT (230ms).
        windowBridge.emitVisibility(true);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(container.read(windowVisibilityProvider), isTrue);
        expect(ctrl.isWarmLatencyTimerActiveForTesting, isTrue);
        expect(container.read(vpnControllerProvider).latencyMs, 230);
        expect(adapter.warmCallCount, 2);

        // Manual refresh while connected updates live tunnel RTT (195ms).
        final refreshed = await ctrl.refreshLiveLatencyNow();
        expect(refreshed, 195);
        expect(container.read(vpnControllerProvider).latencyMs, 195);
      },
    );
  });

  group('Connected Home <-> Servers Sync & WARP Emblem Preservation', () {
    testWidgets(
      'MobileHomeScreen preserves AzadiWarpEmblemIcon (never IR flag) when WARP GeoIP resolves to IR',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final adapter = _LiveWarmLatencyAdapter(
          initialColdLatencyMs: 280,
          warmSequence: const <int>[148],
          transportLabel: 'Aether MASQUE (TUN)',
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
            liveTrafficMonitorProvider.overrideWith(
              () => _FakeLiveTelemetryNotifier(
                const LiveTelemetryState(
                  exitIp: '104.28.10.20',
                  exitCountryCode: 'IR',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(settingsProvider.notifier)
            .selectFreePlanMode(AzadiRouteMode.autoDirect);
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: Scaffold(
                body: MobileHomeScreen(onOpenServers: () {}),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.byType(AzadiWarpEmblemIcon),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.byType(CountryFlagIcon),
          ),
          findsNothing,
        );

        // Even after switching into Servers screen, active card syncs warm 1-RTT `148 ms`
        // (never the cold handshake spike `280 ms` or stale `1 ms`).
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(body: MobileServersScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('148 ms'), findsOneWidget);
        expect(find.text('280 ms'), findsNothing);
        expect(find.text('1 ms'), findsNothing);
      },
    );

    testWidgets(
      'DesktopHomeScreen preserves AzadiWarpEmblemIcon (never IR flag) on WARP, shows flag only on Global, and syncs Servers ping',
      (tester) async {
        tester.view.physicalSize = const Size(1140, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final adapter = _LiveWarmLatencyAdapter(
          initialColdLatencyMs: 315,
          warmSequence: const <int>[172],
          transportLabel: 'Aether MASQUE (System Proxy)',
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
            liveTrafficMonitorProvider.overrideWith(
              () => _FakeLiveTelemetryNotifier(
                const LiveTelemetryState(
                  exitIp: '104.28.10.20',
                  exitCountryCode: 'IR',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(settingsProvider.notifier)
            .selectFreePlanMode(AzadiRouteMode.smartConnect);
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: Scaffold(
                body: DesktopHomeScreen(
                  onOpenServers: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Even under Smart Connect, because Aether MASQUE is active with GeoIP IR,
        // Desktop Home card displays AzadiWarpEmblemIcon and NOT CountryFlagIcon('IR').
        expect(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.byType(AzadiWarpEmblemIcon),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.byType(CountryFlagIcon),
          ),
          findsNothing,
        );

        // Non-WARP Global transport with DE flag keeps DE flag intact.
        expect(
          resolveHomeCardEmblemCode(
            preferredRelayId: 'auto',
            routeMode: AzadiRouteMode.globalReality,
            vpnStatus: VpnConnectionStatus.connected,
            defaultEmblemCode: 'global',
            activeTransport: 'Global • VLESS + Reality',
            exitCountryCode: 'DE',
          ),
          'DE',
        );

        // DesktopServersScreen matches active warm 1-RTT tunnel ping `172 ms`
        // without the cold handshake spike `315 ms` or stale `1 ms`.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(body: DesktopServersScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('172 ms'), findsOneWidget);
        expect(find.text('315 ms'), findsNothing);
        expect(find.text('1 ms'), findsNothing);
      },
    );
  });

  group('1-RTT Plain HTTP Live Probe & Connected Servers Refresh Spinner', () {
    test(
      'probeWarmHttp1RttViaSocks5 uses ATYP=0x01 + Host cp.cloudflare.com, excludes SOCKS5 setup delay, and falls back across targets',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);

        final observedAtyp = <int>[];
        final observedTargets = <String>[];
        final observedHttpRequests = <String>[];

        server.listen((Socket client) {
          var step = 0;
          final buf = <int>[];
          unawaited(
            () async {
              await for (final chunk in client) {
                buf.addAll(chunk);
                if (step == 0 && buf.length >= 3) {
                  // SOCKS5 greeting
                  buf.clear();
                  step = 1;
                  client.add(const <int>[0x05, 0x00]);
                } else if (step == 1 && buf.length >= 10) {
                  final atyp = buf[3];
                  observedAtyp.add(atyp);
                  final ip = '${buf[4]}.${buf[5]}.${buf[6]}.${buf[7]}';
                  final port = (buf[8] << 8) | buf[9];
                  observedTargets.add('$ip:$port');
                  buf.clear();
                  step = 2;
                  // Simulate 220ms tunnel setup delay BEFORE SOCKS5 reply;
                  // 1-RTT HTTP probe must exclude this completely.
                  await Future<void>.delayed(const Duration(milliseconds: 220));
                  client.add(
                    const <int>[0x05, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0],
                  );
                } else if (step == 2) {
                  final text = latin1.decode(buf);
                  if (text.contains('\r\n\r\n')) {
                    observedHttpRequests.add(text);
                    // Simulate ~25ms pure HTTP 1-RTT response.
                    await Future<void>.delayed(const Duration(milliseconds: 25));
                    final isPrimary = observedTargets.length == 1;
                    client.write(
                      isPrimary
                          ? 'HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n'
                          : 'HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n\r\n',
                    );
                    await client.close();
                    break;
                  }
                }
              }
            }(),
          );
        });

        final rttMs = await Socks5HealthProber.probeWarmHttp1RttViaSocks5(
          socksPort: server.port,
          timeoutMs: 3000,
        );
        expect(rttMs, isNotNull);
        expect(rttMs!, greaterThanOrEqualTo(15));
        expect(
          rttMs,
          lessThan(140),
          reason:
              '1-RTT measurement must exclude the 220ms SOCKS5 connect delay.',
        );
        expect(observedAtyp, <int>[0x01, 0x01]);
        expect(observedTargets, <String>['1.1.1.1:80', '104.16.132.229:80']);
        expect(observedHttpRequests.last, contains('GET /generate_204 HTTP/1.1'));
        expect(observedHttpRequests.last, contains('Host: cp.cloudflare.com'));
        expect(observedHttpRequests.last, contains('Connection: keep-alive'));
      },
    );

    testWidgets(
      'MobileServersScreen & DesktopServersScreen Refresh button shows spinner while Connected and updates active card + Home immediately',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        Completer<int?>? manualCompleter;
        final probedTargets = <String>[];

        final adapter = _ControllableWarmAdapter(
          initialColdLatencyMs: 636,
          onMeasure: () {
            manualCompleter = Completer<int?>();
            return manualCompleter!.future;
          },
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
            stage1TcpPingProbeProvider.overrideWithValue((host, port, _) async {
              probedTargets.add('$host:$port');
              return 1;
            }),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(settingsProvider.notifier)
            .selectFreePlanMode(AzadiRouteMode.autoDirect);
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
        // Cold handshake 636ms is suppressed; initial warm 1-RTT shows spinner until resolved.
        expect(container.read(vpnControllerProvider).latencyMs, isNull);
        expect(container.read(vpnControllerProvider).isRefreshingLatency, isTrue);

        // 1. MobileServersScreen: initial warm 1-RTT shows spinner (never 636 ms) -> resolves to 218 ms,
        //    then manual tap on compact Refresh button -> spinner visible -> completes to 218 ms.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(body: MobileServersScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('636 ms'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AzadiServersTestPingButton),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        manualCompleter!.complete(240);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(vpnControllerProvider).latencyMs, 240);
        expect(container.read(vpnControllerProvider).isRefreshingLatency, isFalse);
        expect(find.text('240 ms'), findsOneWidget);

        await tester.tap(find.byType(AzadiServersTestPingButton));
        await tester.pump();

        expect(container.read(vpnControllerProvider).isRefreshingLatency, isTrue);
        expect(
          find.descendant(
            of: find.byType(AzadiServersTestPingButton),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        expect(probedTargets, isEmpty);

        manualCompleter!.complete(218);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          container.read(vpnControllerProvider).isRefreshingLatency,
          isFalse,
        );
        expect(container.read(vpnControllerProvider).latencyMs, 218);
        expect(find.text('218 ms'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AzadiServersTestPingButton),
            matching: find.byWidgetPredicate(
              (w) => w is AzadiIcon && w.iconId == AzadiIconId.refreshPing,
            ),
          ),
          findsOneWidget,
        );

        // 2. DesktopServersScreen: tap Refresh button -> spinner visible -> completes to `194 ms`.
        tester.view.physicalSize = const Size(1140, 740);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(body: DesktopServersScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('218 ms'), findsOneWidget);

        await tester.tap(find.byType(AzadiServersTestPingButton));
        await tester.pump();

        expect(container.read(vpnControllerProvider).isRefreshingLatency, isTrue);
        expect(
          find.descendant(
            of: find.byType(AzadiServersTestPingButton),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        manualCompleter!.complete(194);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          container.read(vpnControllerProvider).isRefreshingLatency,
          isFalse,
        );
        expect(container.read(vpnControllerProvider).latencyMs, 194);
        expect(find.text('194 ms'), findsOneWidget);
        expect(probedTargets, isEmpty);
      },
    );
  });

  group('Session Total Traffic Persistence (Android Recents & Windows Tray)',
      () {
    test(
      'AndroidVpnStatusEvent & AndroidVpnEngineAdapter preserve native totalDownloadBytes/totalUploadBytes across UI restart',
      () async {
        final bridge = _RecordingHydratableAndroidBridge(
          statusEvent: AndroidVpnStatusEvent.fromMap(<String, Object?>{
            'status': 'connected',
            'engineKey': 'aether_masque',
            'transportLabel': 'Aether MASQUE (TUN)',
            'latencyMs': 240,
            'connectedSinceEpochMs':
                DateTime.now().millisecondsSinceEpoch - 60000,
            'clashApiPort': 18290,
            'loopbackProxyPort': 18192,
            'totalDownloadBytes': 48000000,
            'totalUploadBytes': 9500000,
          }),
        );
        final adapter = AndroidVpnEngineAdapter(
          bridge: bridge,
          readSettings: () => const AppSettings(),
        );

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        // Fresh UI container simulating relaunch after swiping app away from Recents.
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(container.dispose);

        // Read telemetry monitor before sync completes.
        expect(container.read(liveTrafficMonitorProvider).totalDownBytes, 0);

        await container.read(vpnControllerProvider.notifier).syncNativeStatus();
        await Future<void>.delayed(Duration.zero);

        final vpn = container.read(vpnControllerProvider);
        expect(vpn.isConnected, isTrue);
        expect(vpn.sessionTotalDownBytes, 48000000);
        expect(vpn.sessionTotalUpBytes, 9500000);

        final telemetry = container.read(liveTrafficMonitorProvider);
        expect(telemetry.totalDownBytes, 48000000);
        expect(telemetry.totalUpBytes, 9500000);

        // Subsequent higher native total updates monotonically without resetting.
        bridge.statusEvent = AndroidVpnStatusEvent.fromMap(<String, Object?>{
          'status': 'connected',
          'engineKey': 'aether_masque',
          'transportLabel': 'Aether MASQUE (TUN)',
          'latencyMs': 220,
          'connectedSinceEpochMs': vpn.connectedAt?.millisecondsSinceEpoch,
          'totalDownloadBytes': 62000000,
          'totalUploadBytes': 12300000,
        });
        await container.read(vpnControllerProvider.notifier).syncNativeStatus();
        await Future<void>.delayed(Duration.zero);

        final updatedTelemetry = container.read(liveTrafficMonitorProvider);
        expect(updatedTelemetry.totalDownBytes, 62000000);
        expect(updatedTelemetry.totalUpBytes, 12300000);
      },
    );

    test(
      'Windows Tray hide/restore preserves and monotonically advances Total bytes, resetting only on disconnect',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);
        final windowBridge = _ControllableWindowBridge();
        addTearDown(windowBridge.dispose);
        final adapter = _HydratableWindowVpnAdapter();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            windowBridgeProvider.overrideWithValue(windowBridge),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(container.dispose);

        // Hydrate connected state with initial 5 MB / 1 MB session totals.
        adapter.hydrated = VpnEngineStatusUpdate(
          status: VpnConnectionStatus.connected,
          activeTransport: 'Aether MASQUE (TUN)',
          latencyMs: 210,
          warpStage: WarpConnectionStage.connected,
          connectedSinceEpochMs:
              DateTime.now().millisecondsSinceEpoch - 30000,
          totalDownloadBytes: 5000000,
          totalUploadBytes: 1000000,
        );
        await container.read(vpnControllerProvider.notifier).syncNativeStatus();
        await Future<void>.delayed(Duration.zero);

        expect(
          container.read(liveTrafficMonitorProvider).totalDownBytes,
          5000000,
        );

        // Minimize to Tray (windowVisibility = false) -> speeds pause, totals preserved.
        windowBridge.emitVisibility(false);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          container.read(liveTrafficMonitorProvider).downBytesPerSec,
          0,
        );
        expect(
          container.read(liveTrafficMonitorProvider).totalDownBytes,
          5000000,
        );
        expect(
          container.read(liveTrafficMonitorProvider).totalUpBytes,
          1000000,
        );

        // Restore from Tray and sync Clash totals accumulated while hidden.
        windowBridge.emitVisibility(true);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        container
            .read(liveTrafficMonitorProvider.notifier)
            .hydrateSessionTotals(
              downBytes: 22000000,
              upBytes: 4200000,
            );
        expect(
          container.read(liveTrafficMonitorProvider).totalDownBytes,
          22000000,
        );
        expect(
          container.read(liveTrafficMonitorProvider).totalUpBytes,
          4200000,
        );

        // Disconnecting resets cumulative totals to 0 cleanly.
        await container.read(vpnControllerProvider.notifier).disconnect();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(liveTrafficMonitorProvider).totalDownBytes, 0);
        expect(container.read(liveTrafficMonitorProvider).totalUpBytes, 0);
      },
    );
  });
}

class _RecordingHydratableAndroidBridge extends AndroidVpnBridge {
  _RecordingHydratableAndroidBridge({required this.statusEvent});

  AndroidVpnStatusEvent statusEvent;

  @override
  Future<AndroidVpnStatusEvent?> getVpnStatus() async => statusEvent;
}

class _HydratableWindowVpnAdapter
    implements VpnEngineAdapter, StatusHydratableAdapter {
  VpnEngineStatusUpdate? hydrated;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus() async => hydrated;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE (TUN)',
      latencyMs: 210,
      warpStage: WarpConnectionStage.connected,
    );
  }
}

class _ControllableWarmAdapter
    implements VpnEngineAdapter, LiveLatencyMeasurableAdapter {
  _ControllableWarmAdapter({
    required this.initialColdLatencyMs,
    required this.onMeasure,
  });

  final int initialColdLatencyMs;
  final Future<int?> Function() onMeasure;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    const label = 'Aether MASQUE (TUN)';
    onProgress?.call(label);
    return VpnConnectResult(
      transportLabel: label,
      latencyMs: initialColdLatencyMs,
      warpStage: WarpConnectionStage.connected,
    );
  }

  @override
  Future<int?> measureLiveLatencyMs() => onMeasure();
}
