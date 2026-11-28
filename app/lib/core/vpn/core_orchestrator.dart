import '../../config/settings/app_settings.dart';
import '../constants/endpoint_constants.dart';
import '../remote_config/remote_config_models.dart';
import 'singbox_config_builder.dart';
import 'vpn_state.dart';

/// Resolves effective priority keys, clean WARP endpoints, smart routing, and
/// emergency rescue nodes from local user settings + Ed25519-verified remote config.
class EffectiveRemoteRouting {
  const EffectiveRemoteRouting({
    required this.smartRouteEnabled,
    required this.priorityKeys,
    required this.emergencyNodes,
    this.cleanWarpEndpoint,
    this.dnsServer = '1.1.1.1',
  });

  final bool smartRouteEnabled;
  final List<String> priorityKeys;
  final List<EmergencyRescueNode> emergencyNodes;
  final String? cleanWarpEndpoint;
  final String dnsServer;

  factory EffectiveRemoteRouting.resolve({
    required AppSettings settings,
    required RemoteConfigPayload remoteConfig,
  }) {
    final flags = remoteConfig.featureFlags;
    final emergencyEnabled = flags.emergencyRescueEnabled &&
        remoteConfig.vpnRouting.emergencyNodes.isNotEmpty;
    var filteredPriority = remoteConfig.vpnRouting.enginePriority
        .where((key) {
          if (key == 'tor' && !flags.torFallbackEnabled) return false;
          if (key == 'psiphon' && !flags.psiphonFallbackEnabled) return false;
          if (key == 'emergency_nodes' && !emergencyEnabled) return false;
          return true;
        })
        .toList(growable: true);

    if (filteredPriority.isEmpty) {
      filteredPriority =
          EndpointConstants.defaultEnginePriority.toList(growable: true);
    }

    var resolvedEmergency = emergencyEnabled
        ? remoteConfig.vpnRouting.emergencyNodes.toList(growable: true)
        : <EmergencyRescueNode>[];

    final pref = settings.preferredRelayId.trim();
    if (pref.isNotEmpty && pref != 'auto') {
      if (pref.startsWith('emergency:')) {
        final targetId = pref.substring('emergency:'.length);
        final matchIdx = resolvedEmergency.indexWhere((n) => n.id == targetId);
        if (matchIdx > 0) {
          final node = resolvedEmergency.removeAt(matchIdx);
          resolvedEmergency.insert(0, node);
        }
        if (filteredPriority.contains('emergency_nodes')) {
          filteredPriority.remove('emergency_nodes');
          filteredPriority.insert(0, 'emergency_nodes');
        }
      } else if (filteredPriority.contains(pref)) {
        filteredPriority.remove(pref);
        filteredPriority.insert(0, pref);
      }
    }

    return EffectiveRemoteRouting(
      smartRouteEnabled: settings.smartRouteEnabled && flags.smartRouteEnabled,
      priorityKeys: List<String>.unmodifiable(filteredPriority),
      emergencyNodes: List<EmergencyRescueNode>.unmodifiable(resolvedEmergency),
      cleanWarpEndpoint:
          remoteConfig.vpnRouting.cleanWarpEndpoints.isNotEmpty
              ? remoteConfig.vpnRouting.cleanWarpEndpoints.first
              : null,
      dnsServer: settings.customDnsServer,
    );
  }
}

class VpnOrchestrationAbortException implements Exception {
  const VpnOrchestrationAbortException({
    required this.errorCode,
    required this.reason,
  });

  final VpnErrorCode errorCode;
  final String reason;

  @override
  String toString() =>
      'VpnOrchestrationAbortException($errorCode: $reason)';
}

class CoreAttemptOutcome {
  const CoreAttemptOutcome({
    required this.engine,
    required this.transportLabel,
    required this.latencyMs,
    this.usedHevFallback = false,
  });

  final VpnCoreEngine engine;
  final String transportLabel;
  final int latencyMs;
  final bool usedHevFallback;
}

typedef CoreTransportStarter = Future<CoreAttemptOutcome> Function({
  required VpnCoreEngine engine,
  required String singboxConfigJson,
  required String hevSocks5Yaml,
  required int socksPort,
  required int mtu,
  required int connectTimeoutMs,
});

/// Executes Azadi VPN's Stage 1 automatic multi-core fallback chain:
/// `Aether MASQUE` -> `Aether WireGuard` -> `Psiphon` -> `Tor (Lyrebird)` -> `Emergency Rescue Nodes`.
class CoreOrchestrator {
  CoreOrchestrator();

  bool _cancelled = false;

  void cancel() {
    _cancelled = true;
  }

  void resetCancellation() {
    _cancelled = false;
  }

  bool get isCancelled => _cancelled;

