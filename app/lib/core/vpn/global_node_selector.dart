import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'singbox_config_builder.dart';

/// Probe callback returning measured RTT in milliseconds, or `null` if
/// unreachable within [timeout].
typedef GlobalNodeProber = Future<int?> Function(
  EmergencyRescueNode node,
  Duration timeout,
);

/// Diagnostic outcome of probing a single Global candidate node.
class GlobalNodeProbeResult {
  const GlobalNodeProbeResult({
    required this.node,
    required this.rttMs,
    required this.reachable,
  });

  final EmergencyRescueNode node;
  final int? rttMs;
  final bool reachable;
}

/// Ordered selection result produced by [GlobalNodeSelector].
class GlobalNodeSelectionResult {
  const GlobalNodeSelectionResult({
    required this.orderedNodes,
    required this.probeResults,
    required this.discardedZeroWeightCount,
    required this.usedCdnFallbackPrimary,
    this.configuredCount = 0,
    this.activeCount = 0,
    this.allProbesFailedFallback = false,
  });

  final List<EmergencyRescueNode> orderedNodes;
  final List<GlobalNodeProbeResult> probeResults;
  final int discardedZeroWeightCount;
  final bool usedCdnFallbackPrimary;
  final int configuredCount;
  final int activeCount;

  /// `true` when at least one active (`weight > 0`) node was configured, every
  /// fast TCP probe timed out or failed within `<= 1.5s`, and the selector
  /// preserved active candidates in fallback order so `sing-box` still gets its
  /// full handshake timeout instead of emitting a false `globalNodeUnavailable`.
  final bool allProbesFailedFallback;
}

/// Weighted-random Global node selector with parallel `<= 1.5s` TCP/TLS fast
/// probing, `weight <= 0` server drain filtering, and automatic `VLESS + Reality`
/// -> `Cloudflare CDN (ECH/TLS Fragment)` fallback (`docs/08` §4).
abstract final class GlobalNodeSelector {
  static const Duration defaultFastProbeTimeout = Duration(milliseconds: 1500);
  static const int defaultLatencyCeilingMs = 1500;

