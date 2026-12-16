import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/remote_config/doh_txt_resolver.dart';
import 'package:azadi_vpn/core/remote_config/ed25519_verifier.dart';
import 'package:azadi_vpn/core/remote_config/global_node_loader.dart';
import 'package:azadi_vpn/core/remote_config/last_valid_config_store.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _SilentAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _StubHttpClient extends http.BaseClient {
  _StubHttpClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request) _handler;
  int requestCount = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestCount++;
    final resp = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

/// Minimal adapter that runs real `EffectiveRemoteRouting.resolveAdapterRoutingPlan`
/// against the live `remoteConfigProvider` state just like Windows/Android adapters.
class _RoutingCheckingAdapter implements VpnEngineAdapter {
  _RoutingCheckingAdapter({
    required this.readSettings,
    required this.readRemoteConfig,
    this.readRemoteConfigDiagnostic,
    this.runFastProbe,
  });

  final AppSettings Function() readSettings;
  final RemoteConfigPayload Function() readRemoteConfig;
  final String? Function()? readRemoteConfigDiagnostic;
  final bool? runFastProbe;

  int connectCalls = 0;
  List<String> resolvedGlobalNodeIds = <String>[];

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates =>
      const Stream<VpnEngineStatusUpdate>.empty();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    connectCalls++;
    final settings = readSettings();
    final remoteConfig = readRemoteConfig();
    final routing = EffectiveRemoteRouting.resolve(
      settings: settings,
      remoteConfig: remoteConfig,
    );
    final plan = await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
      settings: settings,
      remoteConfig: remoteConfig,
      routing: routing,
      runFastProbe: runFastProbe,
      remoteConfigDiagnostic: readRemoteConfigDiagnostic?.call(),
    );
    resolvedGlobalNodeIds =
        plan.globalNodes.map((n) => n.id).toList(growable: false);
    return const VpnConnectResult(
      transportLabel: 'VLESS + Reality',
      latencyMs: 120,
    );
  }

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}
}

