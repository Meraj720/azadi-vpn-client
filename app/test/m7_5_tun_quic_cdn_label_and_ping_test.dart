import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/stage1_relays.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/windows/windows_service_pipe_client.dart';
import 'package:azadi_vpn/platform/windows/windows_system_proxy_manager.dart';
import 'package:azadi_vpn/platform/windows/windows_vpn_engine_adapter.dart';
import 'package:azadi_vpn/ui/shared/azadi_formatters.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:cryptography/cryptography.dart';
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
  _NoopRemoteConfigController(this._initial);

  final RemoteConfigPayload _initial;

  @override
  RemoteConfigState build() => RemoteConfigState(config: _initial);

  @override
  Future<RemoteConfigPayload> ensureConfigReadyForConnect({
    bool requireGlobalNodes = false,
    bool Function()? isCancelled,
  }) async {
    return state.config;
  }

  @override
  Future<void> onVpnConnected() async {}
}

class _FakeAndroidVpnBridge extends AndroidVpnBridge {
  _FakeAndroidVpnBridge({
    this.failReality = false,
  });

  final bool failReality;
  final List<String> connectedConfigs = <String>[];

  @override
  Stream<AndroidVpnStatusEvent> get statusEvents =>
      const Stream<AndroidVpnStatusEvent>.empty();

  @override
  Future<AndroidVpnStatusEvent?> getVpnStatus() async => null;

  @override
  Future<bool> hasVpnPermission() async => true;

  @override
  Future<bool> requestPostNotificationsIfNeeded() async => true;

  @override
  Future<int> getAndroidSdkInt() async => 33;

  @override
  Future<AndroidPreparedRuleSets> prepareRuleSets() async =>
      const AndroidPreparedRuleSets(
        dataDir: '',
        geoipIrPath: '',
        geositeIrPath: '',
      );

  @override
  Future<bool> hasAetherQuickReconnectCache() async => false;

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
    connectedConfigs.add(singboxConfigJson);
    final isCdn = SingBoxConfigBuilder.isVlessCdnConfigJson(singboxConfigJson);
    if (failReality && !isCdn) {
      throw const AndroidVpnBridgeException(
        code: 'PROBE_TIMEOUT',
        message: 'Reality node unreachable',
      );
    }
    return AndroidCoreConnectResult(
      engineKey: engineKey,
      transportLabel: isCdn ? 'VLESS + CDN' : 'VLESS + Reality',
      latencyMs: isCdn ? 92 : 68,
      usedHevFallback: false,
      clashApiPort: 18290,
      loopbackProxyPort: 18192,
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> cancelConnecting() async {}
}

class _FakeWindowsPipeClient extends WindowsServicePipeClient {
  _FakeWindowsPipeClient({required this.statusEngineKey});

  final String statusEngineKey;