  List<VpnCoreEngine> buildEligibleChain({
    required int androidSdkInt,
    required bool hasPsiphonCredentials,
    required List<EmergencyRescueNode> emergencyNodes,
    List<String>? customPriorityKeys,
  }) {
    final keys = customPriorityKeys != null && customPriorityKeys.isNotEmpty
        ? customPriorityKeys
        : EndpointConstants.defaultEnginePriority;

    final resolved = <VpnCoreEngine>[];
    for (final key in keys) {
      final engine = VpnCoreEngine.fromRemoteKey(key);
      if (engine == null || resolved.contains(engine)) continue;

      // Decision #2: keep minSdk = 26; Aether 2.4.0 binaries require API 29+.
      if (engine.requiresApi29 && androidSdkInt > 0 && androidSdkInt < 29) {
        continue;
      }
      // Decision #3: skip Psiphon cleanly when credentials are not configured.
      if (engine == VpnCoreEngine.psiphon && !hasPsiphonCredentials) {
        continue;
      }
      if (engine == VpnCoreEngine.emergencyNodes && emergencyNodes.isEmpty) {
        continue;
      }
      resolved.add(engine);
    }
    return resolved;
  }

  Future<CoreAttemptOutcome> connectWithFallback({
    required int androidSdkInt,
    required bool hasPsiphonCredentials,
    required bool smartRouteEnabled,
    required String geoipIrRulePath,
    required String geositeIrRulePath,
    required List<EmergencyRescueNode> emergencyNodes,
    required CoreTransportStarter startTransport,
    void Function(VpnCoreEngine engine)? onAttemptingEngine,
    List<String>? customPriorityKeys,
    SingBoxInboundMode inboundMode = SingBoxInboundMode.tun,
    int localProxyPort = EndpointConstants.windowsMixedProxyPort,
    String? tunInterfaceName,
    bool strictRoute = false,
    List<String> processNamesBypass = const <String>[],
    String dnsServer = EndpointConstants.tunnelDohHost,
    int? clashApiPort = EndpointConstants.clashApiPort,
  }) async {
    _cancelled = false;

    final chain = buildEligibleChain(
      androidSdkInt: androidSdkInt,
      hasPsiphonCredentials: hasPsiphonCredentials,
      emergencyNodes: emergencyNodes,
      customPriorityKeys: customPriorityKeys,
    );

    if (chain.isEmpty) {
      throw const VpnOrchestrationAbortException(
        errorCode: VpnErrorCode.coreEngineNotConnected,
        reason: 'No eligible VPN transport available on this device.',
      );
    }

    Object? lastFailure;
    for (final engine in chain) {
      if (_cancelled) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }

      onAttemptingEngine?.call(engine);

      final socksPort = switch (engine) {
        VpnCoreEngine.aetherMasque ||
        VpnCoreEngine.aetherWireGuard =>
          EndpointConstants.aetherSocksPort,
        VpnCoreEngine.psiphon => EndpointConstants.psiphonSocksPort,
        VpnCoreEngine.tor => EndpointConstants.torSocksPort,
        VpnCoreEngine.emergencyNodes => 0,
      };

      final timeoutMs = switch (engine) {
        VpnCoreEngine.aetherMasque ||
        VpnCoreEngine.aetherWireGuard =>
          EndpointConstants.aetherConnectTimeoutMs,
        VpnCoreEngine.psiphon => EndpointConstants.psiphonConnectTimeoutMs,
        VpnCoreEngine.tor => EndpointConstants.torConnectTimeoutMs,
        VpnCoreEngine.emergencyNodes =>
          EndpointConstants.emergencyConnectTimeoutMs,
      };

      final emergencyNode = engine == VpnCoreEngine.emergencyNodes
          ? emergencyNodes.first
          : null;

      final singboxJson = SingBoxConfigBuilder.buildJson(
        SingBoxConfigInput(
          socksPort: emergencyNode == null ? socksPort : null,
          emergencyNode: emergencyNode,
          smartRouteEnabled: smartRouteEnabled,
          geoipIrRulePath: geoipIrRulePath,
          geositeIrRulePath: geositeIrRulePath,
          allowIpv6: false,
          mtu: engine.defaultMtu,
          inboundMode: inboundMode,
          localProxyPort: localProxyPort,
          tunInterfaceName: tunInterfaceName,
          strictRoute: strictRoute,
          processNamesBypass: processNamesBypass,
          dnsServer: dnsServer,
          clashApiPort: clashApiPort,
        ),
      );

      final hevYaml = emergencyNode == null
          ? SingBoxConfigBuilder.buildHevSocks5Yaml(
              socksPort: socksPort,
              mtu: engine.defaultMtu,
              allowIpv6: false,
            )
          : '';

      try {
        final outcome = await startTransport(
          engine: engine,
          singboxConfigJson: singboxJson,
          hevSocks5Yaml: hevYaml,
          socksPort: socksPort,
          mtu: engine.defaultMtu,
          connectTimeoutMs: timeoutMs,
        );
        if (_cancelled) {
          throw const VpnOrchestrationAbortException(
            errorCode: VpnErrorCode.none,
            reason: 'Connection attempt cancelled by user.',
          );
        }
        return outcome;
      } on VpnOrchestrationAbortException {
        rethrow;
      } on Object catch (err) {
        lastFailure = err;
      }
    }

    throw VpnOrchestrationAbortException(
      errorCode: VpnErrorCode.handshakeTimeout,
      reason: 'All transports in fallback chain failed ($lastFailure).',
    );
  }
}
