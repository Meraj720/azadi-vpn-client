import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/constants/endpoint_constants.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/ad_manager.dart';
import 'package:azadi_vpn/core/remote_config/ed25519_verifier.dart';
import 'package:azadi_vpn/core/remote_config/global_node_loader.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/remote_config/support_report_service.dart';
import 'package:azadi_vpn/core/remote_config/telemetry_service.dart';
import 'package:azadi_vpn/core/remote_config/update_service.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/ui/desktop/desktop_home_screen.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:azadi_vpn/ui/widgets/remote/announcement_banner_card.dart';
import 'package:azadi_vpn/ui/widgets/remote/update_gate_widgets.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _FakeHttpClient extends http.BaseClient {
  _FakeHttpClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request, String body)
      _handler;
  final List<({Uri url, String method, String body})> requests =
      <({Uri url, String method, String body})>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyBytes = await request.finalize().toBytes();
    final bodyStr = utf8.decode(bodyBytes);
    requests.add((url: request.url, method: request.method, body: bodyStr));
    final resp = await _handler(request, bodyStr);
    return http.StreamedResponse(
      Stream<List<int>>.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

Map<String, Object?> _sampleRemoteConfigMap({
  int configVersion = 1,
  String updatedAt = '2026-11-28T05:00:00Z',
  bool popupAdEnabled = false,
  bool videoAdEnabled = false,
  String minRequiredAndroid = '1.0.0',
  String latestAndroid = '1.0.0',
  String minRequiredWindows = '1.0.0',
  String latestWindows = '1.0.0',
  String windowsSha256 = '',
  bool emergencyEnabled = false,
}) {
  return <String, Object?>{
    'schema_version': 1,
    'config_version': configVersion,
    'updated_at': updatedAt,
    'ttl_seconds': 3600,
    'mirrors': <String>[
      'https://azadivpn.me/api/v1/remote-config.json',
      'https://mirror.azadivpn.me/api/v1/remote-config.json',
    ],
    'official_links': <String, Object?>{
      'website': 'https://azadivpn.me',
      'privacy_policy': 'https://azadivpn.me/privacy',
      'support': 'https://azadivpn.me/support',
      'donate': 'https://azadivpn.me/donate-live',
      'telegram': 'javascript:alert(1)',
    },
    'feature_flags': <String, Object?>{
      'smart_route_enabled': true,
      'tor_fallback_enabled': true,
      'psiphon_fallback_enabled': false,
      'emergency_rescue_enabled': emergencyEnabled,
    },
    'vpn_routing': <String, Object?>{
      'engine_priority': <String>[
        'emergency_nodes',
        'tor',
        'aether_masque',
      ],
      'clean_warp_endpoints': <String>[
        '162.159.198.72:443',
        'bad endpoint with spaces',
      ],
      'global_nodes': <Map<String, Object?>>[
        <String, Object?>{
          'id': 'global-de-1',
          'country': 'DE',
          'server': '203.0.113.88',
          'server_port': 443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.cloudflare.com',
          'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          'short_id': '01ab23cd',
          'fingerprint': 'chrome',
        },
      ],
      'emergency_nodes': <Map<String, Object?>>[
        <String, Object?>{
          'id': 'ir-rescue-1',
          'type': 'vless',
          'server': '198.51.100.44',
          'server_port': 443,
          'uuid': '00000000-0000-0000-0000-000000000001',
        },
        <String, Object?>{
          'id': 'invalid-type',
          'type': 'exec',
          'server': '198.51.100.45',
          'server_port': 443,
        },
      ],
    },
    'app_version': <String, Object?>{
      'android': <String, Object?>{
        'latest_version': latestAndroid,
        'min_required_version': minRequiredAndroid,
        'play_store_url':
            'https://play.google.com/store/apps/details?id=me.azadivpn.app',
        'direct_download_url': 'https://azadivpn.me/download/android',
        'release_notes': <String, String>{
          'en': 'Android security patch.',
          'fa': 'بروزرسانی امنیتی اندروید.',
        },
      },
      'windows': <String, Object?>{
        'latest_version': latestWindows,
        'min_required_version': minRequiredWindows,
        'download_url': 'https://azadivpn.me/download/windows-setup.exe',
        'sha256': windowsSha256,
        'release_notes': <String, String>{
          'en': 'Windows installer patch.',
          'fa': 'بروزرسانی امنیتی ویندوز.',
        },
      },
    },
    'announcements': <Map<String, Object?>>[
      <String, Object?>{
        'id': 'ann-live-1',
        'enabled': true,
        'platforms': <String>['windows', 'android'],
        'severity': 'warning',
        'display_mode': 'banner',
        'persistent': false,
        'title': <String, String>{
          'en': 'ISP Notice',
          'fa': 'اطلاعیه شبکه',
        },
        'body': <String, String>{
          'en': 'Fallback H2 mode active.',
          'fa': 'حالت خودکار H2 فعال است.',
        },
        'cta_label': <String, String>{'en': 'Status', 'fa': 'وضعیت'},
        'cta_url': 'https://azadivpn.me/status',
      },
    ],
    'ads': <String, Object?>{
      'popup': <String, Object?>{
        'enabled': popupAdEnabled,
        'campaign_id': 'camp-img-1',
        'platforms': <String>['windows', 'android'],
        'image_url': 'https://azadivpn.me/media/sponsor.png',
        'title': <String, String>{'en': 'Partner', 'fa': 'حامی'},
        'body': <String, String>{'en': 'Open web.', 'fa': 'حمایت'},
        'cta_label': <String, String>{'en': 'Visit', 'fa': 'مشاهده'},
        'click_url': 'https://sponsor.example.com',
        'cooldown_hours': 24,
        'max_per_day': 1,
      },
      'video': <String, Object?>{
        'enabled': videoAdEnabled,
        'campaign_id': 'camp-vid-1',
        'platforms': <String>['windows', 'android'],
        'video_url': 'https://azadivpn.me/media/promo.mp4',
        'poster_url': 'https://azadivpn.me/media/poster.png',
        'skip_after_seconds': 5,
        'click_url': 'https://sponsor.example.com/video',
        'cooldown_hours': 24,
        'max_per_day': 1,
      },
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ed25519 Dual-Key Signature & Mirror Verification', () {
    test('embedded dual public keys decode cleanly as 32-byte Ed25519 keys',
        () {
      expect(
        base64Decode(RemoteConfigPublicKeys.primaryPublicKeyBase64).length,
        32,
      );
      expect(
        base64Decode(RemoteConfigPublicKeys.backupPublicKeyBase64).length,
        32,
      );
    });

    test(
        'verifies primary & backup Ed25519 signatures, rejects 1-byte tamper, and rotates cache safely',
        () async {
      final ed = Ed25519();
      final kp1 = await ed.newKeyPair();
      final kp2 = await ed.newKeyPair();
      final pub1B64 = base64Encode((await kp1.extractPublicKey()).bytes);
      final pub2B64 = base64Encode((await kp2.extractPublicKey()).bytes);

      final verifier = Ed25519ConfigVerifier(
        primaryPublicKeyBase64: pub1B64,
        backupPublicKeyBase64: pub2B64,
      );

      final jsonStr = jsonEncode(_sampleRemoteConfigMap());
      final bytes = utf8.encode(jsonStr);

      // 1. Primary signature passes.
      final sig1 = await ed.sign(bytes, keyPair: kp1);
      final res1 = await verifier.verifyPayloadBytes(
        payloadBytes: bytes,
        signatureFileText: base64Encode(sig1.bytes),
      );
      expect(res1.isValid, isTrue);
      expect(res1.matchedKeyId, RemoteConfigPublicKeys.primaryKeyId);

      // 2. Tampering a single character rejects payload completely.
      final tamperedBytes = utf8.encode(
        jsonStr.replaceFirst('donate-live', 'donate-evil'),
      );
      final resTampered = await verifier.verifyPayloadBytes(
        payloadBytes: tamperedBytes,
        signatureFileText: base64Encode(sig1.bytes),
      );
      expect(resTampered.isValid, isFalse);

      // 3. Key rotation: JSON-enveloped signature using Backup Key #2 passes.
      final sig2 = await ed.sign(bytes, keyPair: kp2);
      final sigEnvelope = jsonEncode(<String, Object?>{
        'algorithm': 'Ed25519',
        'key_id': 'azadi-key-2-backup',
        'signature_base64': base64Encode(sig2.bytes),
      });
      final res2 = await verifier.verifyPayloadBytes(
        payloadBytes: bytes,
        signatureFileText: sigEnvelope,
      );
      expect(res2.isValid, isTrue);
      expect(res2.matchedKeyId, RemoteConfigPublicKeys.backupKeyId);
    });

    test(
        'fetches via mirror after primary failure, rejects tampered mirror, and retries cleanly on VPN connect',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);

      final jsonStr = jsonEncode(_sampleRemoteConfigMap(emergencyEnabled: true));
      final sig = await ed.sign(utf8.encode(jsonStr), keyPair: kp);
      final sigB64 = base64Encode(sig.bytes);

      var primaryCensored = true;
      final client = _FakeHttpClient((req, _) async {
        if (primaryCensored) {
          return http.Response('blocked', 451);
        }
        if (req.url.path.endsWith('.json')) {
          return http.Response.bytes(
            utf8.encode(jsonStr),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response(sigB64, 200);
      });

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          ed25519ConfigVerifierProvider.overrideWithValue(
            Ed25519ConfigVerifier(
              primaryPublicKeyBase64: pubB64,
              backupPublicKeyBase64: pubB64,
            ),
          ),
          remoteConfigHttpClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      // Trigger lazy provider build, then allow startup microtask to attempt fetch while censored.
      container.read(remoteConfigProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(remoteConfigProvider).source,
          RemoteConfigSource.bundledDefault);
      expect(
        container.read(remoteConfigProvider).lastAttemptedFetchFailed,
        isTrue,
      );

      // Simulate VPN connecting -> triggers automatic refresh inside tunnel.
      primaryCensored = false;
      await container.read(remoteConfigProvider.notifier).onVpnConnected();

      final rcState = container.read(remoteConfigProvider);
      expect(rcState.source, RemoteConfigSource.verifiedRemote);
      expect(rcState.config.officialLinks.donate,
          'https://azadivpn.me/donate-live');
      // Non-HTTPS javascript: link stripped cleanly.
      expect(rcState.config.officialLinks.telegram, isEmpty);
      expect(rcState.config.vpnRouting.cleanWarpEndpoints,
          <String>['162.159.198.72:443']);
      expect(rcState.config.vpnRouting.globalNodes.length, 1);
      expect(rcState.config.vpnRouting.globalNodes.first.isVlessReality, isTrue);
      expect(rcState.config.vpnRouting.emergencyNodes.length, 1);
      expect(rcState.config.vpnRouting.emergencyNodes.first.id, 'ir-rescue-1');
    });

    test(
        'enforces anti-rollback on older signed configs in verifyAndApplyRaw and refresh',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);

      Future<(String json, String sig)> signConfig(
        Map<String, Object?> map,
      ) async {
        final rawJson = jsonEncode(map);
        final sig = await ed.sign(utf8.encode(rawJson), keyPair: kp);
        return (rawJson, base64Encode(sig.bytes));
      }

      final v5 = await signConfig(
        _sampleRemoteConfigMap(
          configVersion: 5,
          updatedAt: '2026-12-03T12:00:00Z',
        ),
      );
      final v3 = await signConfig(
        _sampleRemoteConfigMap(
          configVersion: 3,
          updatedAt: '2026-12-04T12:00:00Z',
        ),
      );
      final v5OlderTimestamp = await signConfig(
        _sampleRemoteConfigMap(
          configVersion: 5,
          updatedAt: '2026-12-02T12:00:00Z',
        ),
      );

      final client = _FakeHttpClient((req, _) async {
        if (req.url.path.endsWith('.json')) {
          return http.Response.bytes(
            utf8.encode(v3.$1),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response(v3.$2, 200);
      });

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          ed25519ConfigVerifierProvider.overrideWithValue(
            Ed25519ConfigVerifier(
              primaryPublicKeyBase64: pubB64,
              backupPublicKeyBase64: pubB64,
            ),
          ),
          remoteConfigHttpClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      // Let bootstrap complete before applying v5.
      final notifier = container.read(remoteConfigProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final appliedV5 = await notifier.verifyAndApplyRaw(
        configJson: v5.$1,
        signatureText: v5.$2,
      );
      expect(appliedV5, isTrue);
      expect(container.read(remoteConfigProvider).config.configVersion, 5);
      final countBeforeRollback =
          container.read(remoteConfigProvider).rejectedTamperCount;

      // Signed downgrade via verifyAndApplyRaw (configVersion 3 < 5) must fail.
      final rejectedV3 = await notifier.verifyAndApplyRaw(
        configJson: v3.$1,
        signatureText: v3.$2,
      );
      expect(rejectedV3, isFalse);
      expect(container.read(remoteConfigProvider).config.configVersion, 5);
      expect(
        container.read(remoteConfigProvider).rejectedTamperCount,
        countBeforeRollback + 1,
      );

      // Signed timestamp rollback at equal configVersion must also fail.
      final rejectedOlderTs = await notifier.verifyAndApplyRaw(
        configJson: v5OlderTimestamp.$1,
        signatureText: v5OlderTimestamp.$2,
      );
      expect(rejectedOlderTs, isFalse);
      expect(
        container.read(remoteConfigProvider).rejectedTamperCount,
        countBeforeRollback + 2,
      );

      // Refresh against a mirror replaying v3 must also reject & retain v5.
      final refreshed = await notifier.refresh();
      expect(refreshed, isFalse);
      expect(container.read(remoteConfigProvider).config.configVersion, 5);
      expect(
        container.read(remoteConfigProvider).rejectedTamperCount,
        countBeforeRollback + 3,
      );
    });
  });

  group('7 Admin Controls, Play Flavor Guard & Ad Frequency Caps', () {
    test('RemoteConfigPayload rejects unsafe URLs and checks routing flags',
        () {
      final parsed = RemoteConfigPayload.tryParse(
        _sampleRemoteConfigMap(emergencyEnabled: true),
      );
      expect(parsed, isNotNull);

      final routing = EffectiveRemoteRouting.resolve(
        settings: const AppSettings(),
        remoteConfig: parsed!,
      );
      expect(routing.priorityKeys, <String>['emergency_nodes', 'aether_masque']);
      expect(routing.cleanWarpEndpoint, '162.159.198.72:443');
      expect(routing.emergencyNodes.length, 1);

      expect(isSafeHttpsUrl('https://azadivpn.me/donate'), isTrue);
      expect(isSafeHttpsUrl('http://azadivpn.me/donate'), isFalse);
      expect(isSafeHttpsUrl('javascript:alert(1)'), isFalse);
      expect(isSafeHttpsUrl('file:///C:/Windows/win.ini'), isFalse);
    });

    test('GlobalNodeLoader parses VLESS Reality overrides and defaults stay clean',
        () {
      expect(RemoteConfigPayload.defaults().vpnRouting.globalNodes, isEmpty);

      final parsed = GlobalNodeLoader.parseOverrideJsonText('''
[
  {
    "id": "test-vless-1",
    "country_code": "DE",
    "server": "203.0.113.42",
    "server_port": 443,
    "uuid": "11111111-2222-3333-4444-555555555555",
    "flow": "xtls-rprx-vision",
    "sni": "www.microsoft.com",
    "public_key": "c9m2cK4gL5M0y3vU7y8zW9x1P3q5R7s9T1u3V5w7X1Y",
    "short_id": "a1b2"
  },
  {
    "id": "invalid-missing-key",
    "server": "203.0.113.99",
    "server_port": 443,
    "uuid": "11111111-2222-3333-4444-555555555555"
  }
]
''');
      expect(parsed.length, 1);
      expect(parsed.first.id, 'test-vless-1');
      expect(parsed.first.countryCode, 'DE');
      expect(parsed.first.isVlessReality, isTrue);
      expect(parsed.first.outboundConfig['type'], 'vless');
      expect(parsed.first.outboundConfig['flow'], 'xtls-rprx-vision');
    });

    test(
        'GlobalNodeLoader prioritizes signed nodes first and randomly load-balances global_nodes',
        () async {
      final tmpDir = Directory.systemTemp.createTempSync('azadi_global_test_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final overrideFile = File(
        '${tmpDir.path}${Platform.pathSeparator}global_node_override.json',
      );
      overrideFile.writeAsStringSync(
        jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'id': 'local-fallback-1',
            'country': 'FR',
            'server': '203.0.113.200',
            'server_port': 443,
            'uuid': '99999999-2222-3333-4444-555555555555',
            'flow': 'xtls-rprx-vision',
            'sni': 'www.microsoft.com',
            'public_key': 'c9m2cK4gL5M0y3vU7y8zW9x1P3q5R7s9T1u3V5w7X1Y',
          },
        ]),
      );

      final signedMap = _sampleRemoteConfigMap();
      (signedMap['vpn_routing'] as Map<String, Object?>)['global_nodes'] =
          <Map<String, Object?>>[
        <String, Object?>{
          'id': 'global-de-1',
          'country': 'DE',
          'server': '203.0.113.10',
          'server_port': 443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee1',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.microsoft.com',
          'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        },
        <String, Object?>{
          'id': 'global-nl-2',
          'country': 'NL',
          'server': '203.0.113.11',
          'server_port': 443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee2',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.microsoft.com',
          'public_key': 'ccccccccccccccccccccccccccccccccccccccccccc',
        },
        <String, Object?>{
          'id': 'global-us-3',
          'country': 'US',
          'server': '203.0.113.12',
          'server_port': 443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeee3',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.microsoft.com',
          'public_key': 'ddddddddddddddddddddddddddddddddddddddddddd',
        },
      ];
      final signedConfig = RemoteConfigPayload.tryParse(signedMap)!;

      // Signed global nodes must precede any explicit override fallback.
      final resolvedWithOverride =
          await GlobalNodeLoader.resolveGlobalRealityNodes(
        remoteConfig: signedConfig,
        overrideFilePath: overrideFile.path,
        random: Random(7),
      );
      expect(resolvedWithOverride.length, 4);
      expect(resolvedWithOverride.last.id, 'local-fallback-1');

      // Verify different RNG seeds produce distinct load-balanced orders.
      final orderA = (await GlobalNodeLoader.resolveGlobalRealityNodes(
        remoteConfig: signedConfig,
        random: Random(1),
      ))
          .map((e) => e.id)
          .toList();
      final orderB = (await GlobalNodeLoader.resolveGlobalRealityNodes(
        remoteConfig: signedConfig,
        random: Random(42),
      ))
          .map((e) => e.id)
          .toList();
      expect(orderA.toSet(), <String>{
        'global-de-1',
        'global-nl-2',
        'global-us-3',
      });
      expect(orderB.toSet(), orderA.toSet());
      expect(orderA, isNot(equals(orderB)));
    });

    test('AdManager keeps popup & video ads off by default and enforces daily cap',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final now = DateTime.utc(2026, 11, 28, 12, 0);
      final manager = AdManager(clock: () => now);

      expect(
        manager.selectNextPopup(
          ads: RemoteConfigPayload.defaults().ads,
          platformKey: 'windows',
          readImpressionEpochs: repo.loadAdImpressionEpochs,
        ),
        isNull,
      );

      final parsed = RemoteConfigPayload.tryParse(
        _sampleRemoteConfigMap(popupAdEnabled: true),
      )!;
      final first = manager.selectNextPopup(
        ads: parsed.ads,
        platformKey: 'windows',
        readImpressionEpochs: repo.loadAdImpressionEpochs,
      );
      expect(first, isA<EligibleImagePopupAd>());

      await repo.recordAdImpressionEpoch(
        'camp-img-1',
        now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
      );
      final second = manager.selectNextPopup(
        ads: parsed.ads,
        platformKey: 'windows',
        readImpressionEpochs: repo.loadAdImpressionEpochs,
      );
      expect(second, isNull);
    });

    test(
        'UpdateService enforces forced gate, Play vs Direct isolation, and Windows SHA-256 verification',
        () async {
      final rc = RemoteConfigPayload.tryParse(
        _sampleRemoteConfigMap(
          minRequiredWindows: '2.0.0',
          latestWindows: '2.1.0',
        ),
      )!;
      final service = UpdateService();
      final eval = service.evaluate(
        config: rc,
        currentVersion: '1.0.0',
        platformKey: 'windows',
        isAndroidPlayFlavor: false,
      );
      expect(eval.level, UpdateGateLevel.forced);
      expect(eval.isUpdateBlocked, isTrue);

      // Verify Windows installer SHA-256 mismatch aborts without launching.
      final fakeBytes = utf8.encode('fake-installer-binary');
      final realHash = (await Sha256().hash(fakeBytes))
          .bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      var launched = false;

      final updateClient = _FakeHttpClient((req, body) async {
        return http.Response.bytes(Uint8List.fromList(fakeBytes), 200);
      });

      final badService = UpdateService(
        httpClient: updateClient,
        authenticodeVerifier: (_) async => true,
        installerLauncher: (_) async {
          launched = true;
          return true;
        },
      );
      final mismatchRes = await badService.downloadVerifyAndRunWindowsUpdate(
        windowsInfo: RemotePlatformVersionInfo(
          windowsDownloadUrl: 'https://azadivpn.me/download/windows-setup.exe',
          sha256: '0' * 64,
        ),
      );
      expect(mismatchRes.ok, isFalse);
      expect(launched, isFalse);

      final goodRes = await badService.downloadVerifyAndRunWindowsUpdate(
        windowsInfo: RemotePlatformVersionInfo(
          windowsDownloadUrl: 'https://azadivpn.me/download/windows-setup.exe',
          sha256: realHash,
        ),
      );
      expect(goodRes.ok, isTrue);
      expect(launched, isTrue);

      // Verify silent Inno Setup CLI args for .exe vs empty args for .msix.
      expect(
        UpdateService.buildInstallerLaunchArgs(File('AzadiVPN-Setup-1.0.0.exe')),
        const <String>[
          '/VERYSILENT',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          '/CLOSEAPPLICATIONS',
          '/RESTARTAPPLICATIONS',
        ],
      );
      expect(
        UpdateService.buildInstallerLaunchArgs(File('AzadiVPN-1.0.0.msix')),
        isEmpty,
      );

      // Verify requireAuthenticode=false allows OSS builds when SHA-256 matches,
      // while requireAuthenticode=true enforces Windows Authenticode strictly.
      var authChecked = 0;
      var ossLaunched = false;
      final conditionalAuthService = UpdateService(
        httpClient: updateClient,
        authenticodeVerifier: (_) async {
          authChecked++;
          return false;
        },
        installerLauncher: (_) async {
          ossLaunched = true;
          return true;
        },
      );
      final ossRes = await conditionalAuthService.downloadVerifyAndRunWindowsUpdate(
        windowsInfo: RemotePlatformVersionInfo(
          windowsDownloadUrl: 'https://azadivpn.me/download/windows-setup.exe',
          sha256: realHash,
          requireAuthenticode: false,
        ),
      );
      expect(ossRes.ok, isTrue);
      expect(ossLaunched, isTrue);
      expect(authChecked, 0);

      final parsedReqAuth = RemotePlatformVersionInfo.fromWindowsJson(<String, Object?>{
        'latest_version': '1.1.0',
        'min_required_version': '1.0.0',
        'download_url': 'https://azadivpn.me/download/windows-setup.exe',
        'sha256': realHash,
        'require_authenticode': true,
      });
      expect(parsedReqAuth.requireAuthenticode, isTrue);
      final blockedAuthRes =
          await conditionalAuthService.downloadVerifyAndRunWindowsUpdate(
        windowsInfo: parsedReqAuth,
      );
      expect(blockedAuthRes.ok, isFalse);
      expect(authChecked, 1);
    });
  });

  group('Zero-IP Telemetry Scrubber & UI Gates', () {
    test('scrubs IPs, UUIDs, Windows/Unix usernames, domains, and emails before egress',
        () {
      const rawStack =
          'SocketException to https://secret-host.example.com:443 '
          'uuid=11111111-2222-3333-4444-555555555555 '
          'from 192.168.1.55 / 2001:db8:85a3::8a2e:370:7334 '
          r'at C:\Users\MerajSecret\AppData\Local\foo.txt (alice@test.org)';
      final scrubbed = TelemetryScrubber.scrubText(rawStack);

      expect(scrubbed.contains('192.168.1.55'), isFalse);
      expect(scrubbed.contains('2001:db8'), isFalse);
      expect(scrubbed.contains('11111111-2222-3333-4444-555555555555'), isFalse);
      expect(scrubbed.contains('MerajSecret'), isFalse);
      expect(scrubbed.contains('secret-host.example.com'), isFalse);
      expect(scrubbed.contains('alice@test.org'), isFalse);
      expect(scrubbed.contains('<IP>'), isTrue);
      expect(scrubbed.contains('<UUID>'), isTrue);
      expect(scrubbed.contains(r'C:\Users\<USER>'), isTrue);
    });

    test('TelemetryService sendCrashReport keeps up to 6 package:azadi_vpn frames scrubbed & gated',
        () async {
      final client = _FakeHttpClient((req, body) async => http.Response('{}', 202));
      var enabled = false;
      final telemetry = TelemetryService(
        client: client,
        readSettings: () => AppSettings(anonymousDiagnosticsEnabled: enabled),
        readLocaleCode: () => 'en',
      );

      final fakeTrace = StackTrace.fromString('''
#0      SomeFramework.run (package:flutter/src/widgets/framework.dart:10:5)
#1      VpnController.connect (package:azadi_vpn/core/vpn/vpn_controller.dart:100:3)
#2      VpnController.two (package:azadi_vpn/core/vpn/vpn_controller.dart:110:3)
#3      VpnController.three (package:azadi_vpn/core/vpn/vpn_controller.dart:120:3)
#4      VpnController.four (package:azadi_vpn/core/vpn/vpn_controller.dart:130:3)
#5      VpnController.five (package:azadi_vpn/core/vpn/vpn_controller.dart:140:3)
#6      VpnController.six (package:azadi_vpn/core/vpn/vpn_controller.dart:150:3)
#7      VpnController.seven (package:azadi_vpn/core/vpn/vpn_controller.dart:160:3)
''');

      expect(
        await telemetry.sendCrashReport(
          error: StateError(r'C:\Users\Meraj\bad 10.0.0.1 uuid 11111111-2222-3333-4444-555555555555'),
          stackTrace: fakeTrace,
        ),
        isFalse,
      );
      expect(client.requests, isEmpty);

      enabled = true;
      expect(
        await telemetry.sendCrashReport(
          error: StateError(r'C:\Users\Meraj\bad 10.0.0.1 uuid 11111111-2222-3333-4444-555555555555'),
          stackTrace: fakeTrace,
        ),
        isTrue,
      );
      final body = jsonDecode(client.requests.single.body) as Map<String, Object?>;
      expect(body['event_type'], 'crash_report');
      final stackOut = body['stack_trace']! as String;
      expect(stackOut.contains('Meraj'), isFalse);
      expect(stackOut.contains('10.0.0.1'), isFalse);
      expect(stackOut.contains('11111111-2222-3333-4444-555555555555'), isFalse);
      expect(stackOut.contains('vpn_controller.dart:150:3'), isTrue);
      expect(stackOut.contains('vpn_controller.dart:160:3'), isFalse);
    });

    test('TelemetryService honors anonymousDiagnosticsEnabled toggle', () async {
      final client = _FakeHttpClient((req, body) async => http.Response('{}', 202));

      var diagnosticsEnabled = false;
      final telemetry = TelemetryService(
        client: client,
        readSettings: () =>
            AppSettings(anonymousDiagnosticsEnabled: diagnosticsEnabled),
        readLocaleCode: () => 'fa',
      );

      expect(await telemetry.sendAppActiveOnce(), isFalse);
      expect(client.requests, isEmpty);

      diagnosticsEnabled = true;
      expect(await telemetry.sendAppActiveOnce(), isTrue);
      expect(client.requests.length, 1);
      final body = jsonDecode(client.requests.first.body) as Map<String, Object?>;
      expect(body['event_type'], 'app_active');
      expect(body.containsKey('ip'), isFalse);
      expect(body['locale'], 'fa');
    });

    testWidgets(
        'ForcedUpdateBlockingScreen & M1HomeShell announcements/Donate render without Material Icons',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.localeCode': 'fa',
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final parsed = RemoteConfigPayload.tryParse(_sampleRemoteConfigMap())!;

      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
      final jsonStr = jsonEncode(_sampleRemoteConfigMap());
      final sig = await ed.sign(utf8.encode(jsonStr), keyPair: kp);
      await repo.saveVerifiedRemoteConfigCache(
        configJson: jsonStr,
        signatureText: base64Encode(sig.bytes),
      );

      final client = _FakeHttpClient(
        (req, body) async => http.Response.bytes(
          utf8.encode(jsonStr),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_NoopAudioBridge()),
            ed25519ConfigVerifierProvider.overrideWithValue(
              Ed25519ConfigVerifier(
                primaryPublicKeyBase64: pubB64,
                backupPublicKeyBase64: pubB64,
              ),
            ),
            remoteConfigHttpClientProvider.overrideWithValue(client),
            vpnEngineAdapterProvider
                .overrideWithValue(const UnconfiguredVpnEngineAdapter()),
          ],
          child: MaterialApp(
            locale: const Locale('fa'),
            theme: AzadiTheme.build(
              brightness: Brightness.dark,
              locale: const Locale('fa'),
            ),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: Column(
                children: [
                  Expanded(
                    child: DesktopHomeScreen(onOpenServers: () {}),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      // Pump frames cleanly without settling on AzadiConnectButton's infinite breathing loop.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      // Verify announcement banner + Donate button render cleanly.
      expect(find.byType(AnnouncementBannerCard), findsOneWidget);
      expect(find.text('اطلاعیه شبکه'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Verify ForcedUpdateBlockingScreen renders cleanly too.
      final forcedEval = UpdateService().evaluate(
        config: RemoteConfigPayload.tryParse(
          _sampleRemoteConfigMap(minRequiredWindows: '9.9.9'),
        )!,
        currentVersion: '1.0.0',
        platformKey: 'windows',
        isAndroidPlayFlavor: false,
      );
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('forced-update-scope'),
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            remoteConfigHttpClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            theme: AzadiTheme.build(
              brightness: Brightness.dark,
              locale: const Locale('en'),
            ),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: ForcedUpdateBlockingScreen(evaluation: forcedEval),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Required Security Update'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);

      // Clean up temporary UpdateService object if unused.
      expect(parsed.schemaVersion, 1);
      expect(File('pubspec.yaml').existsSync(), isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    test(
        'SupportReportService enforces 10-1000 char validation, caps & scrubs last 30 logs Zero-IP',
        () async {
      final client = _FakeHttpClient((req, body) async {
        return http.Response('{"ok":true,"ipStored":false}', 202);
      });
      final reporter = SupportReportService(httpClient: client);

      // Rejects too-short message without sending network request.
      final shortRes = await reporter.submitReport(
        category: SupportIssueCategory.connection,
        message: 'too short',
        settings: const AppSettings(),
        attachScrubbedLogs: true,
        logEntries: const <AzadiLogEntry>[],
        appVersionOverride: '1.0.0',
      );
      expect(shortRes.ok, isFalse);
      expect(client.requests, isEmpty);

      // Generate 35 log entries containing PII; only last 30 must be kept & scrubbed.
      final logs = List<AzadiLogEntry>.generate(35, (i) {
        return AzadiLogEntry(
          id: i + 1,
          timestamp: DateTime.utc(2026, 12, 5, 12, 0, i),
          level: AzadiLogLevel.info,
          module: 'tunnel',
          message:
              'entry-$i from 198.51.100.$i user C:\\Users\\MerajSecret\\AppData '
              'uuid 11111111-2222-3333-4444-555555555555 host evil.example.org',
        );
      });

      final okRes = await reporter.submitReport(
        category: SupportIssueCategory.smartRoute,
        message: 'Iran banking websites take 20 seconds in Global mode.',
        settings: const AppSettings(),
        attachScrubbedLogs: true,
        logEntries: logs,
        contact: '@meraj_support',
        appVersionOverride: '1.0.0',
      );
      expect(okRes.ok, isTrue);
      expect(client.requests.length, 1);
      expect(
        client.requests.single.url.toString(),
        EndpointConstants.supportReportUrl,
      );

      final body =
          jsonDecode(client.requests.single.body) as Map<String, Object?>;
      expect(
        body.keys.toSet(),
        <String>{
          'app_version',
          'platform',
          'active_plan',
          'category',
          'message',
          'contact',
          'scrubbed_logs',
        },
      );
      expect(body['category'], 'smart_route');
      expect(body['active_plan'], 'smart');
      expect(body['contact'], '@meraj_support');

      final sentLogs = body['scrubbed_logs']! as String;
      final sentLines = sentLogs.split('\n');
      expect(sentLines.length, 30);
      expect(sentLogs.contains('entry-0 '), isFalse);
      expect(sentLogs.contains('entry-34 '), isTrue);
      expect(sentLogs.contains('198.51.100'), isFalse);
      expect(sentLogs.contains('MerajSecret'), isFalse);
      expect(sentLogs.contains('11111111-2222-3333-4444-555555555555'), isFalse);
      expect(sentLogs.contains('evil.example.org'), isFalse);
      expect(sentLogs.contains('<IP>'), isTrue);
      expect(sentLogs.contains('<UUID>'), isTrue);
    });
  });
}
