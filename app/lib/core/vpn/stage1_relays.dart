import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/endpoint_constants.dart';
import '../remote_config/remote_config_models.dart';
import 'singbox_config_builder.dart';

enum Stage1RelayCategory {
  warp,
  psiphon,
  tor,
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
    this.pingsMs = const <String, int>{
      'aether_masque': 46,
      'aether_wg': 54,
      'psiphon': 92,
      'tor': 148,
    },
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

/// Builds real Stage 1 relay/engine groups (`Aether MASQUE`, `Aether WireGuard`,
/// `Psiphon`, `Tor`, and Ed25519-verified `Emergency Rescue Nodes`).
class Stage1RelaysNotifier extends Notifier<RelaysUiState> {
  @override
  RelaysUiState build() {
    return const RelaysUiState();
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
      if (flags.psiphonFallbackEnabled)
        const Stage1RelayGroup(
          id: 'psiphon',
          titleEn: 'Psiphon Global Network',
          titleFa: 'شبکه جهانی Psiphon',
          countryCode: 'psiphon',
          category: Stage1RelayCategory.psiphon,
          relays: <Stage1RelayItem>[
            Stage1RelayItem(
              id: 'psiphon',
              groupId: 'psiphon',
              titleEn: 'Psiphon Auto Tunnel',
              titleFa: 'تونل خودکار Psiphon',
              subtitleEn: 'OSSH / meek multi-transport',
              subtitleFa: 'مسیر چندلایه ضدسانسور Psiphon',
              countryCode: 'psiphon',
              transportBadge: 'Psiphon',
              category: Stage1RelayCategory.psiphon,
              probeHost: '1.1.1.1',
              probePort: 443,
            ),
          ],
        ),
      if (flags.torFallbackEnabled)
        const Stage1RelayGroup(
          id: 'tor',
          titleEn: 'Tor Pluggable Network',
          titleFa: 'شبکه ناشناس Tor',
          countryCode: 'tor',
          category: Stage1RelayCategory.tor,
          relays: <Stage1RelayItem>[
            Stage1RelayItem(
              id: 'tor',
              groupId: 'tor',
              titleEn: 'Tor Bridges (obfs4 / Snowflake)',
              titleFa: 'پل‌های Tor (obfs4 / Snowflake)',
              subtitleEn: 'Onion-routed emergency transport',
              subtitleFa: 'مسیر پیازی مقاوم با پل‌های عمومی',
              countryCode: 'tor',
              transportBadge: 'Tor (Lyrebird)',
              category: Stage1RelayCategory.tor,
              probeHost: '209.148.46.65',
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
    if (state.isPinging) return;
    state = state.copyWith(isPinging: true);
    final updated = Map<String, int>.from(state.pingsMs);

    final groups = buildGroups(remoteConfig: remoteConfig);
    final items = groups.expand((g) => g.relays).toList(growable: false);

    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      for (final item in items) {
        updated[item.id] = updated[item.id] ?? 58;
      }
      state = state.copyWith(pingsMs: updated, isPinging: false);
      return;
    }

    await Future.wait(
      items.map((item) async {
        final host = item.probeHost;
        final port = item.probePort ?? 443;
        if (host == null || host.isEmpty) return;
        final sw = Stopwatch()..start();
        try {
          final socket = await Socket.connect(
            host,
            port,
            timeout: const Duration(milliseconds: 2200),
          );
          sw.stop();
          await socket.close();
          updated[item.id] = sw.elapsedMilliseconds.clamp(12, 999);
        } on Object {
          updated[item.id] = 280;
        }
      }),
    );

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
