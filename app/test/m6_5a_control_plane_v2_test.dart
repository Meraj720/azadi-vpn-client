import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/constants/endpoint_constants.dart';
import 'package:azadi_vpn/core/remote_config/doh_txt_resolver.dart';
import 'package:azadi_vpn/core/remote_config/ed25519_verifier.dart';
import 'package:azadi_vpn/core/remote_config/global_node_loader.dart';
import 'package:azadi_vpn/core/remote_config/last_valid_config_store.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeV2HttpClient extends http.BaseClient {
  _FakeV2HttpClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request) _handler;
  final List<Uri> requestedUris = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestedUris.add(request.url);
    final resp = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

Map<String, Object?> _buildUnsignedV2Payload({
  int revision = 2026121301,
  DateTime? issuedAt,
  DateTime? expiresAt,
  int realityCount = 2,
  int cdnCount = 1,
  bool gool = false,
  String masqueSni = 'www.cloudflare.com',
}) {
  final issued = (issuedAt ?? DateTime.utc(2026, 12, 13, 10)).toUtc();
  final expires = (expiresAt ?? issued.add(const Duration(hours: 48))).toUtc();
  return <String, Object?>{
    'schema_version': 2,
    'revision': revision,
    'issued_at': issued.toIso8601String(),
    'expires_at': expires.toIso8601String(),
    'smart_connect_priority': <String>['warp', 'global_reality', 'global_cdn'],
    'warp_profile': <String, Object?>{
      'engine': 'aether',
      'min_version': '2.4.0',
      'masque_sni': masqueSni,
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
      'gool': gool,
    },
    'global_subset': <Map<String, Object?>>[
      for (var i = 0; i < realityCount; i++)
        <String, Object?>{
          'id': 'eu-node-$i',
          'tier': 'free',
          'transport': 'vless_reality',
          'weight': 60 - i * 10,
          'host': '203.0.113.${10 + i}',
          'port': 443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.cloudflare.com',
          'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          'short_id': '01ab23cd',
          'utls': 'chrome',
        },
      for (var i = 0; i < cdnCount; i++)
        <String, Object?>{
          'id': 'cdn-fallback-$i',
          'tier': 'free',
          'transport': 'vless_xhttp_cdn',
          'weight': 20,
          'host': 'cdn-edge.example.net',
          'port': 443,
          'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
          'path': '/v2-stream',
          'ech': true,
          'fragment': <String, Object?>{
            'enabled': true,
            'length': '15-40',
            'interval_ms': '10-25',
          },
        },
    ],
  };
}

Future<String> _signV2Map(
  Map<String, Object?> payload,
  SimpleKeyPair keyPair, {
  bool prettyIndent = false,
}) async {
  final ed = Ed25519();
  final canonical = CanonicalJson.encodeWithoutSignature(payload);
  final sig = await ed.sign(utf8.encode(canonical), keyPair: keyPair);
  final signed = Map<String, Object?>.from(payload)
    ..['signature'] = base64Encode(sig.bytes);
  return prettyIndent
      ? const JsonEncoder.withIndent('  ').convert(signed)
      : jsonEncode(signed);
}

Future<String> _signDohTxt({
  required String mirrorUrl,
  required DateTime expiresAtUtc,
  required SimpleKeyPair keyPair,
}) async {
  final ed = Ed25519();
  final exp = expiresAtUtc.toUtc().toIso8601String();
  final sig = await ed.sign(
    utf8.encode('azadi-doh-v2|$mirrorUrl|$exp'),
    keyPair: keyPair,
  );
  return 'v=azadi2;url=$mirrorUrl;exp=$exp;sig=${base64Encode(sig.bytes)}';
}

