import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/core/remote_config/global_node_loader.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/global_node_selector.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:flutter_test/flutter_test.dart';

GlobalSubsetNode _makeRealityNode({
  String id = 'eu-reality-1',
  int weight = 60,
  String host = '203.0.113.10',
  int port = 443,
  String utls = 'firefox',
}) {
  return GlobalSubsetNode(
    id: id,
    tier: 'free',
    transport: 'vless_reality',
    weight: weight,
    host: host,
    port: port,
    uuid: '11111111-1111-4111-8111-111111111111',
    flow: 'xtls-rprx-vision',
    sni: 'cdn.cloudflare.com',
    publicKey: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    shortId: '01ab23cd',
    utls: utls,
    countryCode: 'DE',
  );
}

GlobalSubsetNode _makeCdnNode({
  String id = 'cdn-fallback-1',
  int weight = 20,
  String host = 'cdn-edge.example.net',
  int port = 443,
  bool ech = true,
  bool fragmentEnabled = true,
}) {
  return GlobalSubsetNode(
    id: id,
    tier: 'free',
    transport: 'vless_xhttp_cdn',
    weight: weight,
    host: host,
    port: port,
    uuid: '11111111-1111-4111-8111-111111111111',
    sni: 'cdn-edge.example.net',
    utls: 'chrome',
    path: '/v2-stream',
    ech: ech,
    fragment: TlsFragmentSpec(
      enabled: fragmentEnabled,
      length: '15-40',
      intervalMs: '10-25',
    ),
    countryCode: 'US',
  );
}