  @override
  Future<WindowsServiceResponse?> tryPing({bool quickProbe = false}) async {
    return WindowsServiceResponse(
      ok: true,
      status: 'connected',
      serviceMode: true,
      reconnecting: false,
      socksPort: 0,
      engineKey: statusEngineKey,
      clashApiPort: 0,
      uptimeSec: 15,
    );
  }
}

GlobalSubsetNode _makeRealityNode({
  String id = 'eu-reality-1',
  String host = 'reality.example.test',
  int port = 443,
  int weight = 100,
}) {
  return GlobalSubsetNode(
    id: id,
    tier: 'free',
    transport: 'vless_reality',
    weight: weight,
    host: host,
    port: port,
    uuid: '11111111-2222-3333-4444-555555555555',
    flow: 'xtls-rprx-vision',
    sni: 'www.cloudflare.com',
    publicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    shortId: 'abcd1234',
    utls: 'chrome',
  );
}

GlobalSubsetNode _makeCdnNode({
  String id = 'cf-cdn-1',
  String host = 'cdn-edge.azadivpn.test',
  int port = 443,
  int weight = 100,
}) {
  return GlobalSubsetNode(
    id: id,
    tier: 'free',
    transport: 'vless_xhttp_cdn',
    weight: weight,
    host: host,
    port: port,
    uuid: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
    sni: host,
    path: '/azadi-ws',
    ech: true,
    fragment: const TlsFragmentSpec(
      enabled: true,
      length: '15-40',
      intervalMs: '10-25',
    ),
    utls: 'chrome',
  );
}

Future<Map<String, Object?>> _buildSignedV2Payload({
  required List<Map<String, Object?>> globalSubset,
}) async {
  final ed = Ed25519();
  final kp = await ed.newKeyPair();
  final unsigned = <String, Object?>{
    'schema_version': 2,
    'revision': 2026121701,
    'issued_at': '2026-12-17T00:00:00Z',
    'expires_at': '2027-01-17T00:00:00Z',
    'smart_connect_priority': <String>['warp', 'global_reality', 'global_cdn'],
    'warp_profile': const WarpProfileConfig().toJson(),
    'global_subset': globalSubset,
    'ttl_seconds': 3600,
  };
  final canonical = jsonEncode(unsigned);
  final sig = await ed.sign(utf8.encode(canonical), keyPair: kp);
  return <String, Object?>{
    ...unsigned,
    'signature': base64Encode(sig.bytes),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M7.5 Item 1 — Windows TUN QUIC & UDP/443 reject rules (core_runner.cpp)', () {
    test('core_runner.cpp blocks QUIC and UDP/443 strictly for TCP-based direct outbounds', () {
      final cppFile = File('windows/service/core_runner.cpp');
      expect(cppFile.existsSync(), isTrue);
      final src = cppFile.readAsStringSync();

      expect(src, contains('bool IsTcpBasedOutbound(const JsonValue* obj)'));
      expect(src, contains('type == "vless"'));
      expect(src, contains('IsDirectSingBoxEngine(engine_key)'));
      expect(src, contains('IsTcpBasedOutbound(emergency_outbound)'));
      expect(src, contains('quic_rule.object_value["protocol"]'));
      expect(src, contains('"quic"'));
      expect(src, contains('udp443_rule.object_value["network"]'));
      expect(src, contains('"udp"'));
      expect(
        src,
        contains(
          'udp443_rule.object_value["port"] = {JsonValue::Type::kInt, false, 443}',
        ),
      );
      expect(src, contains('"reject"'));
    });

    test('Windows TUN sing-box config with VLESS CDN & Reality QUIC-reject rules passes sing-box.exe check -c (EXIT=0)', () async {
      final singboxExe = File('windows/cores/sing-box.exe');
      if (!Platform.isWindows || !singboxExe.existsSync()) {
        return;
      }

      final cdnNode = _makeCdnNode().toEmergencyRescueNode()!;
      expect(cdnNode.isVlessCdn, isTrue);
      expect(cdnNode.isTcpBasedTunnel, isTrue);

      final tunMap = SingBoxConfigBuilder.buildMap(
        SingBoxConfigInput(
          emergencyNode: cdnNode,
          smartRouteEnabled: true,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          inboundMode: SingBoxInboundMode.tun,
          tunInterfaceName: 'AzadiVPN',
          strictRoute: true,
          tunStack: 'mixed',
          captureIpv6InTun: true,
          processNamesBypass: const <String>[
            'aether.exe',
            'AzadiVpnService.exe',
            'sing-box.exe',
          ],
        ),
      );
      final routeRules = (tunMap['route'] as Map<String, Object?>)['rules']
          as List<Object?>;
      expect(
        routeRules.any(
          (r) => r is Map && r['protocol'] == 'quic' && r['action'] == 'reject',
        ),
        isTrue,
      );
      expect(
        routeRules.any(
          (r) =>
              r is Map &&
              r['network'] == 'udp' &&
              r['port'] == 443 &&
              r['action'] == 'reject',
        ),
        isTrue,
      );

      final tmpDir = Directory.systemTemp.createTempSync('azadi_m7_5_check_');
      try {
        final cfgFile = File('${tmpDir.path}\\sing-box-tun.json');
        cfgFile.writeAsStringSync(jsonEncode(tunMap));
        final res = await Process.run(
          singboxExe.path,
          <String>['check', '-c', cfgFile.path],
          runInShell: false,
        );
        expect(
          res.exitCode,
          0,
          reason: 'sing-box check failed: ${res.stderr}',
        );
      } finally {
        tmpDir.deleteSync(recursive: true);
      }
    });
  });

