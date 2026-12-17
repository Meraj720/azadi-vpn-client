import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/telemetry/live_traffic_monitor.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/socks5_health_prober.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/ui/desktop/desktop_home_screen.dart';
import 'package:azadi_vpn/ui/icons/azadi_icon.dart';
import 'package:azadi_vpn/ui/icons/azadi_icons.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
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

class _RecordingAndroidBridge extends AndroidVpnBridge {
  _RecordingAndroidBridge({required this.statusEvent});

  AndroidVpnStatusEvent statusEvent;
  final StreamController<AndroidVpnStatusEvent> statusController =
      StreamController<AndroidVpnStatusEvent>.broadcast();

  int disconnectCalls = 0;
  int cancelConnectingCalls = 0;
  int connectCoreCalls = 0;
  int getVpnStatusCalls = 0;

  @override
  Stream<AndroidVpnStatusEvent> get statusEvents => statusController.stream;

  @override
  Future<AndroidVpnStatusEvent?> getVpnStatus() async {
    getVpnStatusCalls++;
    return statusEvent;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  @override
  Future<void> cancelConnecting() async {
    cancelConnectingCalls++;
  }

  @override
  Future<AndroidCoreConnectResult> connectCore({
    required String engineKey,
    required String singboxConfigJson,
    required String hevSocks5Yaml,
    required int socksPort,
    required int mtu,
    required int connectTimeoutMs,
    required int probeTimeoutMs,
    required bool smartRouteEnabled,
    bool allowIpv6 = false,
    String aetherProtocol = 'masque_auto',
    String exitCountryCode = 'auto',
    String scanMode = 'turbo',
    String dpiNoise = 'firewall',
    bool tlsFragmentEnabled = false,
    String tlsFragmentSize = '8-16',
    String tlsFragmentDelay = '2-10',
    bool echEnabled = false,
    String ipPreference = 'v4',
    String upstreamProxyUrl = '',
    String preferredMasqueVariant = 'quic',
    bool forceGatewayRescan = false,
    String masqueSni = 'www.cloudflare.com',
    bool enableQuicV2Opener = true,
    bool enableH2Fallback = true,
    bool enableNoize = true,
    bool quickReconnect = true,
    String? cleanWarpEndpoint,
    bool splitTunnelingEnabled = false,
    String splitTunnelingMode = 'bypass',
    List<String> splitTunnelingApps = const <String>[],
  }) async {
    connectCoreCalls++;
    return AndroidCoreConnectResult(
      engineKey: engineKey,
      transportLabel:
          engineKey == 'global_reality' ? 'VLESS + Reality' : 'Aether MASQUE',
      latencyMs: 145,
      clashApiPort: 18290,
      loopbackProxyPort: 18192,
    );
  }
}

class _PendingConnectAdapter implements VpnEngineAdapter {
  _PendingConnectAdapter();

  final Completer<VpnConnectResult> connectCompleter =
      Completer<VpnConnectResult>();

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) {
    return connectCompleter.future;
  }

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}
}

class _ManualPingTestAdapter
    implements VpnEngineAdapter, LiveLatencyMeasurableAdapter {
  _ManualPingTestAdapter({
    required this.initialLatencyMs,
    required this.onMeasure,
  });

  final int initialLatencyMs;
  final Future<int?> Function() onMeasure;
  int measureCallCount = 0;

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
    const label = 'VLESS + Reality';
    onProgress?.call(label);
    return VpnConnectResult(
      transportLabel: label,
      latencyMs: initialLatencyMs,
    );
  }

  @override
  Future<int?> measureLiveLatencyMs() {
    measureCallCount++;
    return onMeasure();
  }
}