/// Builds a minimal valid RFC 1035 DNS TXT response packet mirroring a query.
Uint8List _buildDnsTxtResponsePacket(String domainName, String txtValue) {
  final builder = BytesBuilder();
  // Header: ID=0x0000, Flags=0x8180 (QR=1, RD=1, RA=1), QDCOUNT=1, ANCOUNT=1
  builder.add(const <int>[
    0x00, 0x00, 0x81, 0x80, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00,
  ]);
  void writeQName() {
    for (final label in domainName.split('.')) {
      final b = utf8.encode(label);
      builder.addByte(b.length);
      builder.add(b);
    }
    builder.addByte(0x00);
  }

  writeQName();
  builder.add(const <int>[0x00, 0x10, 0x00, 0x01]); // QTYPE=TXT, QCLASS=IN

  // Answer RR using name compression pointer 0xC00C
  builder.add(const <int>[0xC0, 0x0C]);
  builder.add(const <int>[0x00, 0x10, 0x00, 0x01]); // TYPE=TXT, CLASS=IN
  builder.add(const <int>[0x00, 0x00, 0x01, 0x2C]); // TTL=300
  final txtBytes = utf8.encode(txtValue);
  final rdLength = 1 + txtBytes.length;
  builder.addByte((rdLength >> 8) & 0xFF);
  builder.addByte(rdLength & 0xFF);
  builder.addByte(txtBytes.length);
  builder.add(txtBytes);
  return builder.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase M6.5-A — v2 Schema, Canonical Ed25519, Anti-Rollback & 4-Channel Fallback', () {
    test('parses valid v2 schema, maps Reality subset to GlobalNodeLoader, and rejects gool/oversized subsets', () async {
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);
      final verifier = Ed25519ConfigVerifier(
        primaryPublicKeyBase64: pubB64,
        backupPublicKeyBase64: pubB64,
      );

      final validJson = await _signV2Map(
        _buildUnsignedV2Payload(realityCount: 3, cdnCount: 1),
        kp,
        prettyIndent: true,
      );
      final validMap = jsonDecode(validJson) as Map<String, Object?>;
      expect((await verifier.verifyV2CanonicalJson(validMap)).isValid, isTrue);

      final parsed = RemoteConfigPayload.tryParse(validMap);
      expect(parsed, isNotNull);
      expect(parsed!.isV2, isTrue);
      expect(parsed.revision, 2026121301);
      expect(parsed.smartConnectPriority, <String>['warp', 'global_reality', 'global_cdn']);
      expect(parsed.warpProfile.engine, 'aether');
      expect(parsed.warpProfile.gool, isFalse);
      expect(parsed.globalSubset.length, 4);

      final globalNodes = await GlobalNodeLoader.resolveGlobalRealityNodes(
        remoteConfig: parsed,
      );
      expect(globalNodes.length, 3);

      // Rejects --gool: true
      final goolJson = await _signV2Map(_buildUnsignedV2Payload(gool: true), kp);
      expect(
        RemoteConfigPayload.tryParse(jsonDecode(goolJson) as Map<String, Object?>),
        isNull,
      );

      // Rejects > 3 Reality nodes (Subset Partitioning cap violation)
      final oversizedReality =
          await _signV2Map(_buildUnsignedV2Payload(realityCount: 4), kp);
      expect(
        RemoteConfigPayload.tryParse(
          jsonDecode(oversizedReality) as Map<String, Object?>,
        ),
        isNull,
      );

      // Rejects > 1 CDN fallback node
      final oversizedCdn =
          await _signV2Map(_buildUnsignedV2Payload(cdnCount: 2), kp);
      expect(
        RemoteConfigPayload.tryParse(
          jsonDecode(oversizedCdn) as Map<String, Object?>,
        ),
        isNull,
      );

      // Rejects 1-byte tamper under canonical Ed25519 check
      final tamperedMap = Map<String, Object?>.from(validMap)
        ..['revision'] = 2026121399;
      expect(
        (await verifier.verifyV2CanonicalJson(tamperedMap)).isValid,
        isFalse,
      );
    });

    test('Channel 1 -> Channel 2 -> Channel 3 (DoH TXT 1.1.1.1 / dns.google / 9.9.9.9) -> Channel 4 (last_valid_config.json)', () async {
      final tmpDir = await Directory.systemTemp.createTemp('azadi-v2-cache-');
      addTearDown(() => tmpDir.delete(recursive: true));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final ed = Ed25519();
      final primaryKp = await ed.newKeyPair();
      final backupKp = await ed.newKeyPair();
      final pub1 = base64Encode((await primaryKp.extractPublicKey()).bytes);
      final pub2 = base64Encode((await backupKp.extractPublicKey()).bytes);

      final now = DateTime.utc(2026, 12, 13, 12);
      final rev1Json = await _signV2Map(
        _buildUnsignedV2Payload(revision: 2026121301, issuedAt: now),
        primaryKp,
      );
      final rev2Json = await _signV2Map(
        _buildUnsignedV2Payload(
          revision: 2026121302,
          issuedAt: now,
          masqueSni: 'mirror.cloudflare.com',
        ),
        backupKp,
      );
      final rev3Json = await _signV2Map(
        _buildUnsignedV2Payload(
          revision: 2026121303,
          issuedAt: now,
          masqueSni: 'doh.cloudflare.com',
        ),
        primaryKp,
      );

      final validDohTxt = await _signDohTxt(
        mirrorUrl: 'https://doh-discovered.workers.dev/v2/config',
        expiresAtUtc: now.add(const Duration(hours: 24)),
        keyPair: primaryKp,
      );

      var mode = 'primary_ok';
      final client = _FakeV2HttpClient((req) async {
        final uriStr = req.url.toString();
        if (uriStr.startsWith('https://api.azadivpn.me/v2/config')) {
          if (mode == 'primary_ok') {
            return http.Response(rev1Json, 200);
          }
          if (mode == 'primary_tampered') {
            return http.Response(
              rev1Json.replaceFirst('www.cloudflare.com', 'evil.example.com'),
              200,
            );
          }
          return http.Response('blocked', 451);
        }
        if (uriStr.startsWith('https://mirror-one.workers.dev/v2/config')) {
          if (mode == 'mirror_ok' || mode == 'primary_tampered') {
            return http.Response(rev2Json, 200);
          }
          return http.Response('blocked', 503);
        }
        if (uriStr.startsWith('https://1.1.1.1/dns-query')) {
          if (mode == 'doh_ok') {
            // Serve tampered TXT first on 1.1.1.1 so it must fall through to dns.google / 9.9.9.9!
            return http.Response(
              jsonEncode(<String, Object?>{
                'Status': 0,
                'Answer': <Map<String, Object?>>[
                  <String, Object?>{
                    'type': 16,
                    'data': '"v=azadi2;url=https://evil.com/v2/config;exp=2026-12-14T12:00:00Z;sig=${base64Encode(List<int>.filled(64, 1))}"',
                  },
                ],
              }),
              200,
              headers: const <String, String>{'content-type': 'application/dns-json'},
            );
          }
          return http.Response('blocked', 503);
        }
        if (uriStr.startsWith('https://dns.google/resolve')) {
          return http.Response('blocked', 503);
        }
        if (uriStr.startsWith('https://9.9.9.9/dns-query')) {
          if (mode == 'doh_ok') {
            return http.Response.bytes(
              _buildDnsTxtResponsePacket(
                EndpointConstants.v2DohTxtRecordName,
                validDohTxt,
              ),
              200,
              headers: const <String, String>{'content-type': 'application/dns-message'},
            );
          }
          return http.Response('blocked', 503);
        }
        if (uriStr.startsWith('https://doh-discovered.workers.dev/v2/config')) {
          return http.Response(rev3Json, 200);
        }
        return http.Response('not found', 404);
      });

      final cacheStore = LastValidConfigStore(overrideDirectory: tmpDir);
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          ed25519ConfigVerifierProvider.overrideWithValue(
            Ed25519ConfigVerifier(
              primaryPublicKeyBase64: pub1,
              backupPublicKeyBase64: pub2,
            ),
          ),
          remoteConfigHttpClientProvider.overrideWithValue(client),
          lastValidConfigStoreProvider.overrideWithValue(cacheStore),
          remoteConfigClockProvider.overrideWithValue(() => now),
          v2MirrorUrlsProvider.overrideWithValue(
            const <String>['https://mirror-one.workers.dev/v2/config'],
          ),
        ],
      );
      addTearDown(container.dispose);

      // Channel 1: Primary Broker succeeds & passes weekly cohort_id
      container.read(remoteConfigProvider);
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final cur = container.read(remoteConfigProvider);
        if (!cur.isFetching && cur.source != RemoteConfigSource.bundledDefault) {
          break;
        }
      }
      var st = container.read(remoteConfigProvider);
      expect(st.source, RemoteConfigSource.verifiedRemote);
      expect(st.activeChannel, RemoteConfigChannel.primaryBroker);
      expect(st.config.revision, 2026121301);
      expect(
        client.requestedUris.first.queryParameters['cohort_id']?.isNotEmpty,
        isTrue,
      );
      expect(await (await cacheStore.resolveFile())!.exists(), isTrue);

      // Channel 2: Primary returns tampered payload -> rejected -> Mirror succeeds (with backup key!)
      mode = 'primary_tampered';
      expect(await container.read(remoteConfigProvider.notifier).refresh(), isTrue);
      st = container.read(remoteConfigProvider);
      expect(st.activeChannel, RemoteConfigChannel.mirrorWorker);
      expect(st.config.revision, 2026121302);
      expect(st.lastMatchedKeyId, RemoteConfigPublicKeys.backupKeyId);

      // Channel 3: Primary & Mirror blocked -> 1.1.1.1 returns forged TXT (rejected) ->
      // dns.google blocked -> 9.9.9.9 returns valid signed RFC 8484 DNS TXT -> fetches rev3
      mode = 'doh_ok';
      expect(await container.read(remoteConfigProvider.notifier).refresh(), isTrue);
      st = container.read(remoteConfigProvider);
      expect(st.activeChannel, RemoteConfigChannel.dohTxtDiscovery);
      expect(st.discoveredDohMirrorUrl, 'https://doh-discovered.workers.dev/v2/config');
      expect(st.config.revision, 2026121303);
      expect(st.config.warpProfile.masqueSni, 'doh.cloudflare.com');

      // Channel 4: Total blackout on fresh restart -> loads signed `last_valid_config.json` (rev 2026121303)
      mode = 'blackout';
      final container2 = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          ed25519ConfigVerifierProvider.overrideWithValue(
            Ed25519ConfigVerifier(
              primaryPublicKeyBase64: pub1,
              backupPublicKeyBase64: pub2,
            ),
          ),
          remoteConfigHttpClientProvider.overrideWithValue(client),
          lastValidConfigStoreProvider.overrideWithValue(cacheStore),
          remoteConfigClockProvider.overrideWithValue(() => now),
          v2MirrorUrlsProvider.overrideWithValue(
            const <String>['https://mirror-one.workers.dev/v2/config'],
          ),
        ],
      );
      addTearDown(container2.dispose);
      container2.read(remoteConfigProvider);
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final cur = container2.read(remoteConfigProvider);
        if (!cur.isFetching && cur.lastAttemptedFetchFailed) {
          break;
        }
      }

      final offlineState = container2.read(remoteConfigProvider);
      expect(offlineState.source, RemoteConfigSource.verifiedCache);
      expect(offlineState.activeChannel, RemoteConfigChannel.localSignedCache);
      expect(offlineState.config.revision, 2026121303);
      expect(offlineState.lastAttemptedFetchFailed, isTrue);
    });

    test('enforces strict anti-rollback on revision, rejects expired payloads beyond grace, and enforces 4s channel timeout', () async {
      final tmpDir = await Directory.systemTemp.createTemp('azadi-v2-sec-');
      addTearDown(() => tmpDir.delete(recursive: true));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);

      final now = DateTime.utc(2026, 12, 13, 12);
      final rev10Json = await _signV2Map(
        _buildUnsignedV2Payload(revision: 2026121310, issuedAt: now),
        kp,
      );
      final rev9RollbackJson = await _signV2Map(
        _buildUnsignedV2Payload(revision: 2026121309, issuedAt: now),
        kp,
      );
      final expiredRev11Json = await _signV2Map(
        _buildUnsignedV2Payload(
          revision: 2026121311,
          issuedAt: now.subtract(const Duration(hours: 60)),
          expiresAt: now.subtract(const Duration(hours: 2)), // Beyond 15m grace
        ),
        kp,
      );

      var activeServerPayload = rev10Json;
      var stallPrimary = false;
      final client = _FakeV2HttpClient((req) async {
        if (stallPrimary && req.url.host == 'api.azadivpn.me') {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          return http.Response(rev10Json, 200);
        }
        if (req.url.host == 'api.azadivpn.me') {
          return http.Response(activeServerPayload, 200);
        }
        return http.Response('unavailable', 503);
      });

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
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
          v2ChannelTimeoutProvider.overrideWithValue(const Duration(milliseconds: 60)),
        ],
      );
      addTearDown(container.dispose);

      container.read(remoteConfigProvider);
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final cur = container.read(remoteConfigProvider);
        if (!cur.isFetching && cur.config.revision == 2026121310) {
          break;
        }
      }
      expect(container.read(remoteConfigProvider).config.revision, 2026121310);

      // 1. Validly signed rollback (rev 2026121309 < 2026121310) MUST be rejected!
      expect(
        await container
            .read(remoteConfigProvider.notifier)
            .verifyAndApplyRaw(configJson: rev9RollbackJson),
        isFalse,
      );
      expect(container.read(remoteConfigProvider).config.revision, 2026121310);
      expect(container.read(remoteConfigProvider).rejectedTamperCount, greaterThan(0));

      // 2. Expired remote payload (beyond grace window) MUST be rejected!
      activeServerPayload = expiredRev11Json;
      expect(await container.read(remoteConfigProvider.notifier).refresh(), isFalse);
      expect(container.read(remoteConfigProvider).config.revision, 2026121310);

      // 3. Channel timeout enforcement: stalled primary times out cleanly without hanging
      stallPrimary = true;
      expect(await container.read(remoteConfigProvider.notifier).refresh(), isFalse);
    });

    test('SettingsRepository rotates ephemeral cohort_id weekly without PII', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final week1Day1 = DateTime.utc(2026, 12, 13);
      final week1Day3 = week1Day1.add(const Duration(days: 2));
      final week2Day1 = week1Day1.add(const Duration(days: 7));

      final id1 = await repo.loadOrRotateWeeklyCohortId(nowUtc: week1Day1);
      final id2 = await repo.loadOrRotateWeeklyCohortId(nowUtc: week1Day3);
      final id3 = await repo.loadOrRotateWeeklyCohortId(nowUtc: week2Day1);

      expect(id1.length, 24);
      expect(id2, id1);
      expect(id3, isNot(equals(id1)));
    });

    test('DohTxtDiscoveryService builds valid RFC 8484 DNS TXT query and extracts TXT RDATA', () {
      final queryPacket = DohTxtDiscoveryService.buildDnsTxtQueryPacket(
        EndpointConstants.v2DohTxtRecordName,
      );
      expect(queryPacket.length, greaterThan(16));
      // QTYPE=16 (TXT), QCLASS=1 (IN) at end of query packet
      expect(queryPacket.sublist(queryPacket.length - 4), <int>[0x00, 0x10, 0x00, 0x01]);

      const sampleTxt = 'v=azadi2;url=https://m.workers.dev/v2/config;exp=2026-12-20T00:00:00Z;sig=abc';
      final responsePacket = _buildDnsTxtResponsePacket(
        EndpointConstants.v2DohTxtRecordName,
        sampleTxt,
      );
      final extracted = DohTxtDiscoveryService.extractTxtStringsFromDnsPacket(
        responsePacket,
      );
      expect(extracted, <String>[sampleTxt]);
    });

    test('Channel 4 Offline Survival accepts expired signed last_valid_config.json when Channels 1-3 fail, while online channels still reject it', () async {
      final tmpDir = await Directory.systemTemp.createTemp('azadi-v2-survival-');
      addTearDown(() => tmpDir.delete(recursive: true));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final ed = Ed25519();
      final kp = await ed.newKeyPair();
      final pubB64 = base64Encode((await kp.extractPublicKey()).bytes);

      // Clock is 10 days after issued_at (8 days past expires_at).
      final now = DateTime.utc(2026, 12, 23, 12);
      final oldIssued = DateTime.utc(2026, 12, 13, 12);
      final oldExpiredJson = await _signV2Map(
        _buildUnsignedV2Payload(
          revision: 2026121305,
          issuedAt: oldIssued,
          expiresAt: oldIssued.add(const Duration(hours: 48)),
          masqueSni: 'survival.cloudflare.com',
        ),
        kp,
      );
      final freshJson = await _signV2Map(
        _buildUnsignedV2Payload(
          revision: 2026122301,
          issuedAt: now,
          expiresAt: now.add(const Duration(hours: 48)),
          masqueSni: 'fresh.cloudflare.com',
        ),
        kp,
      );

      final cacheStore = LastValidConfigStore(overrideDirectory: tmpDir);
      await cacheStore.writeRawJson(oldExpiredJson);
      await repo.saveLastValidRevision(2026121305);

      var serverMode = 'serve_expired';
      final client = _FakeV2HttpClient((req) async {
        if (req.url.host == 'api.azadivpn.me') {
          if (serverMode == 'serve_expired') {
            return http.Response(oldExpiredJson, 200);
          }
          if (serverMode == 'serve_fresh') {
            return http.Response(freshJson, 200);
          }
        }
        return http.Response('blocked', 503);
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
          remoteConfigHttpClientProvider.overrideWithValue(client),
          lastValidConfigStoreProvider.overrideWithValue(cacheStore),
          remoteConfigClockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);

      // Bootstrap loads expired signed local cache in Offline Survival mode,
      // then refresh() rejects the same expired payload from online Channel 1!
      container.read(remoteConfigProvider);
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final cur = container.read(remoteConfigProvider);
        if (!cur.isFetching && cur.lastAttemptedFetchFailed) {
          break;
        }
      }

      final survivalState = container.read(remoteConfigProvider);
      expect(survivalState.source, RemoteConfigSource.verifiedCache);
      expect(survivalState.activeChannel, RemoteConfigChannel.localSignedCache);
      expect(survivalState.config.revision, 2026121305);
      expect(survivalState.config.warpProfile.masqueSni, 'survival.cloudflare.com');
      expect(survivalState.config.isExpiredAt(now), isTrue);
      // Online Channel 1 served an expired payload -> rejected & counted!
      expect(survivalState.rejectedTamperCount, greaterThan(0));
      expect(survivalState.lastAttemptedFetchFailed, isTrue);

      // Once WARP connects using saved warp_profile, onVpnConnected() fetches fresh config.
      serverMode = 'serve_fresh';
      await container.read(remoteConfigProvider.notifier).onVpnConnected();

      final recovered = container.read(remoteConfigProvider);
      expect(recovered.source, RemoteConfigSource.verifiedRemote);
      expect(recovered.activeChannel, RemoteConfigChannel.primaryBroker);
      expect(recovered.config.revision, 2026122301);
      expect(recovered.config.warpProfile.masqueSni, 'fresh.cloudflare.com');
    });
  });
}