  group('M7.5 Item 2 — VLESS + CDN display label (CDN-only & Reality->CDN fallback)', () {
    test('EmergencyRescueNode.transportLabel and SingBoxConfigBuilder CDN detectors return exact VLESS + CDN', () {
      final cdnNode = _makeCdnNode().toEmergencyRescueNode()!;
      final realityNode = _makeRealityNode().toEmergencyRescueNode()!;

      expect(cdnNode.transportLabel, 'VLESS + CDN');
      expect(realityNode.transportLabel, 'VLESS + Reality');

      final cdnJson = SingBoxConfigBuilder.buildJson(
        SingBoxConfigInput(
          emergencyNode: cdnNode,
          smartRouteEnabled: true,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
        ),
      );
      final realityJson = SingBoxConfigBuilder.buildJson(
        SingBoxConfigInput(
          emergencyNode: realityNode,
          smartRouteEnabled: true,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
        ),
      );
      final socksJson = SingBoxConfigBuilder.buildJson(
        const SingBoxConfigInput(
          socksPort: 10809,
          smartRouteEnabled: true,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
        ),
      );

      expect(SingBoxConfigBuilder.isVlessCdnConfigJson(cdnJson), isTrue);
      expect(SingBoxConfigBuilder.isVlessCdnConfigJson(realityJson), isFalse);
      expect(SingBoxConfigBuilder.isVlessCdnConfigJson(socksJson), isFalse);
    });

    test('CDN-only Global connect emits VLESS + CDN from first frame through logs and Home UI (never VLESS + Reality)', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'vpn.disclosureAccepted': true,
        'vpn.routeMode': 'global_reality',
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final cdnOnlyConfig = RemoteConfigPayload(
        schemaVersion: 2,
        revision: 2026121702,
        globalSubset: <GlobalSubsetNode>[_makeCdnNode()],
      );
      expect(cdnOnlyConfig.isGlobalCdnOnly, isTrue);

      final fakeBridge = _FakeAndroidVpnBridge();
      final progressSeen = <String>[];

      late ProviderContainer container;
      container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          audioServiceProvider.overrideWithValue(
            AzadiAudioService(_SilentAudioBridge()),
          ),
          remoteConfigProvider.overrideWith(
            () => _NoopRemoteConfigController(cdnOnlyConfig),
          ),
          vpnEngineAdapterProvider.overrideWithValue(
            AndroidVpnEngineAdapter(
              bridge: fakeBridge,
              readSettings: () => container.read(settingsProvider),
              readRemoteConfig: () => container.read(remoteConfigProvider).config,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen<VpnSessionState>(vpnControllerProvider, (_, next) {
        if (next.activeTransport != null) {
          progressSeen.add(next.activeTransport!);
        }
      });

      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();

      final vpn = container.read(vpnControllerProvider);
      expect(vpn.isConnected, isTrue);
      expect(vpn.activeTransport, 'VLESS + CDN');
      expect(progressSeen, isNotEmpty);
      expect(
        progressSeen.any((l) => l.contains('Reality')),
        isFalse,
        reason: 'CDN-only flow must never display VLESS + Reality: $progressSeen',
      );

      final logs = container
          .read(inMemoryLogStoreProvider)
          .entries
          .map((e) => e.message)
          .toList(growable: false);
      expect(
        logs.any((m) => m.contains('VLESS + CDN')),
        isTrue,
        reason: 'Logs must record VLESS + CDN: $logs',
      );
      expect(
        logs.any((m) => m.contains('VLESS + Reality')),
        isFalse,
        reason: 'CDN-only logs must not mention VLESS + Reality: $logs',
      );

      final settings = container.read(settingsProvider);
      expect(
        AzadiFormatters.activeStage1TransportLabel(vpn, settings, isFa: false),
        'VLESS + CDN',
      );
      final homePresentation = resolveHomeRelayPresentation(
        preferredRelayId: settings.preferredRelayId,
        routeMode: settings.routeMode,
        groups: const <Stage1RelayGroup>[],
        pingsMs: const <String, int>{'global_reality': 92},
        isFa: false,
        l10n: lookupAppLocalizations(const Locale('en')),
        liveLatencyMs: vpn.latencyMs,
        vpnStatus: vpn.status,
        activeTransport: vpn.activeTransport,
      );
      expect(homePresentation.subtitle, 'VLESS + CDN');
    });

    test('Reality -> CDN fallback updates progress, logs, and Home UI to VLESS + CDN', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'vpn.disclosureAccepted': true,
        'vpn.routeMode': 'global_reality',
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final dualConfig = RemoteConfigPayload(
        schemaVersion: 2,
        revision: 2026121703,
        globalSubset: <GlobalSubsetNode>[
          _makeRealityNode(),
          _makeCdnNode(),
        ],
      );
      expect(dualConfig.isGlobalCdnOnly, isFalse);

      final fakeBridge = _FakeAndroidVpnBridge(failReality: true);
      final observedTransports = <String>[];

      late ProviderContainer container;
      container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          audioServiceProvider.overrideWithValue(
            AzadiAudioService(_SilentAudioBridge()),
          ),
          remoteConfigProvider.overrideWith(
            () => _NoopRemoteConfigController(dualConfig),
          ),
          vpnEngineAdapterProvider.overrideWithValue(
            AndroidVpnEngineAdapter(
              bridge: fakeBridge,
              readSettings: () => container.read(settingsProvider),
              readRemoteConfig: () => container.read(remoteConfigProvider).config,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.listen<VpnSessionState>(vpnControllerProvider, (_, next) {
        if (next.activeTransport != null) {
          observedTransports.add(next.activeTransport!);
        }
      });

      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();

      final vpn = container.read(vpnControllerProvider);
      expect(vpn.isConnected, isTrue);
      expect(vpn.activeTransport, 'VLESS + CDN');
      expect(fakeBridge.connectedConfigs.length, 2);
      expect(
        SingBoxConfigBuilder.isVlessCdnConfigJson(
          fakeBridge.connectedConfigs.first,
        ),
        isFalse,
      );
      expect(
        SingBoxConfigBuilder.isVlessCdnConfigJson(
          fakeBridge.connectedConfigs.last,
        ),
        isTrue,
      );
      expect(observedTransports, contains('VLESS + Reality'));
      expect(observedTransports.last, 'VLESS + CDN');

      final logs = container
          .read(inMemoryLogStoreProvider)
          .entries
          .map((e) => e.message)
          .toList(growable: false);
      expect(
        logs.any((m) => m.contains('Probing transport candidate: VLESS + CDN')),
        isTrue,
      );
      expect(
        logs.any((m) => m.contains('Tunnel protected via VLESS + CDN')),
        isTrue,
      );
    });

    test('CoreOrchestrator notifies per-direct-node CDN vs Reality label and AzadiVpnService.kt classifies CDN outbounds', () async {
      final orchestrator = CoreOrchestrator();
      final realityNode = _makeRealityNode().toEmergencyRescueNode()!;
      final cdnNode = _makeCdnNode().toEmergencyRescueNode()!;
      final attemptedLabels = <String>[];

      final outcome = await orchestrator.connectWithFallback(
        androidSdkInt: 33,
        smartRouteEnabled: true,
        geoipIrRulePath: '',
        geositeIrRulePath: '',
        emergencyNodes: const <EmergencyRescueNode>[],
        globalNodes: <EmergencyRescueNode>[realityNode, cdnNode],
        customPriorityKeys: const <String>['global_reality'],
        onAttemptingDirectNode: (engine, node) {
          attemptedLabels.add(node.transportLabel);
        },
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          if (!SingBoxConfigBuilder.isVlessCdnConfigJson(singboxConfigJson)) {
            throw StateError('Reality blocked');
          }
          return CoreAttemptOutcome(
            engine: engine,
            transportLabel: 'VLESS + CDN (TUN)',
            latencyMs: 88,
          );
        },
      );

      expect(attemptedLabels, <String>['VLESS + Reality', 'VLESS + CDN']);
      expect(outcome.transportLabel, 'VLESS + CDN (TUN)');

      final ktFile = File(
        'android/app/src/main/kotlin/me/azadivpn/app/vpn/AzadiVpnService.kt',
      );
      expect(ktFile.existsSync(), isTrue);
      final ktSrc = ktFile.readAsStringSync();
      expect(ktSrc, contains('isVlessCdnSingBoxConfig'));
      expect(ktSrc, contains('"VLESS + CDN"'));

      final winAdapter = WindowsVpnEngineAdapter(
        pipeClient: _FakeWindowsPipeClient(statusEngineKey: 'global_reality'),
        proxyManager: WindowsSystemProxyManager(),
        readSettings: () => const AppSettings(
          routeMode: AzadiRouteMode.globalReality,
        ),
        readRemoteConfig: () => RemoteConfigPayload(
          schemaVersion: 2,
          revision: 2026121704,
          globalSubset: <GlobalSubsetNode>[_makeCdnNode()],
        ),
      );
      expect(winAdapter.isConfigured, isTrue);
    });
  });

  group('M7.5 Item 2b — Pre-connect TCP ping for CDN-only and drained-Reality Global configs', () {
    test('v2 RemoteConfigPayload.tryParse derives globalNodes from active CDN when no active Reality node exists', () async {
      final raw = await _buildSignedV2Payload(
        globalSubset: <Map<String, Object?>>[
          _makeCdnNode(host: 'cdn-only.azadivpn.test', port: 2053).toJson(),
        ],
      );
      final parsed = RemoteConfigPayload.tryParse(raw);
      expect(parsed, isNotNull);
      expect(parsed!.isGlobalCdnOnly, isTrue);
      expect(parsed.vpnRouting.globalNodes.length, 1);
      expect(parsed.vpnRouting.globalNodes.first.isVlessCdn, isTrue);
      expect(
        parsed.vpnRouting.globalNodes.first.serverHost,
        'cdn-only.azadivpn.test',
      );
      expect(parsed.vpnRouting.globalNodes.first.serverPort, 2053);
    });

    test('Stage1RelaysNotifier pre-connect pings CDN host:port when CDN-only (no Reality node)', () async {
      final probedTargets = <String>[];
      final raw = await _buildSignedV2Payload(
        globalSubset: <Map<String, Object?>>[
          _makeCdnNode(host: 'cdn-edge.azadivpn.test', port: 8443).toJson(),
        ],
      );
      final parsed = RemoteConfigPayload.tryParse(raw)!;

      final container = ProviderContainer(
        overrides: [
          stage1TcpPingProbeProvider.overrideWithValue(
            (String host, int port, Duration timeout) async {
              probedTargets.add('$host:$port');
              return host == 'cdn-edge.azadivpn.test' && port == 8443 ? 74 : null;
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(stage1RelaysProvider.notifier)
          .measureSelectedRelayPing(
            remoteConfig: parsed,
            routeMode: AzadiRouteMode.globalReality,
            preferredRelayId: 'auto',
            force: true,
          );

      expect(probedTargets, <String>['cdn-edge.azadivpn.test:8443']);
      expect(
        container.read(stage1RelaysProvider).pingsMs['global_reality'],
        74,
      );
    });

    test('Stage1RelaysNotifier falls back to CDN host:port when Reality node is draining (weight=0)', () async {
      final probedTargets = <String>[];
      final raw = await _buildSignedV2Payload(
        globalSubset: <Map<String, Object?>>[
          _makeRealityNode(
            host: 'drained-reality.example.test',
            port: 443,
            weight: 0,
          ).toJson(),
          _makeCdnNode(
            host: 'cdn-active.azadivpn.test',
            port: 443,
            weight: 100,
          ).toJson(),
        ],
      );
      final parsed = RemoteConfigPayload.tryParse(raw)!;

      final container = ProviderContainer(
        overrides: [
          stage1TcpPingProbeProvider.overrideWithValue(
            (String host, int port, Duration timeout) async {
              probedTargets.add('$host:$port');
              return host == 'cdn-active.azadivpn.test' ? 63 : 999;
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(stage1RelaysProvider.notifier).runPingTests(
            remoteConfig: parsed,
            force: true,
          );

      expect(probedTargets, contains('cdn-active.azadivpn.test:443'));
      expect(
        probedTargets.any((t) => t.contains('drained-reality.example.test')),
        isFalse,
      );
      expect(
        container.read(stage1RelaysProvider).pingsMs['global_reality'],
        63,
      );
    });
  });
}
