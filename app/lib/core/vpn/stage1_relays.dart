import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/endpoint_constants.dart';
import '../remote_config/global_node_loader.dart';
import '../remote_config/remote_config_models.dart';
import 'singbox_config_builder.dart';

enum Stage1RelayCategory {
  warp,
  emergency,
}

@immutable
class Stage1RelayItem {
  const Stage1RelayItem({
    required this.id,
    required this.groupId,
    required this.titleEn,
    required this.titleFa,
    required this.subtitleEn,
    required this.subtitleFa,
    required this.countryCode,
    required this.transportBadge,
    required this.category,
    this.probeHost,
    this.probePort,
  });

  final String id;
  final String groupId;
  final String titleEn;
  final String titleFa;
  final String subtitleEn;
  final String subtitleFa;
  final String countryCode;
  final String transportBadge;
  final Stage1RelayCategory category;
  final String? probeHost;
  final int? probePort;
}

@immutable
class Stage1RelayGroup {
  const Stage1RelayGroup({
    required this.id,
    required this.titleEn,
    required this.titleFa,
    required this.countryCode,
    required this.category,
    required this.relays,
  });

  final String id;
  final String titleEn;
  final String titleFa;
  final String countryCode;
  final Stage1RelayCategory category;
  final List<Stage1RelayItem> relays;
}

@immutable
class RelaysUiState {
  const RelaysUiState({
    this.pingsMs = const <String, int>{},
    this.isPinging = false,
    this.expandedGroupIds = const <String>{'warp', 'emergency'},
  });

  final Map<String, int> pingsMs;
  final bool isPinging;
  final Set<String> expandedGroupIds;

  RelaysUiState copyWith({
    Map<String, int>? pingsMs,
    bool? isPinging,
    Set<String>? expandedGroupIds,
  }) {
    return RelaysUiState(
      pingsMs: pingsMs ?? this.pingsMs,
      isPinging: isPinging ?? this.isPinging,
      expandedGroupIds: expandedGroupIds ?? this.expandedGroupIds,
    );
  }
}

typedef TcpPingProbe = Future<int?> Function(
  String host,
  int port,
  Duration timeout,
);

/// Builds real Stage 1 relay/engine groups (`Aether MASQUE`, `Aether WireGuard`,
/// `Global VLESS + Reality`, and Ed25519-verified `Emergency Rescue Nodes`).
class Stage1RelaysNotifier extends Notifier<RelaysUiState> {
  static const Duration defaultPingTimeout = Duration(seconds: 3);
  int _pingRequestSeq = 0;

  @override
  RelaysUiState build() {
    return const RelaysUiState();
  }