Widget _wrapTestApp({
  required ProviderContainer container,
  required Widget child,
}) {
  return UncontrolledProviderScope(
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
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. Android Cold-Relaunch After Recents Swipe Keeps VPN Connected', () {
    test(
      'Recents swipe (container dispose) + cold relaunch with autoConnectOnLaunch=true hydrates Connected state + totals with ZERO disconnect/stop/reconnect calls',
      () async {
        final connectedSince =
            DateTime.now().millisecondsSinceEpoch - 125000;
        final bridge = _RecordingAndroidBridge(
          statusEvent: AndroidVpnStatusEvent.fromMap(<String, Object?>{
            'status': 'connected',
            'engineKey': 'global_reality',
            'transportLabel': 'VLESS + Reality',
            'latencyMs': 186,
            'connectedSinceEpochMs': connectedSince,
            'clashApiPort': 18290,
            'loopbackProxyPort': 18192,
            'totalDownloadBytes': 74500000,
            'totalUploadBytes': 14200000,
          }),
        );
        addTearDown(bridge.statusController.close);

        SharedPreferences.setMockInitialValues(<String, Object>{
          'vpn.autoConnectOnLaunch': true,
          'vpn.routeMode': 'global_reality',
          'vpn.disclosureAccepted': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        // Session 1: UI active while AzadiVpnService is connected.
        final firstAdapter = AndroidVpnEngineAdapter(
          bridge: bridge,
          readSettings: repo.load,
        );
        final session1 = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(firstAdapter),
          ],
        );
        await session1.read(vpnControllerProvider.notifier).syncNativeStatus();
        expect(session1.read(vpnControllerProvider).isConnected, isTrue);

        // Simulate swiping app away from Recents -> Flutter engine / UI container destroyed.
        session1.dispose();
        expect(bridge.disconnectCalls, 0);
        expect(bridge.cancelConnectingCalls, 0);

        // Session 2: Cold relaunch creates a brand new adapter & ProviderContainer
        // while AzadiVpnService stays connected in the background.
        int? hydratedClashPort;
        int? hydratedLoopbackPort;
        final relaunchedAdapter = AndroidVpnEngineAdapter(
          bridge: bridge,
          readSettings: repo.load,
          onClashApiPort: (p) => hydratedClashPort = p,
          onLoopbackProxyPort: (p) => hydratedLoopbackPort = p,
        );
        final session2 = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(relaunchedAdapter),
          ],
        );
        addTearDown(session2.dispose);

        // Trigger the exact auto-connect-on-launch entry point (`connectIfIdle`)
        // before manual sync finishes, proving it hydrates first and NEVER calls
        // disconnect(), cancelConnecting(), or connectCore().
        await session2.read(vpnControllerProvider.notifier).connectIfIdle();
        await Future<void>.delayed(Duration.zero);

        final vpn = session2.read(vpnControllerProvider);
        expect(vpn.status, VpnConnectionStatus.connected);
        expect(vpn.activeTransport, 'VLESS + Reality');
        expect(vpn.latencyMs, 186);
        expect(vpn.connectedAt?.millisecondsSinceEpoch, connectedSince);
        expect(vpn.sessionTotalDownBytes, 74500000);
        expect(vpn.sessionTotalUpBytes, 14200000);
        expect(hydratedClashPort, 18290);
        expect(hydratedLoopbackPort, 18192);

        final telemetry = session2.read(liveTrafficMonitorProvider);
        expect(telemetry.totalDownBytes, 74500000);
        expect(telemetry.totalUpBytes, 14200000);

        expect(
          bridge.disconnectCalls,
          0,
          reason: 'Cold relaunch must NEVER disconnect an active AzadiVpnService.',
        );
        expect(
          bridge.cancelConnectingCalls,
          0,
          reason: 'Cold relaunch must NEVER cancel an active AzadiVpnService.',
        );
        expect(
          bridge.connectCoreCalls,
          0,
          reason: 'Cold relaunch must NEVER restart/reconnect an already connected tunnel.',
        );
      },
    );
  });

  group('2. True 1-RTT HTTP Keep-Alive /generate_204 Measurement', () {
    test(
      'probeTunDirectHttp1Rtt reuses one TCP socket with Connection: keep-alive and excludes initial handshake/warm-up delay',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);

        var connectionCount = 0;
        final requestsOnSocket = <String>[];

        server.listen((Socket client) {
          connectionCount++;
          final buf = <int>[];
          var reqIndex = 0;
          unawaited(
            () async {
              await for (final chunk in client) {
                buf.addAll(chunk);
                while (true) {
                  final text = latin1.decode(buf);
                  final endIdx = text.indexOf('\r\n\r\n');
                  if (endIdx == -1) break;
                  final req = text.substring(0, endIdx);
                  requestsOnSocket.add(req);
                  buf.removeRange(0, endIdx + 4);
                  reqIndex++;
                  if (reqIndex == 1) {
                    // Simulate slow remote TCP/stream warm-up on first request (220ms).
                    await Future<void>.delayed(
                      const Duration(milliseconds: 220),
                    );
                    client.write(
                      'HTTP/1.1 204 No Content\r\n'
                      'Connection: keep-alive\r\n'
                      'Content-Length: 0\r\n\r\n',
                    );
                  } else {
                    // Simulate pure 1-RTT response on keep-alive request #2 (~25ms).
                    await Future<void>.delayed(
                      const Duration(milliseconds: 25),
                    );
                    client.write(
                      'HTTP/1.1 204 No Content\r\n'
                      'Connection: keep-alive\r\n'
                      'Content-Length: 0\r\n\r\n',
                    );
                    await client.close();
                    return;
                  }
                }
              }
            }(),
          );
        });

        final rttMs = await Socks5HealthProber.probeTunDirectHttp1Rtt(
          targets: <({String host, int port, String hostHeader, String path})>[
            (
              host: '127.0.0.1',
              port: server.port,
              hostHeader: 'cp.cloudflare.com',
              path: '/generate_204',
            ),
          ],
          timeoutMs: 3000,
        );

        expect(rttMs, isNotNull);
        expect(connectionCount, 1);
        expect(requestsOnSocket.length, 2);
        expect(requestsOnSocket[0], contains('GET /generate_204 HTTP/1.1'));
        expect(requestsOnSocket[0], contains('Host: cp.cloudflare.com'));
        expect(requestsOnSocket[0], contains('Connection: keep-alive'));
        expect(requestsOnSocket[1], contains('Connection: keep-alive'));
        expect(rttMs!, greaterThanOrEqualTo(15));
        expect(
          rttMs,
          lessThan(140),
          reason:
              '1-RTT Keep-Alive ping must exclude the 220ms initial handshake/warm-up delay.',
        );
      },
    );
  });

  group('3. Zero Aether MASQUE / Smart WARP Flash When Connecting in Global Mode',
      () {
    testWidgets(
      'Clicking Connect in Global mode immediately renders VLESS + Reality and Global icon (never Aether MASQUE or Smart • Cloudflare WARP)',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues(<String, Object>{
          'vpn.disclosureAccepted': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final adapter = _PendingConnectAdapter();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(() {
          if (!adapter.connectCompleter.isCompleted) {
            adapter.connectCompleter.complete(
              const VpnConnectResult(
                transportLabel: 'VLESS + Reality',
                latencyMs: 180,
              ),
            );
          }
          container.dispose();
        });

        await container
            .read(settingsProvider.notifier)
            .selectFreePlanMode(AzadiRouteMode.globalReality);

        await tester.pumpWidget(
          _wrapTestApp(
            container: container,
            child: MobileHomeScreen(onOpenServers: () {}),
          ),
        );
        await tester.pump();

        // Initiate connect WITHOUT completing adapter.connect() so we inspect Frame 1 of Connecting.
        unawaited(
          container.read(vpnControllerProvider.notifier).handlePrimaryTap(),
        );
        await tester.pump();

        final vpn = container.read(vpnControllerProvider);
        expect(vpn.status, VpnConnectionStatus.connecting);
        expect(vpn.activeTransport, 'VLESS + Reality');
        expect(vpn.connectingStage, 'VLESS + Reality');

        expect(find.textContaining('Aether MASQUE'), findsNothing);
        expect(find.textContaining('Smart •'), findsNothing);
        expect(find.textContaining('Cloudflare WARP'), findsNothing);
        expect(find.text('VLESS + Reality'), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.byType(AzadiWarpEmblemIcon),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.byWidgetPredicate(
              (w) => w is AzadiIcon && w.iconId == AzadiIconId.serversGlobe,
            ),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('4. Clickable Ping Capsule on Home Location Card (Mobile & Desktop)',
      () {
    testWidgets(
      'Tapping Home ping capsule while Connected refreshes 1-RTT ping with inline spinner, debounces rapid clicks, and never opens Servers',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var now = DateTime.utc(2026, 12, 16, 12, 0, 0);
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        Completer<int?>? probeCompleter;

        final adapter = _ManualPingTestAdapter(
          initialLatencyMs: 417,
          onMeasure: () {
            probeCompleter = Completer<int?>();
            return probeCompleter!.future;
          },
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(vpnControllerProvider.notifier)
          ..setClockForTesting(() => now);
        await container
            .read(settingsProvider.notifier)
            .selectFreePlanMode(AzadiRouteMode.globalReality);
        await ctrl.handlePrimaryTap();
        // Cold handshake 417ms is suppressed; initial warm 1-RTT shows spinner immediately.
        expect(container.read(vpnControllerProvider).latencyMs, isNull);
        expect(container.read(vpnControllerProvider).isRefreshingLatency, isTrue);

        var openServersTaps = 0;

        // 1) MobileHomeScreen test
        await tester.pumpWidget(
          _wrapTestApp(
            container: container,
            child: MobileHomeScreen(onOpenServers: () => openServersTaps++),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('417 ms'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AzadiLatencyCapsule),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        // Complete initial warm 1-RTT -> displays 188 ms directly (never 417 ms).
        probeCompleter!.complete(188);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(vpnControllerProvider).latencyMs, 188);
        expect(container.read(vpnControllerProvider).isRefreshingLatency, isFalse);
        expect(find.text('188 ms'), findsOneWidget);

        // Tap ping capsule -> triggers live ping refresh & spinner, does NOT open Servers.
        await tester.tap(find.byType(AzadiLatencyCapsule));
        await tester.pump();

        expect(openServersTaps, 0);
        expect(adapter.measureCallCount, 2);
        expect(container.read(vpnControllerProvider).isRefreshingLatency, isTrue);
        expect(
          find.descendant(
            of: find.byType(AzadiLatencyCapsule),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        // Rapid second tap while still loading -> ignored & does NOT open Servers.
        await tester.tap(find.byType(AzadiLatencyCapsule));
        await tester.pump();
        expect(openServersTaps, 0);
        expect(adapter.measureCallCount, 2);

        // Complete ping refresh -> displays 164 ms and hides spinner.
        probeCompleter!.complete(164);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(container.read(vpnControllerProvider).latencyMs, 164);
        expect(find.text('164 ms'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AzadiLatencyCapsule),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsNothing,
        );

        // Rapid tap within 1500ms cooldown -> debounced cleanly, no extra probe.
        now = now.add(const Duration(milliseconds: 400));
        await tester.tap(find.byType(AzadiLatencyCapsule));
        await tester.pump();
        expect(openServersTaps, 0);
        expect(adapter.measureCallCount, 2);

        // 2) DesktopHomeScreen test after cooldown expires.
        now = now.add(const Duration(milliseconds: 1600));
        tester.view.physicalSize = const Size(1140, 740);
        await tester.pumpWidget(
          _wrapTestApp(
            container: container,
            child: DesktopHomeScreen(onOpenServers: () => openServersTaps++),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byType(AzadiLatencyCapsule));
        await tester.pump();
        expect(openServersTaps, 0);
        expect(adapter.measureCallCount, 3);
        expect(
          find.descendant(
            of: find.byType(AzadiLatencyCapsule),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        probeCompleter!.complete(152);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('152 ms'), findsOneWidget);

        // Tapping the main card title outside the ping capsule STILL opens Servers.
        await tester.tap(
          find.descendant(
            of: find.byType(AzadiRelaySelectorCard),
            matching: find.text('Global'),
          ),
        );
        await tester.pump();
        expect(openServersTaps, 1);
      },
    );
  });

  group('5. sing-box QUIC Reject Rules & Optimal TUN MTU (1280..1400)', () {
    test(
      'VLESS + Reality config blocks QUIC (protocol: quic & udp/443 -> reject), clamps MTU to 1280..1400, and passes sing-box.exe check -c',
      () async {
        final vlessNode = EmergencyRescueNode(
          id: 'global-de-1',
          countryCode: 'DE',
          outboundConfig: EmergencyRescueNode.buildVlessRealityOutbound(
            server: '203.0.113.50',
            serverPort: 443,
            uuid: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
            sni: 'www.microsoft.com',
            publicKey: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
            shortId: '1234abcd',
          ),
        );

        final inputHighMtu = SingBoxConfigInput(
          emergencyNode: vlessNode,
          smartRouteEnabled: true,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          mtu: 1500, // Must be clamped down to optimal 1400 (never 1500).
          allowIpv6: false,
          captureIpv6InTun: true,
          inboundMode: SingBoxInboundMode.tun,
          loopbackMixedPort: 18192,
        );

        final map = SingBoxConfigBuilder.buildMap(inputHighMtu);
        final inbounds = map['inbounds']! as List<Object?>;
        final tunIn = inbounds.first! as Map<String, Object?>;
        expect(tunIn['mtu'], 1400);

        final lowMtuMap = SingBoxConfigBuilder.buildMap(
          SingBoxConfigInput(
            emergencyNode: vlessNode,
            smartRouteEnabled: true,
            geoipIrRulePath: '',
            geositeIrRulePath: '',
            mtu: 1200,
          ),
        );
        expect(
          ((lowMtuMap['inbounds']! as List<Object?>).first!
              as Map<String, Object?>)['mtu'],
          1280,
        );

        final route = map['route']! as Map<String, Object?>;
        final rules = (route['rules']! as List<Object?>)
            .cast<Map<String, Object?>>();

        final hasQuicProtoReject = rules.any(
          (r) => r['protocol'] == 'quic' && r['action'] == 'reject',
        );
        final hasUdp443Reject = rules.any(
          (r) =>
              r['network'] == 'udp' &&
              r['port'] == 443 &&
              r['action'] == 'reject',
        );
        expect(hasQuicProtoReject, isTrue);
        expect(hasUdp443Reject, isTrue);

        // SOCKS5-backed WARP config should NOT add QUIC reject by default.
        final warpMap = SingBoxConfigBuilder.buildMap(
          const SingBoxConfigInput(
            socksPort: 18080,
            smartRouteEnabled: true,
            geoipIrRulePath: '',
            geositeIrRulePath: '',
            mtu: 1280,
          ),
        );
        final warpRules = ((warpMap['route']! as Map<String, Object?>)['rules']!
                as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          warpRules.any((r) => r['protocol'] == 'quic' && r['action'] == 'reject'),
          isFalse,
        );

        // Validate exact generated JSON with sing-box.exe check -c on Windows.
        if (Platform.isWindows) {
          final singBoxExe = File('windows/cores/sing-box.exe');
          if (singBoxExe.existsSync()) {
            final tmpDir =
                await Directory.systemTemp.createTemp('azadi_singbox_check_');
            try {
              final cfgFile = File('${tmpDir.path}/global_vless_reality.json');
              await cfgFile.writeAsString(
                SingBoxConfigBuilder.buildJson(inputHighMtu),
                encoding: utf8,
              );
              final proc = await Process.run(
                singBoxExe.path,
                <String>['check', '-c', cfgFile.path],
              );
              expect(
                proc.exitCode,
                0,
                reason:
                    'sing-box.exe check failed: ${proc.stdout} ${proc.stderr}',
              );
            } finally {
              await tmpDir.delete(recursive: true);
            }
          }
        }
      },
    );
  });
}