  /// Default parallel fast TCP probe capped at [timeout] (`<= 1.5s`).
  ///
  /// Uses a short non-blocking TCP connect + immediate socket teardown; returns
  /// the measured RTT in milliseconds (`>= 1`) or `null` on timeout/failure.
  static Future<int?> defaultTcpProbe(
    EmergencyRescueNode node,
    Duration timeout,
  ) async {
    final host = node.serverHost;
    final port = node.serverPort;
    if (host.isEmpty || port < 1 || port > 65535) return null;

    final clampedTimeout =
        timeout > defaultFastProbeTimeout ? defaultFastProbeTimeout : timeout;
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: clampedTimeout);
      sw.stop();
      return sw.elapsedMilliseconds <= 0 ? 1 : sw.elapsedMilliseconds;
    } on Object {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  /// Evaluates [candidates] concurrently with [probeTimeout] (`<= 1.5s`),
  /// removes `weight <= 0` (draining) nodes and unreachable hosts, selects
  /// reachable `vless_reality` nodes using **Weighted Random** ordering without
  /// replacement, and appends (or promotes when no Reality node survives) any
  /// reachable `vless_xhttp_cdn` Cloudflare fallback node.
  static Future<GlobalNodeSelectionResult> selectOrdered({
    required List<EmergencyRescueNode> candidates,
    GlobalNodeProber? prober,
    Duration probeTimeout = defaultFastProbeTimeout,
    int latencyCeilingMs = defaultLatencyCeilingMs,
    bool skipProbe = false,
    Random? random,
  }) async {
    final rng = random ?? Random.secure();
    final clampedTimeout = probeTimeout > defaultFastProbeTimeout
        ? defaultFastProbeTimeout
        : probeTimeout;

    var zeroWeightCount = 0;
    final activeNodes = <EmergencyRescueNode>[];
    for (final node in candidates) {
      if (node.weight <= 0) {
        zeroWeightCount++;
        continue;
      }
      activeNodes.add(node);
    }

    if (activeNodes.isEmpty) {
      return GlobalNodeSelectionResult(
        orderedNodes: const <EmergencyRescueNode>[],
        probeResults: const <GlobalNodeProbeResult>[],
        discardedZeroWeightCount: zeroWeightCount,
        usedCdnFallbackPrimary: false,
        configuredCount: candidates.length,
        activeCount: 0,
        allProbesFailedFallback: false,
      );
    }

    final List<GlobalNodeProbeResult> probeResults;
    if (skipProbe) {
      probeResults = activeNodes
          .map(
            (n) => GlobalNodeProbeResult(
              node: n,
              rttMs: 50,
              reachable: true,
            ),
          )
          .toList(growable: false);
    } else {
      final probeFn = prober ?? defaultTcpProbe;
      probeResults = await Future.wait(
        activeNodes.map((node) async {
          final completer = Completer<int?>();
          final timer = Timer(clampedTimeout, () {
            if (!completer.isCompleted) completer.complete(null);
          });
          try {
            final future = Future<int?>.value(probeFn(node, clampedTimeout));
            unawaited(
              future.then(
                (rtt) {
                  if (!completer.isCompleted) completer.complete(rtt);
                },
                onError: (Object _) {
                  if (!completer.isCompleted) completer.complete(null);
                },
              ),
            );
            final rtt = await completer.future;
            return GlobalNodeProbeResult(
              node: node,
              rttMs: rtt,
              reachable: rtt != null && rtt >= 0,
            );
          } on Object {
            return GlobalNodeProbeResult(
              node: node,
              rttMs: null,
              reachable: false,
            );
          } finally {
            timer.cancel();
          }
        }),
      );
    }

    final reachableReality = <GlobalNodeProbeResult>[];
    final reachableCdn = <GlobalNodeProbeResult>[];
    final otherReachable = <GlobalNodeProbeResult>[];

    for (final res in probeResults) {
      if (!res.reachable) continue;
      if (res.node.isVlessCdn) {
        reachableCdn.add(res);
      } else if (res.node.isVlessReality) {
        reachableReality.add(res);
      } else {
        otherReachable.add(res);
      }
    }

    final orderedReality = _weightedRandomOrder(
      reachableReality,
      latencyCeilingMs: latencyCeilingMs,
      rng: rng,
    );
    final orderedCdn = _weightedRandomOrder(
      reachableCdn,
      latencyCeilingMs: latencyCeilingMs,
      rng: rng,
    );
    final orderedOther = _weightedRandomOrder(
      otherReachable,
      latencyCeilingMs: latencyCeilingMs,
      rng: rng,
    );

    var orderedNodes = <EmergencyRescueNode>[
      ...orderedReality,
      ...orderedOther,
      ...orderedCdn,
    ];
    var allProbesFailedFallback = false;

    // Never wipe out active configured nodes (especially a single active node)
    // solely because a short 1.5s fast TCP probe timed out under ISP jitter or
    // single-packet SYN loss. Preserve active nodes in weighted Reality -> CDN
    // order so sing-box attempts the real handshake and reports true network
    // diagnostics rather than a false `globalNodeUnavailable`.
    if (orderedNodes.isEmpty && activeNodes.isNotEmpty) {
      allProbesFailedFallback = true;
      final fallbackReality = <GlobalNodeProbeResult>[];
      final fallbackOther = <GlobalNodeProbeResult>[];
      final fallbackCdn = <GlobalNodeProbeResult>[];
      for (final node in activeNodes) {
        final stub = GlobalNodeProbeResult(
          node: node,
          rttMs: latencyCeilingMs,
          reachable: false,
        );
        if (node.isVlessCdn) {
          fallbackCdn.add(stub);
        } else if (node.isVlessReality) {
          fallbackReality.add(stub);
        } else {
          fallbackOther.add(stub);
        }
      }
      orderedNodes = <EmergencyRescueNode>[
        ..._weightedRandomOrder(
          fallbackReality,
          latencyCeilingMs: latencyCeilingMs,
          rng: rng,
        ),
        ..._weightedRandomOrder(
          fallbackOther,
          latencyCeilingMs: latencyCeilingMs,
          rng: rng,
        ),
        ..._weightedRandomOrder(
          fallbackCdn,
          latencyCeilingMs: latencyCeilingMs,
          rng: rng,
        ),
      ];
    }

    final usedCdnPrimary =
        orderedNodes.isNotEmpty && orderedNodes.first.isVlessCdn;

    return GlobalNodeSelectionResult(
      orderedNodes: List<EmergencyRescueNode>.unmodifiable(orderedNodes),
      probeResults: List<GlobalNodeProbeResult>.unmodifiable(probeResults),
      discardedZeroWeightCount: zeroWeightCount,
      usedCdnFallbackPrimary: usedCdnPrimary,
      configuredCount: candidates.length,
      activeCount: activeNodes.length,
      allProbesFailedFallback: allProbesFailedFallback,
    );
  }

  static List<EmergencyRescueNode> _weightedRandomOrder(
    List<GlobalNodeProbeResult> pool, {
    required int latencyCeilingMs,
    required Random rng,
  }) {
    if (pool.isEmpty) return const <EmergencyRescueNode>[];
    if (pool.length == 1) return <EmergencyRescueNode>[pool.first.node];

    // Prefer nodes under the latency ceiling if at least one exists; keep all
    // reachable nodes ordered behind them as failover backups.
    final underCeiling = pool
        .where((r) => (r.rttMs ?? 0) <= latencyCeilingMs)
        .toList(growable: true);
    final overCeiling = pool
        .where((r) => (r.rttMs ?? 0) > latencyCeilingMs)
        .toList(growable: true)
      ..sort((a, b) => (a.rttMs ?? 9999).compareTo(b.rttMs ?? 9999));

    final working = underCeiling.isNotEmpty ? underCeiling : overCeiling;
    final drawn = <EmergencyRescueNode>[];

    while (working.isNotEmpty) {
      var totalWeight = 0.0;
      for (final item in working) {
        totalWeight += item.node.weight.clamp(1, 100).toDouble();
      }
      var target = rng.nextDouble() * totalWeight;
      var chosenIndex = working.length - 1;
      for (var i = 0; i < working.length; i++) {
        target -= working[i].node.weight.clamp(1, 100).toDouble();
        if (target <= 0) {
          chosenIndex = i;
          break;
        }
      }
      drawn.add(working.removeAt(chosenIndex).node);
    }

    if (underCeiling.isNotEmpty && overCeiling.isNotEmpty) {
      for (final slow in overCeiling) {
        drawn.add(slow.node);
      }
    }
    return drawn;
  }
}
