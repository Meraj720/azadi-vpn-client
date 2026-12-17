import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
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
  static const Duration fullPingCacheWindow = Duration(seconds: 30);

  int _pingRequestSeq = 0;
  DateTime Function() _clock = DateTime.now;
  DateTime? _lastFullPingAt;
  String? _lastFullPingConfigSignature;
  DateTime? _lastSinglePingAt;
  String? _lastSinglePingTargetKey;

  /// Overrides wall clock in unit tests for deterministic 30s debounce assertions.
  @visibleForTesting
  void setClockForTesting(DateTime Function() clock) {
    _clock = clock;
  }

  /// Clears cached ping debounce timestamps cleanly in tests.
  @visibleForTesting
  void resetPingCacheForTesting() {
    _lastFullPingAt = null;
    _lastFullPingConfigSignature = null;
    _lastSinglePingAt = null;
    _lastSinglePingTargetKey = null;
  }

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

  bool _isTunnelConnected() => ref.read(tunnelConnectedFlagProvider);

  String _configSignature(RemoteConfigPayload remoteConfig) {
    final routing = remoteConfig.vpnRouting;
    final warpFirst =
        routing.cleanWarpEndpoints.isEmpty ? '' : routing.cleanWarpEndpoints.first;
    final v2Nodes = remoteConfig.globalSubset
            .where((n) => n.isActive)
            .map((n) => '${n.id}:${n.host}:${n.port}:${n.weight}')
            .join(',');
    final v1Nodes = routing.globalNodes
        .map((n) => '${n.id}:${n.outboundConfig["server"]}:${n.outboundConfig["server_port"]}')
        .join(',');
    final emergency = routing.emergencyNodes
        .map((n) => '${n.id}:${n.outboundConfig["server"]}:${n.outboundConfig["server_port"]}')
        .join(',');
    final priority = remoteConfig.smartConnectPriority.join(',');
    return '$warpFirst|$v2Nodes|$v1Nodes|$emergency|$priority';
  }

  Future<int?> _probeWarpRelays(
    List<Stage1RelayItem> items,
    TcpPingProbe probe,
    Map<String, int> updated,
  ) async {
    final warpItems = items
        .where((i) => i.category == Stage1RelayCategory.warp)
        .toList(growable: false);
    if (warpItems.isEmpty) return null;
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
    return warpRtt;
  }

  Future<void> _probeEmergencyItem(
    Stage1RelayItem item,
    TcpPingProbe probe,
    Map<String, int> updated,
  ) async {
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
  }

  Future<int?> _probeGlobalRealityRelay(
    RemoteConfigPayload remoteConfig,
    TcpPingProbe probe,
    Map<String, int> updated,
  ) async {
    var globalNodes = await GlobalNodeLoader.resolveGlobalRealityNodes(
      remoteConfig: remoteConfig,
    );
    if (globalNodes.isEmpty) {
      // Fall back to active vless_xhttp_cdn nodes (`host:port` only, never raw
      // origin IPs) when no active Reality node is configured.
      final selection = await GlobalNodeLoader.resolveGlobalCandidates(
        remoteConfig: remoteConfig,
        runFastProbe: false,
      );
      globalNodes = selection.orderedNodes
          .where((n) => n.isVlessCdn && n.weight > 0)
          .toList(growable: false);
    }
    if (globalNodes.isEmpty) {
      updated.remove(VpnCoreEngine.globalReality.remoteKey);
      return null;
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
    return bestRtt;
  }

  /// Measures direct pre-connect RTT **only** for the currently selected mode
  /// or relay (used on Home open / route selection while Disconnected).
  /// Never probes other servers in the list and never probes while connected.
  Future<void> measureSelectedRelayPing({
    required RemoteConfigPayload remoteConfig,
    required AzadiRouteMode routeMode,
    required String preferredRelayId,
    bool force = false,
  }) async {
    if (_isTunnelConnected()) {
      return;
    }
    final sig = _configSignature(remoteConfig);
    final targetKey = '$preferredRelayId:${routeMode.storageKey}:$sig';
    final now = _clock();
    if (!force &&
        _lastSinglePingTargetKey == targetKey &&
        _lastSinglePingAt != null &&
        now.difference(_lastSinglePingAt!) < fullPingCacheWindow) {
      return;
    }

    final seq = ++_pingRequestSeq;
    state = state.copyWith(isPinging: true);
    final updated = Map<String, int>.from(state.pingsMs);
    final probe = ref.read(stage1TcpPingProbeProvider);
    final groups = buildGroups(remoteConfig: remoteConfig);
    final items = groups.expand((g) => g.relays).toList(growable: false);

    if (preferredRelayId.startsWith('emergency:')) {
      Stage1RelayItem? selectedEmergency;
      for (final item in items) {
        if (item.id == preferredRelayId) {
          selectedEmergency = item;
          break;
        }
      }
      if (selectedEmergency != null) {
        await _probeEmergencyItem(selectedEmergency, probe, updated);
      }
    } else if (routeMode == AzadiRouteMode.autoDirect) {
      await _probeWarpRelays(items, probe, updated);
    } else if (routeMode == AzadiRouteMode.globalReality) {
      await _probeGlobalRealityRelay(remoteConfig, probe, updated);
    } else {
      final priority = remoteConfig.smartConnectPriority;
      final primaryKey = priority.isEmpty ? 'warp' : priority.first;
      if (primaryKey.startsWith('global')) {
        final rtt =
            await _probeGlobalRealityRelay(remoteConfig, probe, updated);
        if (rtt == null) {
          await _probeWarpRelays(items, probe, updated);
        }
      } else {
        final rtt = await _probeWarpRelays(items, probe, updated);
        if (rtt == null) {
          await _probeGlobalRealityRelay(remoteConfig, probe, updated);
        }
      }
    }

    if (seq != _pingRequestSeq) {
      return;
    }
    if (_isTunnelConnected()) {
      state = state.copyWith(isPinging: false);
      return;
    }

    _lastSinglePingTargetKey = targetKey;
    _lastSinglePingAt = _clock();
    state = state.copyWith(
      pingsMs: Map<String, int>.unmodifiable(updated),
      isPinging: false,
    );
  }

  /// Measures direct TCP RTT across all available Stage 1 cards (`Servers` tab).
  /// Never runs while VPN is connected (prevents bogus `1-2 ms` in-tunnel pings),
  /// and enforces a 30-second cache window when [force] is `false`.
  Future<void> runPingTests({
    required RemoteConfigPayload remoteConfig,
    bool force = true,
  }) async {
    if (_isTunnelConnected()) {
      return;
    }
    final sig = _configSignature(remoteConfig);
    final now = _clock();
    if (!force &&
        _lastFullPingAt != null &&
        _lastFullPingConfigSignature == sig &&
        now.difference(_lastFullPingAt!) < fullPingCacheWindow) {
      return;
    }

    final seq = ++_pingRequestSeq;
    state = state.copyWith(isPinging: true);
    final updated = Map<String, int>.from(state.pingsMs);

    final probe = ref.read(stage1TcpPingProbeProvider);
    final groups = buildGroups(remoteConfig: remoteConfig);
    final items = groups.expand((g) => g.relays).toList(growable: false);

    Future<void> probeTurboAndEmergency() async {
      await _probeWarpRelays(items, probe, updated);
      final emergencyItems = items
          .where((i) => i.category == Stage1RelayCategory.emergency)
          .toList(growable: false);
      await Future.wait(
        emergencyItems.map((item) => _probeEmergencyItem(item, probe, updated)),
      );
    }

    await Future.wait(<Future<void>>[
      probeTurboAndEmergency(),
      _probeGlobalRealityRelay(remoteConfig, probe, updated),
    ]);

    if (seq != _pingRequestSeq) {
      return;
    }
    if (_isTunnelConnected()) {
      state = state.copyWith(isPinging: false);
      return;
    }

    _lastFullPingAt = _clock();
    _lastFullPingConfigSignature = sig;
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

/// Lightweight connection state flag synchronized by [VpnController] so relay
/// ping monitors skip direct probes while connected without pulling settings
/// repositories into standalone unit tests.
class TunnelConnectedFlag extends Notifier<bool> {
  @override
  bool build() => false;

  void setConnected(bool value) {
    if (state != value) {
      state = value;
    }
  }
}

final tunnelConnectedFlagProvider =
    NotifierProvider<TunnelConnectedFlag, bool>(TunnelConnectedFlag.new);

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