  static Future<int?> defaultTcpPingProbe(
    String host,
    int port,
    Duration timeout,
  ) async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    final cleanHost = host.trim();
    if (cleanHost.isEmpty || port < 1 || port > 65535) {
      return null;
    }
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(cleanHost, port, timeout: timeout);
      sw.stop();
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } on Object {
      return null;
    } finally {
      if (socket != null) {
        unawaited(socket.close().catchError((Object _) {}));
      }
    }
  }

  List<Stage1RelayGroup> buildGroups({
    required RemoteConfigPayload remoteConfig,
  }) {
    final flags = remoteConfig.featureFlags;
    final cleanWarpHostPort =
        remoteConfig.vpnRouting.cleanWarpEndpoints.isNotEmpty
            ? remoteConfig.vpnRouting.cleanWarpEndpoints.first
            : 'engage.cloudflareclient.com:2408';
    final hostPort = _splitHostPort(cleanWarpHostPort, defaultPort: 443);

    final groups = <Stage1RelayGroup>[
      Stage1RelayGroup(
        id: 'warp',
        titleEn: 'Cloudflare WARP Network',
        titleFa: 'شبکه Cloudflare WARP',
        countryCode: 'cf',
        category: Stage1RelayCategory.warp,
        relays: <Stage1RelayItem>[
          Stage1RelayItem(
            id: VpnCoreEngine.aetherMasque.remoteKey,
            groupId: 'warp',
            titleEn: 'Aether MASQUE (H3 / H2)',
            titleFa: 'Aether MASQUE (پروتکل H3 / H2)',
            subtitleEn: 'Primary anti-censorship relay',
            subtitleFa: 'رله اصلی مقاوم در برابر فیلترینگ',
            countryCode: 'cf',
            transportBadge: 'Aether MASQUE',
            category: Stage1RelayCategory.warp,
            probeHost: hostPort.host,
            probePort: 443,
          ),
          Stage1RelayItem(
            id: VpnCoreEngine.aetherWireGuard.remoteKey,
            groupId: 'warp',
            titleEn: 'Aether WireGuard',
            titleFa: 'Aether WireGuard (وایرگارد)',
            subtitleEn: 'Fast WARP fallback relay',
            subtitleFa: 'مسیر پشتیبان پرسرعت WARP',
            countryCode: 'cf',
            transportBadge: 'Aether WG',
            category: Stage1RelayCategory.warp,
            probeHost: hostPort.host,
            probePort: 443,
          ),
        ],
      ),
    ];

    if (flags.emergencyRescueEnabled &&
        remoteConfig.vpnRouting.emergencyNodes.isNotEmpty) {
      final emergencyRelays =
          remoteConfig.vpnRouting.emergencyNodes.map((node) {
        final type = (node.outboundConfig['type'] ?? 'relay').toString();
        final server = node.outboundConfig['server']?.toString();
        final portRaw = node.outboundConfig['server_port'];
        final port = portRaw is num ? portRaw.toInt() : 443;
        return Stage1RelayItem(
          id: 'emergency:${node.id}',
          groupId: 'emergency',
          titleEn: 'Rescue Node • ${node.id}',
          titleFa: 'نود اضطراری • ${node.id}',
          subtitleEn: 'Signed sing-box emergency relay ($type)',
          subtitleFa: 'نود امضاشده نجات اضطراری ($type)',
          countryCode: 'rescue',
          transportBadge: type.toUpperCase(),
          category: Stage1RelayCategory.emergency,
          probeHost: server,
          probePort: port,
        );
      }).toList(growable: false);

      groups.add(
        Stage1RelayGroup(
          id: 'emergency',
          titleEn: 'Emergency Rescue Nodes',
          titleFa: 'نودهای نجات اضطراری',
          countryCode: 'rescue',
          category: Stage1RelayCategory.emergency,
          relays: emergencyRelays,
        ),
      );
    }

    return groups;
  }

  Stage1RelayItem? findRelayById(
    String relayId, {
    required RemoteConfigPayload remoteConfig,
  }) {
    if (relayId == 'auto') return null;
    for (final g in buildGroups(remoteConfig: remoteConfig)) {
      for (final r in g.relays) {
        if (r.id == relayId) return r;
      }
    }
    return null;
  }

  Stage1RelayItem? bestRelay({required RemoteConfigPayload remoteConfig}) {
    Stage1RelayItem? best;
    int? bestLatency;
    for (final g in buildGroups(remoteConfig: remoteConfig)) {
      for (final r in g.relays) {
        final latency = state.pingsMs[r.id];
        if (best == null ||
            (latency != null && (bestLatency == null || latency < bestLatency))) {
          best = r;
          bestLatency = latency;
        }
      }
    }
    return best;
  }

  void toggleGroupExpanded(String groupId) {
    final next = state.expandedGroupIds.toSet();
    if (!next.add(groupId)) {
      next.remove(groupId);
    }
    state = state.copyWith(expandedGroupIds: next);
  }

  Future<void> runPingTests({required RemoteConfigPayload remoteConfig}) async {
    final seq = ++_pingRequestSeq;
    state = state.copyWith(isPinging: true);
    final updated = Map<String, int>.from(state.pingsMs);

    final probe = ref.read(stage1TcpPingProbeProvider);
    final groups = buildGroups(remoteConfig: remoteConfig);
    final items = groups.expand((g) => g.relays).toList(growable: false);

    // 1. Measure real Cloudflare gateway TCP RTT for Turbo (Aether MASQUE/WG)
    //    without touching aether-masque.toml or running Rescan.
    Future<void> probeTurboAndEmergency() async {
      final warpItems =
          items.where((i) => i.category == Stage1RelayCategory.warp).toList();
      if (warpItems.isNotEmpty) {
        final primaryHost = warpItems.first.probeHost ?? '';
        var warpRtt = await probe(
          primaryHost,
          warpItems.first.probePort ?? 443,
          defaultPingTimeout,
        );
        if (warpRtt == null && primaryHost != EndpointConstants.tunnelDohHost) {
          warpRtt = await probe(
            EndpointConstants.tunnelDohHost,
            443,
            defaultPingTimeout,
          );
        }
        for (final item in warpItems) {
          if (warpRtt != null) {
            updated[item.id] = warpRtt;
          } else {
            updated.remove(item.id);
          }
        }
      }

      final emergencyItems = items
          .where((i) => i.category == Stage1RelayCategory.emergency)
          .toList();
      await Future.wait(
        emergencyItems.map((item) async {
          final host = item.probeHost;
          final port = item.probePort ?? 443;
          if (host == null || host.isEmpty) {
            updated.remove(item.id);
            return;
          }
          final rtt = await probe(host, port, defaultPingTimeout);
          if (rtt != null) {
            updated[item.id] = rtt;
          } else {
            updated.remove(item.id);
          }
        }),
      );
    }

    // 2. Measure real TCP RTT to active Global VLESS + Reality node if present
    //    in signed Remote Config or local override; keep `-- ms` when none exists.
    Future<void> probeGlobalReality() async {
      final globalNodes = await GlobalNodeLoader.resolveGlobalRealityNodes(
        remoteConfig: remoteConfig,
      );
      if (globalNodes.isEmpty) {
        updated.remove(VpnCoreEngine.globalReality.remoteKey);
        return;
      }
      int? bestRtt;
      for (final node in globalNodes.take(2)) {
        final server = node.outboundConfig['server']?.toString().trim() ?? '';
        final rawPort = node.outboundConfig['server_port'];
        final port = rawPort is num ? rawPort.toInt() : 443;
        if (server.isEmpty) continue;
        final rtt = await probe(server, port, defaultPingTimeout);
        if (rtt != null && (bestRtt == null || rtt < bestRtt)) {
          bestRtt = rtt;
        }
      }
      if (bestRtt != null) {
        updated[VpnCoreEngine.globalReality.remoteKey] = bestRtt;
      } else {
        updated.remove(VpnCoreEngine.globalReality.remoteKey);
      }
    }

    await Future.wait(<Future<void>>[
      probeTurboAndEmergency(),
      probeGlobalReality(),
    ]);

    if (seq != _pingRequestSeq) {
      return;
    }

    state = state.copyWith(
      pingsMs: Map<String, int>.unmodifiable(updated),
      isPinging: false,
    );
  }

  static ({String host, int port}) _splitHostPort(
    String raw, {
    required int defaultPort,
  }) {
    final idx = raw.lastIndexOf(':');
    if (idx > 0 && idx < raw.length - 1) {
      final parsedPort = int.tryParse(raw.substring(idx + 1));
      if (parsedPort != null) {
        return (host: raw.substring(0, idx), port: parsedPort);
      }
    }
    return (host: raw, port: defaultPort);
  }
}