void main() {
  group('Phase M6.5-C — Global Dual-Transport, Weighted Probe & Server Cap', () {
    test('builds valid sing-box JSON for both vless_reality and vless_xhttp_cdn (ECH + Fragment) while preserving .ir Smart Route', () async {
      final realityEmergency = _makeRealityNode().toEmergencyRescueNode();
      final cdnEmergency = _makeCdnNode(ech: true, fragmentEnabled: true)
          .toEmergencyRescueNode();

      expect(realityEmergency, isNotNull);
      expect(realityEmergency!.isVlessReality, isTrue);
      expect(realityEmergency.isVlessCdn, isFalse);

      expect(cdnEmergency, isNotNull);
      expect(cdnEmergency!.isVlessCdn, isTrue);
      expect(cdnEmergency.isVlessReality, isFalse);

      const geoipPath = 'android/app/src/main/assets/rules/geoip-ir.srs';
      const geositePath = 'android/app/src/main/assets/rules/geosite-ir.srs';
      final hasLocalSrs =
          File(geoipPath).existsSync() && File(geositePath).existsSync();

      for (final node in <EmergencyRescueNode>[realityEmergency, cdnEmergency]) {
        final jsonStr = SingBoxConfigBuilder.buildJson(
          SingBoxConfigInput(
            emergencyNode: node,
            smartRouteEnabled: true,
            geoipIrRulePath: hasLocalSrs ? geoipPath : r'C:\rules\geoip-ir.srs',
            geositeIrRulePath:
                hasLocalSrs ? geositePath : r'C:\rules\geosite-ir.srs',
            mtu: 1400,
          ),
        );
        final decoded = jsonDecode(jsonStr) as Map<String, Object?>;
        final outbounds = decoded['outbounds'] as List<Object?>;
        final proxy = outbounds.first as Map<String, Object?>;
        expect(proxy['type'], 'vless');
        expect(proxy['tag'], 'proxy');

        final tls = proxy['tls'] as Map<String, Object?>;
        expect(tls['enabled'], isTrue);
        expect((tls['utls'] as Map)['enabled'], isTrue);

        if (node.isVlessReality) {
          expect(proxy['flow'], 'xtls-rprx-vision');
          final reality = tls['reality'] as Map<String, Object?>;
          expect(reality['enabled'], isTrue);
          expect(reality['public_key'], 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb');
          expect(reality['short_id'], '01ab23cd');
          expect((tls['utls'] as Map)['fingerprint'], 'firefox');
        } else {
          final ech = tls['ech'] as Map<String, Object?>;
          expect(ech['enabled'], isTrue);
          expect(tls['fragment'], isTrue);
          expect(tls['record_fragment'], isTrue);
          expect(tls['fragment_fallback_delay'], '25ms');
          final transport = proxy['transport'] as Map<String, Object?>;
          expect(transport['type'], 'ws');
          expect(transport['path'], '/v2-stream');
          expect((transport['headers'] as Map)['Host'], 'cdn-edge.example.net');
        }

        // Preserve .ir Smart Route & direct DNS in both transports
        final dns = decoded['dns'] as Map<String, Object?>;
        final dnsServers = dns['servers'] as List<Object?>;
        expect(dnsServers.any((s) => (s as Map)['tag'] == 'dns-direct'), isTrue);

        final route = decoded['route'] as Map<String, Object?>;
        final rules = route['rules'] as List<Object?>;
        expect(
          rules.any(
            (r) =>
                (r as Map)['domain_suffix'] is List &&
                (r['domain_suffix'] as List).contains('.ir') &&
                r['outbound'] == 'direct',
          ),
          isTrue,
        );
        expect(
          rules.any(
            (r) =>
                (r as Map)['rule_set'] is List &&
                (r['rule_set'] as List).contains('geosite-ir') &&
                (r['rule_set'] as List).contains('geoip-ir'),
          ),
          isTrue,
        );

        // Validate against bundled sing-box.exe when running on Windows workspace.
        final singBoxExe = File('windows/cores/sing-box.exe');
        if (Platform.isWindows && singBoxExe.existsSync() && hasLocalSrs) {
          final tmpDir = await Directory.systemTemp.createTemp('azadi-sb-chk-');
          try {
            final cfgFile = File('${tmpDir.path}/config.json');
            await cfgFile.writeAsString(jsonStr);
            final check = await Process.run(
              singBoxExe.path,
              <String>['check', '-c', cfgFile.path],
            );
            expect(check.exitCode, 0, reason: 'sing-box check stderr: ${check.stderr}');
          } finally {
            await tmpDir.delete(recursive: true);
          }
        }
      }
    });

    test('GlobalNodeSelector filters out weight <= 0 draining nodes cleanly', () async {
      final drained = _makeRealityNode(id: 'drained-eu', weight: 0).toEmergencyRescueNode()!;
      final active = _makeRealityNode(id: 'active-eu', weight: 70, host: '203.0.113.11')
          .toEmergencyRescueNode()!;
      final cdn = _makeCdnNode(id: 'cdn-1', weight: 20).toEmergencyRescueNode()!;

      final probedIds = <String>[];
      final result = await GlobalNodeSelector.selectOrdered(
        candidates: <EmergencyRescueNode>[drained, active, cdn],
        prober: (node, _) async {
          probedIds.add(node.id);
          return 42;
        },
      );

      expect(result.discardedZeroWeightCount, 1);
      expect(probedIds, <String>['active-eu', 'cdn-1']);
      expect(
        result.probeResults.map((p) => '${p.node.id}:${p.reachable}:${p.rttMs}'),
        <String>['active-eu:true:42', 'cdn-1:true:42'],
      );
      expect(result.orderedNodes.map((n) => n.id), <String>['active-eu', 'cdn-1']);
      expect(result.usedCdnFallbackPrimary, isFalse);
    });

    test('distributes Weighted Random picks proportionally to node weights', () async {
      final heavy = _makeRealityNode(id: 'heavy-80', weight: 80, host: '203.0.113.21')
          .toEmergencyRescueNode()!;
      final light = _makeRealityNode(id: 'light-20', weight: 20, host: '203.0.113.22')
          .toEmergencyRescueNode()!;

      var heavyFirstCount = 0;
      var lightFirstCount = 0;
      const trials = 400;

      for (var seed = 0; seed < trials; seed++) {
        final res = await GlobalNodeSelector.selectOrdered(
          candidates: <EmergencyRescueNode>[heavy, light],
          skipProbe: true,
          random: Random(seed),
        );
        if (res.orderedNodes.first.id == 'heavy-80') {
          heavyFirstCount++;
        } else {
          lightFirstCount++;
        }
      }

      // Expected: ~80% heavy (~320/400), ~20% light (~80/400)
      expect(heavyFirstCount, greaterThan(270));
      expect(lightFirstCount, greaterThan(40));
    });

    test('runs fast probes in parallel <= 1.5s and auto-falls back from unreachable Reality to Cloudflare CDN', () async {
      final realitySlow = _makeRealityNode(id: 'reality-slow', weight: 60, host: '203.0.113.31')
          .toEmergencyRescueNode()!;
      final realityDown = _makeRealityNode(id: 'reality-down', weight: 40, host: '203.0.113.32')
          .toEmergencyRescueNode()!;
      final cdnFallback = _makeCdnNode(id: 'cdn-edge', weight: 20).toEmergencyRescueNode()!;

      var activeConcurrent = 0;
      var maxConcurrent = 0;
      final sw = Stopwatch()..start();

      final result = await GlobalNodeSelector.selectOrdered(
        candidates: <EmergencyRescueNode>[realitySlow, realityDown, cdnFallback],
        probeTimeout: const Duration(milliseconds: 250),
        prober: (node, timeout) async {
          activeConcurrent++;
          if (activeConcurrent > maxConcurrent) {
            maxConcurrent = activeConcurrent;
          }
          try {
            if (node.id == 'reality-slow') {
              // Simulate stall longer than fast-probe timeout
              await Future<void>.delayed(const Duration(seconds: 2));
              return 1900;
            }
            if (node.id == 'reality-down') {
              await Future<void>.delayed(const Duration(milliseconds: 10));
              return null;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return 65;
          } finally {
            activeConcurrent--;
          }
        },
      );
      sw.stop();

      // Must probe concurrently (< 1s total instead of sequential > 2s) and promote CDN fallback.
      expect(maxConcurrent, greaterThanOrEqualTo(2));
      expect(sw.elapsedMilliseconds, lessThan(800));
      expect(result.usedCdnFallbackPrimary, isTrue);
      expect(result.orderedNodes.map((n) => n.id), <String>['cdn-edge']);
    });

    test('EffectiveRemoteRouting + CoreOrchestrator cascades from failed Reality to CDN fallback automatically', () async {
      final config = RemoteConfigPayload(
        schemaVersion: 2,
        revision: 2026121302,
        smartConnectPriority: const <String>['warp', 'global_reality', 'global_cdn'],
        globalSubset: <GlobalSubsetNode>[
          _makeRealityNode(id: 'drained', weight: 0, host: '203.0.113.40'),
          _makeRealityNode(id: 'eu-1', weight: 70, host: '203.0.113.41'),
          _makeCdnNode(id: 'cdn-1', weight: 20),
        ],
      );

      final routing = EffectiveRemoteRouting.resolve(
        settings: const AppSettings(routeMode: AzadiRouteMode.globalReality),
        remoteConfig: config,
      );
      final plan = await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
        settings: const AppSettings(routeMode: AzadiRouteMode.globalReality),
        remoteConfig: config,
        routing: routing,
        nodeProber: (node, _) async => node.isVlessCdn ? 95 : 48,
      );

      expect(plan.priorityKeys, <String>['global_reality']);
      expect(plan.globalNodes.map((n) => n.id), <String>['eu-1', 'cdn-1']);

      final orchestrator = CoreOrchestrator();
      final triedTransports = <String>[];

      final outcome = await orchestrator.connectWithFallback(
        androidSdkInt: 34,
        smartRouteEnabled: true,
        geoipIrRulePath: '/rules/geoip-ir.srs',
        geositeIrRulePath: '/rules/geosite-ir.srs',
        emergencyNodes: const <EmergencyRescueNode>[],
        globalNodes: plan.globalNodes,
        customPriorityKeys: plan.priorityKeys,
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          final parsed = jsonDecode(singboxConfigJson) as Map<String, Object?>;
          final proxy = (parsed['outbounds'] as List).first as Map<String, Object?>;
          final transport = proxy['transport'];
          final label = transport is Map ? 'vless_xhttp_cdn' : 'vless_reality';
          triedTransports.add(label);
          if (label == 'vless_reality') {
            throw StateError('Simulated active IP block on Reality');
          }
          return CoreAttemptOutcome(
            engine: engine,
            transportLabel: 'Global CDN (ECH + TLS)',
            latencyMs: 95,
          );
        },
      );

      expect(triedTransports, <String>['vless_reality', 'vless_xhttp_cdn']);
      expect(outcome.transportLabel, 'Global CDN (ECH + TLS)');

      // Verify GlobalNodeLoader.resolveGlobalCandidates preserves CDN fallback & Reality
      final loaded = await GlobalNodeLoader.resolveGlobalCandidates(
        remoteConfig: config,
        nodeProber: (_, _) async => 30,
      );
      expect(loaded.orderedNodes.map((n) => n.id), <String>['eu-1', 'cdn-1']);
    });
  });
}