http.Response _jsonUtf8Response(String jsonText, [int statusCode = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonText),
    statusCode,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

/// Mirrors the exact production `https://api.azadivpn.me/v2/config` JSON envelope
/// structure (REV=2026121302, single active `eu-test-1` `vless_reality` node).
Map<String, Object?> _buildLiveLikeV2Payload({
  int revision = 2026121302,
  DateTime? issuedAt,
  DateTime? expiresAt,
  int nodeWeight = 100,
  bool includeGlobalNode = true,
}) {
  final issued = (issuedAt ?? DateTime.utc(2026, 12, 15, 12, 56, 10)).toUtc();
  final expires =
      (expiresAt ?? DateTime.utc(2027, 1, 14, 12, 56, 10)).toUtc();
  return <String, Object?>{
    'schema_version': 2,
    'revision': revision,
    'issued_at': issued.toIso8601String(),
    'expires_at': expires.toIso8601String(),
    'smart_connect_priority': <String>['warp', 'global_reality', 'global_cdn'],
    'warp_profile': <String, Object?>{
      'engine': 'aether',
      'min_version': '2.4.0',
      'masque_sni':
          'android.chat.openai.com,openai.com,chatgpt.com,grok.com,nodejs.org,hubspot.com',
      'enable_quic_v2_opener': true,
      'enable_h2_fallback': true,
      'enable_noize': true,
      'fragment': <String, Object?>{
        'enabled': true,
        'length': '10-30',
        'interval_ms': '10-20',
      },
      'mtu': 1280,
      'quick_reconnect': true,
      'gool': false,
    },
    'global_subset': <Map<String, Object?>>[
      if (includeGlobalNode)
        <String, Object?>{
          'id': 'eu-test-1',
          'tier': 'free',
          'transport': 'vless_reality',
          'weight': nodeWeight,
          'host': '203.0.113.42',
          'port': 443,
          'uuid': '6aa4c7ea-dac2-40ef-8780-abb05f978173',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.microsoft.com',
          'public_key': '_jvjl867LO_hraeqVVmi4kHeBZym0btsi5emMEZNzVg',
          'short_id': '324fcf12012bc5cd',
          'utls': 'chrome',
        },
    ],
    'official_links': <String, Object?>{
      'website': 'https://azadivpn.me',
      'privacy_policy': 'https://azadivpn.me/privacy',
      'support': 'https://azadivpn.me/support',
      'donate': 'https://azadivpn.me/donate',
      'telegram': '',
    },
    'feature_flags': <String, Object?>{
      'smart_route_enabled': true,
      'emergency_rescue_enabled': false,
    },
    'app_version': <String, Object?>{
      'android': <String, Object?>{
        'latest_version': '1.0.0',
        'min_required_version': '1.0.0',
        'play_store_url':
            'https://play.google.com/store/apps/details?id=me.azadivpn.app',
        'direct_download_url': 'https://azadivpn.me/download/android',
        'release_notes': <String, Object?>{
          'en': 'Initial release.',
          'fa': 'نسخه اولیه.',
        },
      },
      'windows': <String, Object?>{
        'latest_version': '1.0.0',
        'min_required_version': '1.0.0',
        'download_url': 'https://azadivpn.me/download/windows',
        'sha256': '',
        'release_notes': <String, Object?>{
          'en': 'Initial release.',
          'fa': 'نسخه اولیه.',
        },
      },
    },
    'announcements': <Map<String, Object?>>[],
    'ads': <String, Object?>{
      'popup': <String, Object?>{'enabled': false},
      'video': <String, Object?>{'enabled': false},
    },
    'ttl_seconds': 3600,
  };
}

Future<String> _signV2(
  Map<String, Object?> payload,
  SimpleKeyPair keyPair,
) async {
  final ed = Ed25519();
  final canonical = CanonicalJson.encodeWithoutSignature(payload);
  final sig = await ed.sign(utf8.encode(canonical), keyPair: keyPair);
  final signed = Map<String, Object?>.from(payload)
    ..['signature'] = base64Encode(sig.bytes);
  return const JsonEncoder.withIndent('  ').convert(signed);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P0 Forensic Fix — globalNodeUnavailable root causes & resilience', () {
    test(
      '1. Fresh install + immediate Global connect awaits in-flight startup fetch instead of throwing globalNodeUnavailable',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('azadi-p0-race-');
        addTearDown(() => tmpDir.delete(recursive: true));

        SharedPreferences.setMockInitialValues(<String, Object>{
          'vpn.routeMode': 'global_reality',
        });
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
        final now = DateTime.utc(2026, 12, 16, 11);
        final signedJson = await _signV2(_buildLiveLikeV2Payload(), kp);

        final gate = Completer<void>();
        final client = _StubHttpClient((req) async {
          if (req.url.host == 'api.azadivpn.me') {
            await gate.future;
            return _jsonUtf8Response(signedJson);
          }
          return http.Response('blocked', 503);
        });

        late _RoutingCheckingAdapter adapter;
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            ed25519ConfigVerifierProvider.overrideWithValue(
              Ed25519ConfigVerifier(
                primaryPublicKeyBase64: pubB64,
                backupPublicKeyBase64: pubB64,
              ),
            ),
            remoteConfigHttpClientProvider.overrideWithValue(client),
            lastValidConfigStoreProvider.overrideWithValue(
              LastValidConfigStore(overrideDirectory: tmpDir),
            ),
            remoteConfigClockProvider.overrideWithValue(() => now),
            vpnEngineAdapterProvider.overrideWith((ref) {
              adapter = _RoutingCheckingAdapter(
                readSettings: () => ref.read(settingsProvider),
                readRemoteConfig: () => ref.read(remoteConfigProvider).config,
                readRemoteConfigDiagnostic: () =>
                    ref.read(remoteConfigProvider).lastFetchDiagnostic,
                runFastProbe: false,
              );
              return adapter;
            }),
          ],
        );
        addTearDown(container.dispose);

        // Kick off provider bootstrap (in-flight fetch gated by `gate`),
        // then click Connect immediately while `remoteConfigProvider` is still
        // on bundled defaults!
        container.read(remoteConfigProvider);
        expect(
          container.read(remoteConfigProvider).config.globalSubset,
          isEmpty,
        );

        final tapFuture =
            container.read(vpnControllerProvider.notifier).handlePrimaryTap();
        // Yield briefly so connect() hits the in-flight await before release.
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(container.read(vpnControllerProvider).isConnecting, isTrue);
        expect(adapter.connectCalls, 0);

        gate.complete();
        await tapFuture;

        final vpnState = container.read(vpnControllerProvider);
        expect(vpnState.status, VpnConnectionStatus.connected);
        expect(vpnState.errorCode, VpnErrorCode.none);
        expect(adapter.connectCalls, 1);
        expect(adapter.resolvedGlobalNodeIds, <String>['eu-test-1']);
      },
    );

    test(
      '2. Recovers via immediate on-demand 4-channel fetch when startup fetch initially failed',
      () async {
        final tmpDir =
            await Directory.systemTemp.createTemp('azadi-p0-ondemand-');
        addTearDown(() => tmpDir.delete(recursive: true));

        SharedPreferences.setMockInitialValues(<String, Object>{
          'vpn.routeMode': 'global_reality',
        });
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
        final now = DateTime.utc(2026, 12, 16, 11);
        final signedJson = await _signV2(_buildLiveLikeV2Payload(), kp);

        var networkUp = false;
        final client = _StubHttpClient((req) async {
          if (networkUp && req.url.host == 'api.azadivpn.me') {
            return _jsonUtf8Response(signedJson);
          }
          return http.Response('offline', 503);
        });

        late _RoutingCheckingAdapter adapter;
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            ed25519ConfigVerifierProvider.overrideWithValue(
              Ed25519ConfigVerifier(
                primaryPublicKeyBase64: pubB64,
                backupPublicKeyBase64: pubB64,
              ),
            ),
            remoteConfigHttpClientProvider.overrideWithValue(client),
            lastValidConfigStoreProvider.overrideWithValue(
              LastValidConfigStore(overrideDirectory: tmpDir),
            ),
            remoteConfigClockProvider.overrideWithValue(() => now),
            v2ChannelTimeoutProvider
                .overrideWithValue(const Duration(milliseconds: 200)),
            vpnEngineAdapterProvider.overrideWith((ref) {
              adapter = _RoutingCheckingAdapter(
                readSettings: () => ref.read(settingsProvider),
                readRemoteConfig: () => ref.read(remoteConfigProvider).config,
                readRemoteConfigDiagnostic: () =>
                    ref.read(remoteConfigProvider).lastFetchDiagnostic,
                runFastProbe: false,
              );
              return adapter;
            }),
          ],
        );
        addTearDown(container.dispose);

        // Wait for initial bootstrap to fail cleanly while network is down.
        container.read(remoteConfigProvider);
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          final rc = container.read(remoteConfigProvider);
          if (!rc.isFetching && rc.lastAttemptedFetchFailed) break;
        }
        expect(
          container.read(remoteConfigProvider).source,
          RemoteConfigSource.bundledDefault,
        );
        expect(
          container.read(remoteConfigProvider).config.hasActiveGlobalNodes,
          isFalse,
        );

        // Network comes back; user clicks Connect on Global -> MUST run
        // on-demand fetch before issuing globalNodeUnavailable!
        networkUp = true;
        await container.read(vpnControllerProvider.notifier).handlePrimaryTap();

        expect(
          container.read(vpnControllerProvider).status,
          VpnConnectionStatus.connected,
        );
        expect(
          container.read(remoteConfigProvider).source,
          RemoteConfigSource.verifiedRemote,
        );
        expect(adapter.resolvedGlobalNodeIds, <String>['eu-test-1']);
      },
    );

    test(
      '3. Broken Windows System Proxy triggers DIRECT bypass fallback for Primary Broker & DoH TXT',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('azadi-p0-proxy-');
        addTearDown(() => tmpDir.delete(recursive: true));

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
        final now = DateTime.utc(2026, 12, 16, 11);
        final signedJson = await _signV2(_buildLiveLikeV2Payload(), kp);

        // Default client fails as if a stale Windows System Proxy is refusing connections.
        final brokenProxyClient = _StubHttpClient((_) async {
          throw const SocketException(
            'Connection refused by stale local proxy',
          );
        });
        final directClient = _StubHttpClient((req) async {
          if (req.url.host == 'api.azadivpn.me') {
            return _jsonUtf8Response(signedJson);
          }
          return http.Response('not found', 404);
        });

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            ed25519ConfigVerifierProvider.overrideWithValue(
              Ed25519ConfigVerifier(
                primaryPublicKeyBase64: pubB64,
                backupPublicKeyBase64: pubB64,
              ),
            ),
            remoteConfigHttpClientProvider.overrideWithValue(brokenProxyClient),
            remoteConfigDirectHttpClientProvider
                .overrideWithValue(directClient),
            lastValidConfigStoreProvider.overrideWithValue(
              LastValidConfigStore(overrideDirectory: tmpDir),
            ),
            remoteConfigClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        container.read(remoteConfigProvider);
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          final rc = container.read(remoteConfigProvider);
          if (!rc.isFetching && rc.source == RemoteConfigSource.verifiedRemote) {
            break;
          }
        }

        final rc = container.read(remoteConfigProvider);
        expect(rc.source, RemoteConfigSource.verifiedRemote);
        expect(rc.activeChannel, RemoteConfigChannel.primaryBroker);
        expect(rc.config.revision, 2026121302);
        expect(rc.config.globalSubset.single.id, 'eu-test-1');
        expect(brokenProxyClient.requestCount, greaterThan(0));
        expect(directClient.requestCount, greaterThan(0));

        // Verify diagnostic log records DIRECT retry cleanly without PII.
        final logs = container
            .read(inMemoryLogStoreProvider)
            .entries
            .map((e) => e.message)
            .join('\n');
        expect(logs, contains('DIRECT'));
        expect(logs, contains('rev=2026121302'));

        // Also verify DoH TXT discovery falls back to directFallbackClient.
        final exp = now.add(const Duration(hours: 24)).toIso8601String();
        const mirrorUrl = 'https://mirror.workers.dev/v2/config';
        final dohSig = await ed.sign(
          utf8.encode('azadi-doh-v2|$mirrorUrl|$exp'),
          keyPair: kp,
        );
        final txtRecord =
            'v=azadi2;url=$mirrorUrl;exp=$exp;sig=${base64Encode(dohSig.bytes)}';
        final dohDirectClient = _StubHttpClient((req) async {
          if (req.url.host == '1.1.1.1') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'Status': 0,
                'Answer': <Map<String, Object?>>[
                  <String, Object?>{'type': 16, 'data': '"$txtRecord"'},
                ],
              }),
              200,
              headers: const <String, String>{
                'content-type': 'application/dns-json',
              },
            );
          }
          return http.Response('err', 503);
        });
        final doh = DohTxtDiscoveryService(
          client: brokenProxyClient,
          directFallbackClient: dohDirectClient,
          verifier: Ed25519ConfigVerifier(
            primaryPublicKeyBase64: pubB64,
            backupPublicKeyBase64: pubB64,
          ),
          nowUtc: () => now,
        );
        final discovered = await doh.discoverVerifiedMirror();
        expect(discovered, isNotNull);
        expect(discovered!.mirrorUrl, mirrorUrl);

        // Verify production DIRECT factory constructs & closes cleanly.
        final prodDirect = RemoteConfigController.createDirectHttpClient();
        prodDirect.close();
      },
    );

    test(
      '4. Preserves local signed cache across two app runs and self-heals missing disk cache from SharedPreferences',
      () async {
        final tmpDir =
            await Directory.systemTemp.createTemp('azadi-p0-persist-');
        addTearDown(() => tmpDir.delete(recursive: true));

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
        final now = DateTime.utc(2026, 12, 16, 11);
        final signedJson = await _signV2(_buildLiveLikeV2Payload(), kp);

        final cacheStore = LastValidConfigStore(overrideDirectory: tmpDir);
        final verifier = Ed25519ConfigVerifier(
          primaryPublicKeyBase64: pubB64,
          backupPublicKeyBase64: pubB64,
        );

        // Run 1: Online fetch persists both `last_valid_config.json` and SharedPreferences.
        final onlineClient = _StubHttpClient((req) async {
          if (req.url.host == 'api.azadivpn.me') {
            return _jsonUtf8Response(signedJson);
          }
          return http.Response('err', 503);
        });
        final run1 = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            ed25519ConfigVerifierProvider.overrideWithValue(verifier),
            remoteConfigHttpClientProvider.overrideWithValue(onlineClient),
            lastValidConfigStoreProvider.overrideWithValue(cacheStore),
            remoteConfigClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(run1.dispose);

        run1.read(remoteConfigProvider);
        for (var i = 0; i < 40; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          final rc = run1.read(remoteConfigProvider);
          if (!rc.isFetching && rc.source == RemoteConfigSource.verifiedRemote) {
            break;
          }
        }
        final diskFile = (await cacheStore.resolveFile())!;
        expect(diskFile.existsSync(), isTrue);

        // Run 2: Complete offline restart still loads verified cache with `eu-test-1`.
        final offlineClient =
            _StubHttpClient((_) async => http.Response('blocked', 503));
        final run2 = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            ed25519ConfigVerifierProvider.overrideWithValue(verifier),
            remoteConfigHttpClientProvider.overrideWithValue(offlineClient),
            lastValidConfigStoreProvider.overrideWithValue(cacheStore),
            remoteConfigClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(run2.dispose);

        final readyConfig = await run2
            .read(remoteConfigProvider.notifier)
            .ensureConfigReadyForConnect(requireGlobalNodes: true);
        expect(readyConfig.revision, 2026121302);
        expect(readyConfig.globalSubset.single.id, 'eu-test-1');
        expect(
          run2.read(remoteConfigProvider).source,
          RemoteConfigSource.verifiedCache,
        );
        expect(diskFile.existsSync(), isTrue);

        // Run 3: Corrupt/delete `last_valid_config.json` -> SharedPreferences fallback
        // loads AND self-heals the disk cache file atomically!
        await diskFile.writeAsString('{corrupt-json', flush: true);
        final run3 = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            ed25519ConfigVerifierProvider.overrideWithValue(verifier),
            remoteConfigHttpClientProvider.overrideWithValue(offlineClient),
            lastValidConfigStoreProvider.overrideWithValue(cacheStore),
            remoteConfigClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(run3.dispose);

        final healedConfig = await run3
            .read(remoteConfigProvider.notifier)
            .ensureConfigReadyForConnect(requireGlobalNodes: true);
        expect(healedConfig.revision, 2026121302);
        expect(healedConfig.globalSubset.single.id, 'eu-test-1');
        final healedDiskText = await cacheStore.readRawJson();
        expect(healedDiskText, contains('"eu-test-1"'));
      },
    );

    test(
      '5. Single active Global node is NEVER dropped to globalNodeUnavailable when fast 1.5s TCP probe times out',
      () async {
        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final signedJson = await _signV2(_buildLiveLikeV2Payload(), kp);
        final parsed = RemoteConfigPayload.tryParse(
          jsonDecode(signedJson) as Map<String, Object?>,
        )!;
        expect(parsed.globalSubset.length, 1);
        expect(parsed.globalSubset.single.id, 'eu-test-1');

        // Simulate exact live incident: fast 1.5s TCP probe returns null (timeout/jitter).
        final selection = await GlobalNodeLoader.resolveGlobalCandidates(
          remoteConfig: parsed,
          runFastProbe: true,
          nodeProber: (_, _) async => null,
        );
        expect(selection.configuredCount, 1);
        expect(selection.activeCount, 1);
        expect(selection.allProbesFailedFallback, isTrue);
        expect(selection.orderedNodes.map((n) => n.id), <String>['eu-test-1']);

        // EffectiveRemoteRouting must NOT throw globalNodeUnavailable, and must log warning.
        final warnings = <String>[];
        final routing = EffectiveRemoteRouting.resolve(
          settings: const AppSettings(routeMode: AzadiRouteMode.globalReality),
          remoteConfig: parsed,
        );
        final plan = await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
          settings: const AppSettings(routeMode: AzadiRouteMode.globalReality),
          remoteConfig: parsed,
          routing: routing,
          runFastProbe: true,
          nodeProber: (_, _) async => null,
          onWarningLog: warnings.add,
        );
        expect(plan.priorityKeys, <String>['global_reality']);
        expect(plan.globalNodes.map((n) => n.id), <String>['eu-test-1']);
        expect(warnings.single, contains('unprobed fallback order'));

        // Contrast: when the ONLY node is explicitly draining (`weight == 0`),
        // globalNodeUnavailable MUST be thrown with an explicit draining reason.
        final drainedJson =
            await _signV2(_buildLiveLikeV2Payload(nodeWeight: 0), kp);
        final drainedConfig = RemoteConfigPayload.tryParse(
          jsonDecode(drainedJson) as Map<String, Object?>,
        )!;
        await expectLater(
          () => EffectiveRemoteRouting.resolveAdapterRoutingPlan(
            settings:
                const AppSettings(routeMode: AzadiRouteMode.globalReality),
            remoteConfig: drainedConfig,
            routing: EffectiveRemoteRouting.resolve(
              settings:
                  const AppSettings(routeMode: AzadiRouteMode.globalReality),
              remoteConfig: drainedConfig,
            ),
            runFastProbe: false,
          ),
          throwsA(
            isA<VpnOrchestrationAbortException>()
                .having((e) => e.errorCode, 'errorCode',
                    VpnErrorCode.globalNodeUnavailable)
                .having((e) => e.reason, 'reason', contains('draining')),
          ),
        );
      },
    );

    test(
      '6. Emits transparent Zero-PII diagnostic logs for signature mismatch, expiry, anti-rollback, and schema errors',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('azadi-p0-logs-');
        addTearDown(() => tmpDir.delete(recursive: true));

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
        final now = DateTime.utc(2026, 12, 16, 11);

        final rev10 = await _signV2(
          _buildLiveLikeV2Payload(revision: 2026121310),
          kp,
        );
        final tampered = rev10.replaceFirst('eu-test-1', 'evil-node');
        final expired = await _signV2(
          _buildLiveLikeV2Payload(
            revision: 2026121311,
            issuedAt: now.subtract(const Duration(hours: 48)),
            expiresAt: now.subtract(const Duration(hours: 2)),
          ),
          kp,
        );
        final rollback = await _signV2(
          _buildLiveLikeV2Payload(revision: 2026121309),
          kp,
        );

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            ed25519ConfigVerifierProvider.overrideWithValue(
              Ed25519ConfigVerifier(
                primaryPublicKeyBase64: pubB64,
                backupPublicKeyBase64: pubB64,
              ),
            ),
            remoteConfigHttpClientProvider.overrideWithValue(
              _StubHttpClient((_) async => http.Response('err', 503)),
            ),
            lastValidConfigStoreProvider.overrideWithValue(
              LastValidConfigStore(overrideDirectory: tmpDir),
            ),
            remoteConfigClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(remoteConfigProvider.notifier);
        expect(await notifier.verifyAndApplyRaw(configJson: rev10), isTrue);
        expect(await notifier.verifyAndApplyRaw(configJson: tampered), isFalse);
        expect(await notifier.verifyAndApplyRaw(configJson: expired), isFalse);
        expect(await notifier.verifyAndApplyRaw(configJson: rollback), isFalse);

        final logLines = container
            .read(inMemoryLogStoreProvider)
            .entries
            .where((e) => e.module == 'config')
            .map((e) => e.message)
            .join('\n');

        expect(logLines, contains('ed25519_signature_mismatch'));
        expect(logLines, contains('payload_expired'));
        expect(logLines, contains('anti_rollback_rejected'));
        // Zero-PII check: no raw node IP or secret leaked into diagnostic logs.
        expect(logLines, isNot(contains('203.0.113.42')));
        expect(logLines, isNot(contains('6aa4c7ea-dac2-40ef-8780-abb05f978173')));
      },
    );

    test(
      '7. Smart Connect also awaits in-flight startup fetch so global_subset is available in cascade',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('azadi-p0-smart-');
        addTearDown(() => tmpDir.delete(recursive: true));

        SharedPreferences.setMockInitialValues(<String, Object>{
          'vpn.routeMode': 'smart_connect',
        });
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);

        final ed = Ed25519();
        final kp = await ed.newKeyPair();
        final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
        final now = DateTime.utc(2026, 12, 16, 11);
        final signedJson = await _signV2(_buildLiveLikeV2Payload(), kp);

        final gate = Completer<void>();
        final client = _StubHttpClient((req) async {
          if (req.url.host == 'api.azadivpn.me') {
            await gate.future;
            return _jsonUtf8Response(signedJson);
          }
          return http.Response('blocked', 503);
        });

        late _RoutingCheckingAdapter adapter;
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            ed25519ConfigVerifierProvider.overrideWithValue(
              Ed25519ConfigVerifier(
                primaryPublicKeyBase64: pubB64,
                backupPublicKeyBase64: pubB64,
              ),
            ),
            remoteConfigHttpClientProvider.overrideWithValue(client),
            lastValidConfigStoreProvider.overrideWithValue(
              LastValidConfigStore(overrideDirectory: tmpDir),
            ),
            remoteConfigClockProvider.overrideWithValue(() => now),
            vpnEngineAdapterProvider.overrideWith((ref) {
              adapter = _RoutingCheckingAdapter(
                readSettings: () => ref.read(settingsProvider),
                readRemoteConfig: () => ref.read(remoteConfigProvider).config,
                readRemoteConfigDiagnostic: () =>
                    ref.read(remoteConfigProvider).lastFetchDiagnostic,
                runFastProbe: false,
              );
              return adapter;
            }),
          ],
        );
        addTearDown(container.dispose);

        container.read(remoteConfigProvider);
        final tapFuture =
            container.read(vpnControllerProvider.notifier).handlePrimaryTap();
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(adapter.connectCalls, 0);

        gate.complete();
        await tapFuture;

        expect(
          container.read(vpnControllerProvider).status,
          VpnConnectionStatus.connected,
        );
        expect(adapter.resolvedGlobalNodeIds, <String>['eu-test-1']);
      },
    );
  });
}