final stage1TcpPingProbeProvider = Provider<TcpPingProbe>((ref) {
  return Stage1RelaysNotifier.defaultTcpPingProbe;
});

final stage1RelaysProvider =
    NotifierProvider<Stage1RelaysNotifier, RelaysUiState>(
  Stage1RelaysNotifier.new,
);

/// Resolves the active label for the currently selected Stage 1 route/relay card.
String resolveSelectedRelayTitle({
  required AppSettingsSnapshot settings,
  required RemoteConfigPayload remoteConfig,
  required Stage1RelaysNotifier relaysNotifier,
  required bool isFa,
}) {
  if (settings.preferredRelayId == 'auto') {
    return isFa ? 'اتصال هوشمند (خودکار)' : 'Smart Connect (Auto)';
  }
  final item = relaysNotifier.findRelayById(
    settings.preferredRelayId,
    remoteConfig: remoteConfig,
  );
  if (item == null) {
    return isFa ? 'اتصال هوشمند (خودکار)' : 'Smart Connect (Auto)';
  }
  return isFa ? item.titleFa : item.titleEn;
}

class AppSettingsSnapshot {
  const AppSettingsSnapshot({required this.preferredRelayId});
  final String preferredRelayId;
}

/// Default health probe fallback constant kept referenced so Stage 1 latency
/// helper stays aligned with EndpointConstants.
const int stage1HealthTimeoutMs = EndpointConstants.healthProbeTimeoutMs;
