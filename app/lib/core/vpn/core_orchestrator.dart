import '../../config/settings/app_settings.dart';
import '../constants/endpoint_constants.dart';
import '../remote_config/global_node_loader.dart';
import '../remote_config/remote_config_models.dart';
import 'global_node_selector.dart';
import 'singbox_config_builder.dart';
import 'smart_connect_engine.dart';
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
    final filteredPriority = remoteConfig.vpnRouting.enginePriority
        .where((key) {
          if (VpnCoreEngine.fromRemoteKey(key) == null) return false;
          if (key == 'emergency_nodes' && !emergencyEnabled) return false;
          return true;
        })
        .toList(growable: true);

    if (filteredPriority.isEmpty) {
      filteredPriority.addAll(EndpointConstants.defaultEnginePriority);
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
    } else if (settings.routeMode != AzadiRouteMode.globalReality &&
        settings.aetherProtocol == AetherProtocol.wireguard) {
      filteredPriority.remove('aether_wg');
      filteredPriority.insert(0, 'aether_wg');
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

  /// Resolves the active Stage 1 execution chain and Global Reality nodes:
  /// - `smartConnect`: tries Turbo (`aether_masque`) first and falls back to
  ///   `global_reality` automatically when Global nodes exist.
  /// - `autoDirect` (`Turbo`): direct Aether Direct only.
  /// - `globalReality` (`Global`): strictly `VLESS + Reality` (or throws
  ///   [VpnErrorCode.globalNodeUnavailable] if unconfigured).
  static Future<
      ({
        List<String> priorityKeys,
        List<EmergencyRescueNode> globalNodes,
      })> resolveAdapterRoutingPlan({
    required AppSettings settings,
    required RemoteConfigPayload remoteConfig,
    required EffectiveRemoteRouting routing,
    GlobalNodeProber? nodeProber,
    bool? runFastProbe,
    SmartConnectEngine? smartConnectEngine,
    bool hasWarmWarpCache = false,
    void Function(String message)? onWarningLog,
    String? remoteConfigDiagnostic,
  }) async {
    final pref = settings.preferredRelayId.trim();
    if (pref.startsWith('emergency:') || (pref.isNotEmpty && pref != 'auto')) {
      return (
        priorityKeys: routing.priorityKeys,
        globalNodes: const <EmergencyRescueNode>[],
      );
    }

    final turboKey = settings.aetherProtocol == AetherProtocol.wireguard
        ? VpnCoreEngine.aetherWireGuard.remoteKey
        : VpnCoreEngine.aetherMasque.remoteKey;

    switch (settings.routeMode) {
      case AzadiRouteMode.smartConnect:
        final plan = await resolveSmartConnectPlan(
          settings: settings,
          remoteConfig: remoteConfig,
          routing: routing,
          nodeProber: nodeProber,
          runFastProbe: runFastProbe,
          smartConnectEngine: smartConnectEngine,
          hasWarmWarpCache: hasWarmWarpCache,
          onWarningLog: onWarningLog,
        );
        return (
          priorityKeys: plan.priorityKeys,
          globalNodes: plan.orderedGlobalNodes,
        );
      case AzadiRouteMode.autoDirect:
        return (
          priorityKeys: List<String>.unmodifiable(<String>[turboKey]),
          globalNodes: const <EmergencyRescueNode>[],
        );
      case AzadiRouteMode.globalReality:
        final selection = await GlobalNodeLoader.resolveGlobalCandidates(
          remoteConfig: remoteConfig,
          nodeProber: nodeProber,
          runFastProbe: runFastProbe,
        );
        if (selection.allProbesFailedFallback) {
          onWarningLog?.call(
            'Global fast TCP probe timed out for all ${selection.activeCount} active node(s); proceeding with unprobed fallback order.',
          );
        }
        if (selection.orderedNodes.isEmpty) {
          final reason = selection.discardedZeroWeightCount > 0
              ? 'All ${selection.discardedZeroWeightCount} Global node(s) in signed remote config are draining (weight=0).'
              : 'Global VLESS + Reality/CDN node is not configured yet in signed remote config or local override (rev=${remoteConfig.revision}, configured=${selection.configuredCount}${remoteConfigDiagnostic != null && remoteConfigDiagnostic.isNotEmpty ? ', fetch=$remoteConfigDiagnostic' : ''}).';
          throw VpnOrchestrationAbortException(
            errorCode: VpnErrorCode.globalNodeUnavailable,
            reason: reason,
          );
        }
        return (
          priorityKeys: const <String>['global_reality'],
          globalNodes: selection.orderedNodes,
        );
    }
  }

  /// Resolves a Zero-PII [SmartConnectPlan] ordered by cached network winner
  /// followed by `remoteConfig.smartConnectPriority`, preserving optional
  /// emergency rescue nodes at the tail.
  static Future<SmartConnectPlan> resolveSmartConnectPlan({
    required AppSettings settings,
    required RemoteConfigPayload remoteConfig,
    required EffectiveRemoteRouting routing,
    GlobalNodeProber? nodeProber,
    bool? runFastProbe,
    SmartConnectEngine? smartConnectEngine,
    bool hasWarmWarpCache = false,
    void Function(String message)? onWarningLog,
  }) async {
    final selection = await GlobalNodeLoader.resolveGlobalCandidates(
      remoteConfig: remoteConfig,
      nodeProber: nodeProber,
      runFastProbe: runFastProbe,
    );
    if (selection.allProbesFailedFallback) {
      onWarningLog?.call(
        'Smart Connect fast TCP probe timed out for all ${selection.activeCount} Global node(s); retaining unprobed fallback order.',
      );
    }
    final engine = smartConnectEngine ?? SmartConnectEngine();
    final basePlan = await engine.buildExecutionPlan(
      remoteConfig: remoteConfig,
      settings: settings,
      globalNodes: selection.orderedNodes,
      hasWarmWarpCache: hasWarmWarpCache,
    );
    final mergedKeys = <String>[
      ...basePlan.priorityKeys,
      if (routing.priorityKeys.contains('emergency_nodes')) 'emergency_nodes',
    ];
    return SmartConnectPlan(
      networkKey: basePlan.networkKey,
      cachedWinner: basePlan.cachedWinner,
      steps: basePlan.steps,
      priorityKeys: List<String>.unmodifiable(mergedKeys),
      orderedGlobalNodes: basePlan.orderedGlobalNodes,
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
/// `Aether MASQUE` -> `Aether WireGuard` -> `Emergency Rescue Nodes` (plus direct
/// `Global VLESS + Reality` when Global Anti-Sanction mode is selected).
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
    required List<EmergencyRescueNode> emergencyNodes,
    List<EmergencyRescueNode> globalNodes = const <EmergencyRescueNode>[],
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
      if (engine == VpnCoreEngine.globalReality && globalNodes.isEmpty) {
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
    required bool smartRouteEnabled,
    required String geoipIrRulePath,
    required String geositeIrRulePath,
    required List<EmergencyRescueNode> emergencyNodes,
    required CoreTransportStarter startTransport,
    List<EmergencyRescueNode> globalNodes = const <EmergencyRescueNode>[],
    void Function(VpnCoreEngine engine)? onAttemptingEngine,
    void Function(VpnCoreEngine engine, EmergencyRescueNode node)?
        onAttemptingDirectNode,
    List<String>? customPriorityKeys,
    SingBoxInboundMode inboundMode = SingBoxInboundMode.tun,
    int localProxyPort = EndpointConstants.windowsMixedProxyPort,
    String? tunInterfaceName,
    bool strictRoute = false,
    List<String> processNamesBypass = const <String>[],
    String dnsServer = EndpointConstants.tunnelDohHost,
    int? clashApiPort = EndpointConstants.clashApiPort,
    int? customMtu,
    bool allowIpv6 = false,
    bool captureIpv6InTun = false,
    int? loopbackMixedPort,
    bool splitTunnelingEnabled = false,
    String splitTunnelingMode = 'bypass',
    List<String> splitTunnelingApps = const <String>[],
    List<String> splitTunnelingDomains = const <String>[],
    List<String> splitTunnelingIps = const <String>[],
    bool splitTunnelingExcludeLan = true,
    bool handleAppsInPlatformVpn = false,
    SmartConnectPlan? smartConnectPlan,
  }) async {
    _cancelled = false;

    final chain = buildEligibleChain(
      androidSdkInt: androidSdkInt,
      emergencyNodes: emergencyNodes,
      globalNodes: globalNodes,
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

      final isDirectNodeEngine = engine == VpnCoreEngine.globalReality ||
          engine == VpnCoreEngine.emergencyNodes;
      if (!isDirectNodeEngine || onAttemptingDirectNode == null) {
        onAttemptingEngine?.call(engine);
      }

      final socksPort = switch (engine) {
        VpnCoreEngine.aetherMasque ||
        VpnCoreEngine.aetherWireGuard =>
          EndpointConstants.aetherSocksPort,
        VpnCoreEngine.globalReality || VpnCoreEngine.emergencyNodes => 0,
      };

      final smartStep = smartConnectPlan?.steps.cast<SmartConnectStep?>().firstWhere(
            (s) => s?.engine == engine,
            orElse: () => null,
          );
      final timeoutMs = smartStep?.timeoutMs ??
          switch (engine) {
            VpnCoreEngine.aetherMasque ||
            VpnCoreEngine.aetherWireGuard =>
              EndpointConstants.aetherConnectTimeoutMs,
            VpnCoreEngine.globalReality =>
              EndpointConstants.globalRealityConnectTimeoutMs,
            VpnCoreEngine.emergencyNodes =>
              EndpointConstants.emergencyConnectTimeoutMs,
          };

      final directNodes = switch (engine) {
        VpnCoreEngine.globalReality => globalNodes,
        VpnCoreEngine.emergencyNodes => emergencyNodes,
        _ => const <EmergencyRescueNode>[],
      };

      if (engine == VpnCoreEngine.globalReality ||
          engine == VpnCoreEngine.emergencyNodes) {
        for (final directNode in directNodes) {
          if (_cancelled) {
            throw const VpnOrchestrationAbortException(
              errorCode: VpnErrorCode.none,
              reason: 'Connection attempt cancelled by user.',
            );
          }
          onAttemptingDirectNode?.call(engine, directNode);
          final effectiveMtu = customMtu != null
              ? customMtu.clamp(1280, 1400)
              : engine.defaultMtu;
          final singboxJson = SingBoxConfigBuilder.buildJson(
            SingBoxConfigInput(
              emergencyNode: directNode,
              smartRouteEnabled: smartRouteEnabled,
              geoipIrRulePath: geoipIrRulePath,
              geositeIrRulePath: geositeIrRulePath,
              allowIpv6: allowIpv6,
              captureIpv6InTun: captureIpv6InTun,
              mtu: effectiveMtu,
              inboundMode: inboundMode,
              localProxyPort: localProxyPort,
              loopbackMixedPort: loopbackMixedPort,
              tunInterfaceName: tunInterfaceName,
              strictRoute: strictRoute,
              processNamesBypass: processNamesBypass,
              dnsServer: dnsServer,
              clashApiPort: clashApiPort,
              splitTunnelingEnabled: splitTunnelingEnabled,
              splitTunnelingMode: splitTunnelingMode,
              splitTunnelingApps: splitTunnelingApps,
              splitTunnelingDomains: splitTunnelingDomains,
              splitTunnelingIps: splitTunnelingIps,
              splitTunnelingExcludeLan: splitTunnelingExcludeLan,
              handleAppsInPlatformVpn: handleAppsInPlatformVpn,
            ),
          );
          try {
            final outcome = await startTransport(
              engine: engine,
              singboxConfigJson: singboxJson,
              hevSocks5Yaml: '',
              socksPort: 0,
              mtu: effectiveMtu,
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
        continue;
      }

      final effectiveMtu = customMtu != null
          ? customMtu.clamp(1280, 1400)
          : engine.defaultMtu;

      final singboxJson = SingBoxConfigBuilder.buildJson(
        SingBoxConfigInput(
          socksPort: socksPort,
          smartRouteEnabled: smartRouteEnabled,
          geoipIrRulePath: geoipIrRulePath,
          geositeIrRulePath: geositeIrRulePath,
          allowIpv6: allowIpv6,
          captureIpv6InTun: captureIpv6InTun,
          mtu: effectiveMtu,
          inboundMode: inboundMode,
          localProxyPort: localProxyPort,
          loopbackMixedPort: loopbackMixedPort,
          tunInterfaceName: tunInterfaceName,
          strictRoute: strictRoute,
          processNamesBypass: processNamesBypass,
          dnsServer: dnsServer,
          clashApiPort: clashApiPort,
          splitTunnelingEnabled: splitTunnelingEnabled,
          splitTunnelingMode: splitTunnelingMode,
          splitTunnelingApps: splitTunnelingApps,
          splitTunnelingDomains: splitTunnelingDomains,
          splitTunnelingIps: splitTunnelingIps,
          splitTunnelingExcludeLan: splitTunnelingExcludeLan,
          handleAppsInPlatformVpn: handleAppsInPlatformVpn,
        ),
      );

      final hevYaml = SingBoxConfigBuilder.buildHevSocks5Yaml(
        socksPort: socksPort,
        mtu: effectiveMtu,
        allowIpv6: allowIpv6,
      );

      try {
        final outcome = await startTransport(
          engine: engine,
          singboxConfigJson: singboxJson,
          hevSocks5Yaml: hevYaml,
          socksPort: socksPort,
          mtu: effectiveMtu,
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
