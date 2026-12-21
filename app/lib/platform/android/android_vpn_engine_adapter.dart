import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/vpn/aether_launch_config.dart';
import '../../core/vpn/aether_quick_reconnect_manager.dart';
import '../../core/vpn/core_orchestrator.dart';
import '../../core/vpn/geo_rules_updater_service.dart';
import '../../core/vpn/singbox_config_builder.dart';
import '../../core/vpn/smart_connect_engine.dart';
import '../../core/vpn/socks5_health_prober.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import 'android_vpn_bridge.dart';

/// Bridges Azadi VPN's cross-platform `VpnController` to Android's Kotlin
/// `AzadiVpnService` via `AndroidVpnBridge` and `CoreOrchestrator`.
class AndroidVpnEngineAdapter
    implements
        VpnEngineAdapter,
        LiveLatencyMeasurableAdapter,
        SmartReconnectCapableAdapter,
        StatusHydratableAdapter {
  AndroidVpnEngineAdapter({
    required this.bridge,
    required this.readSettings,
    RemoteConfigPayload Function()? readRemoteConfig,
    this.readRemoteConfigDiagnostic,
    CoreOrchestrator? orchestrator,
    AetherQuickReconnectManager? quickReconnectManager,
    SmartConnectEngine? smartConnectEngine,
    this.onClashApiPort,
    this.onLoopbackProxyPort,
    this.onMasqueVariantSucceeded,
    this.onInfoLog,
    this.onWarningLog,
    this.onDiagnosticLog,
    this.onTileConnectRequested,
  })  : _readRemoteConfig = readRemoteConfig ?? RemoteConfigPayload.defaults,
        _orchestrator = orchestrator ?? CoreOrchestrator(),
        _quickReconnectManager =
            quickReconnectManager ?? AetherQuickReconnectManager(),
        _smartConnectEngine = smartConnectEngine ?? SmartConnectEngine();

  final AndroidVpnBridge bridge;
  final AppSettings Function() readSettings;
  final RemoteConfigPayload Function() _readRemoteConfig;
  final String? Function()? readRemoteConfigDiagnostic;
  final CoreOrchestrator _orchestrator;
  final AetherQuickReconnectManager _quickReconnectManager;
  final SmartConnectEngine _smartConnectEngine;

  final void Function(int port)? onClashApiPort;
  final void Function(int? port)? onLoopbackProxyPort;
  final void Function(String variant)? onMasqueVariantSucceeded;
  final void Function(String message)? onInfoLog;
  final void Function(String message)? onWarningLog;
  final void Function(String message)? onDiagnosticLog;
  final void Function()? onTileConnectRequested;

  bool _isStopping = false;
  bool _inConnect = false;
  int _connectGeneration = 0;
  bool _forceGatewayRescan = false;
  int? _activeLoopbackProxyPort;

  @override
  bool get isConfigured => true;

  @override
  void prepareGatewayRescan() {
    _forceGatewayRescan = true;
    _quickReconnectManager.requestFullScan();
  }

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => bridge.statusEvents
          .where((event) {
        final diag = event.diagnosticMessage?.trim();
        if (diag != null && diag.isNotEmpty) {
          switch (event.diagnosticLevel) {
            case 'info':
            case 'debug':
              onInfoLog?.call(diag);
            case 'warn':
              onWarningLog?.call(diag);
            default:
              onDiagnosticLog?.call(diag);
          }
        }
        if (event.status == 'tile_connect_request') {
          onTileConnectRequested?.call();
          return false;
        }
        return event.status != 'diagnostic';
      }).map(_toEngineUpdate);

  @override
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus() async {
    if (_inConnect) return null;
    final event = await bridge.getVpnStatus();
    if (event == null ||
        event.status == 'diagnostic' ||
        event.status == 'tile_connect_request') {
      return null;
    }
    return _toEngineUpdate(event);
  }

  VpnEngineStatusUpdate _toEngineUpdate(AndroidVpnStatusEvent event) {
    final status = switch (event.status) {
      'connecting' => VpnConnectionStatus.connecting,
      'connected' => VpnConnectionStatus.connected,
      'error' => VpnConnectionStatus.error,
      _ => VpnConnectionStatus.idle,
    };
    if (status == VpnConnectionStatus.connected ||
        status == VpnConnectionStatus.connecting) {
      _isStopping = false;
      final clashPort = event.clashApiPort;
      if (clashPort != null && clashPort > 0) {
        onClashApiPort?.call(clashPort);
      }
      final loopbackPort = event.loopbackProxyPort;
      if (loopbackPort != null && loopbackPort > 0) {
        _activeLoopbackProxyPort = loopbackPort;
        onLoopbackProxyPort?.call(loopbackPort);
      }
    } else {
      _activeLoopbackProxyPort = null;
      onLoopbackProxyPort?.call(null);
    }
    final isHandoffFailure = event.errorCode == 'NETWORK_HANDOFF_FAILED';
    final errorCode = _mapNativeErrorCode(event.errorCode);
    final warpStage = _mapNativeWarpStage(event.warpStage, status);
    return VpnEngineStatusUpdate(
      status: status,
      activeTransport: event.transportLabel,
      latencyMs: event.latencyMs,
      errorCode: errorCode,
      warpStage: warpStage,
      isReconnecting: event.isReconnecting,
      forceGatewayRescan: isHandoffFailure,
      connectedSinceEpochMs: event.connectedSinceEpochMs,
      totalDownloadBytes: event.totalDownloadBytes,
      totalUploadBytes: event.totalUploadBytes,
    );
  }

  static WarpConnectionStage _mapNativeWarpStage(
    String? raw,
    VpnConnectionStatus status,
  ) {
    return switch (raw) {
      'scanning_endpoints' => WarpConnectionStage.scanningEndpoints,
      'quick_reconnecting' => WarpConnectionStage.quickReconnecting,
      'connected' => WarpConnectionStage.connected,
      'failed' => WarpConnectionStage.failed,
      _ => switch (status) {
          VpnConnectionStatus.idle => WarpConnectionStage.none,
          _ => WarpConnectionStage.none,
        },
    };
  }

  @override
  Future<int?> measureLiveLatencyMs() async {
    if (_isStopping ||
        _inConnect ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    var port = _activeLoopbackProxyPort;
    if (port == null || port <= 0) {
      final status = await bridge.getVpnStatus();
      final nativePort = status?.loopbackProxyPort;
      if (nativePort != null && nativePort > 0) {
        port = nativePort;
        _activeLoopbackProxyPort = nativePort;
        onLoopbackProxyPort?.call(nativePort);
      }
    }
    if (port == null || port <= 0) {
      return null;
    }
    return Socks5HealthProber.measureWarmTunnelLatencyMs(
      socksPort: port,
      isTunMode: false,
    );
  }

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async {
    if (_isStopping ||
        _inConnect ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    var port = _activeLoopbackProxyPort;
    if (port == null || port <= 0) {
      final status = await bridge.getVpnStatus();
      final nativePort = status?.loopbackProxyPort;
      if (nativePort != null && nativePort > 0) {
        port = nativePort;
        _activeLoopbackProxyPort = nativePort;
        onLoopbackProxyPort?.call(nativePort);
      }
    }
    if (port == null || port <= 0) {
      return false;
    }
    final fastHttpRtt = await Socks5HealthProber.probeWarmHttp1RttViaSocks5(
      socksPort: port,
      timeoutMs: allowLongerTimeout ? 5000 : 3500,
    );
    if (fastHttpRtt != null) {
      return true;
    }
    final rtt = await Socks5HealthProber.probeViaSocks5(
      socksPort: port,
      timeoutMs: allowLongerTimeout ? 7000 : 5000,
    );
    return rtt != null;
  }

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    final myGen = ++_connectGeneration;
    _isStopping = false;
    _orchestrator.resetCancellation();
    _inConnect = true;
    _activeLoopbackProxyPort = null;
    onLoopbackProxyPort?.call(null);
    final forceRescan = _forceGatewayRescan;
    _forceGatewayRescan = false;
    bool isStale() =>
        _connectGeneration != myGen || _orchestrator.isCancelled || _isStopping;

    try {
      final settings = readSettings();
      if (!settings.vpnDisclosureAccepted) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.disclosureDeclined,
          reason: 'Google Play VPN consent disclosure has not been accepted.',
        );
      }

      var granted = await bridge.hasVpnPermission();
      if (!granted) {
        granted = await bridge.requestVpnPermission();
      }
      if (!granted) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.vpnPermissionDenied,
          reason: 'Android VpnService permission was denied by the user.',
        );
      }

      // Request Android 13+ notification permission silently; never block VPN if denied.
      await bridge.requestPostNotificationsIfNeeded();
      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }

      final sdkInt = await bridge.getAndroidSdkInt();
      final bundledRules = await bridge.prepareRuleSets();
      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }
      final resolvedRules = await GeoRulesUpdaterService.resolveAndroidRules(
        bundledGeoipPath: bundledRules.geoipIrPath,
        bundledGeositePath: bundledRules.geositeIrPath,
      );

      if (settings.smartRouteEnabled &&
          (resolvedRules.geoipPath.isEmpty ||
              resolvedRules.geositePath.isEmpty)) {
        onWarningLog?.call(
          'Smart Route rule-sets (.srs) were not found; using .ir suffix & LAN bypass fallback.',
        );
      }

      final remoteConfig = _readRemoteConfig();
      final warpProfile = remoteConfig.warpProfile;
      final routing = EffectiveRemoteRouting.resolve(
        settings: settings,
        remoteConfig: remoteConfig,
      );

      final usesAetherInChain = routing.priorityKeys.any(
            (k) =>
                k == VpnCoreEngine.aetherMasque.remoteKey ||
                k == VpnCoreEngine.aetherWireGuard.remoteKey,
          ) ||
          (settings.routeMode == AzadiRouteMode.smartConnect &&
              (remoteConfig.smartConnectPriority.isEmpty ||
                  remoteConfig.smartConnectPriority.contains('warp')));
      var effectiveForceRescan = forceRescan || !warpProfile.quickReconnect;
      if (usesAetherInChain) {
        final invalidated = await _quickReconnectManager.prepareBeforeConnect(
          invalidateCache: () async {
            await bridge.invalidateAetherCache();
          },
        );
        if (invalidated) {
          effectiveForceRescan = true;
          onWarningLog?.call(
            'Cleared WARP quick-reconnect cache due to network change or recent failures; scanning fresh.',
          );
        }
      }

      // Only treat WARP as warm when an actual `aether-*-lastconn.toml` file
      // exists on Android storage; otherwise Cold-Start WARP gets >=20s budget.
      final hasWarmCacheOnDisk = !effectiveForceRescan &&
          warpProfile.quickReconnect &&
          (await bridge.hasAetherQuickReconnectCache());

      final isAutoSmartConnect =
          settings.routeMode == AzadiRouteMode.smartConnect &&
              (settings.preferredRelayId.trim().isEmpty ||
                  settings.preferredRelayId.trim() == 'auto');
      final SmartConnectPlan? smartPlan = isAutoSmartConnect
          ? await EffectiveRemoteRouting.resolveSmartConnectPlan(
              settings: settings,
              remoteConfig: remoteConfig,
              routing: routing,
              smartConnectEngine: _smartConnectEngine,
              hasWarmWarpCache: hasWarmCacheOnDisk,
              onWarningLog: onWarningLog,
            )
          : null;
      final routingPlan = smartPlan != null
          ? (
              priorityKeys: smartPlan.priorityKeys,
              globalNodes: smartPlan.orderedGlobalNodes,
            )
          : await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
              settings: settings,
              remoteConfig: remoteConfig,
              routing: routing,
              smartConnectEngine: _smartConnectEngine,
              hasWarmWarpCache: hasWarmCacheOnDisk,
              onWarningLog: onWarningLog,
              remoteConfigDiagnostic: readRemoteConfigDiagnostic?.call(),
            );
      final resolvedPriority = routingPlan.priorityKeys;
      final resolvedGlobalNodes = routingPlan.globalNodes;

      final currentNetworkKey =
          smartPlan?.networkKey ?? await _smartConnectEngine.readCurrentNetworkKey();
      final allowIpv6 = settings.ipPreference != AetherIpPreference.v4;
      final sanitizedAndroidApps = VpnOptionValidators.sanitizeAndroidPackageNames(
        settings.splitTunnelingApps,
      );
      final preferredVariant = AetherLaunchBuilder.resolvePreferredMasqueVariant(
        warpProfile: warpProfile,
        networkPreferredVariant: _smartConnectEngine
            .getPreferredMasqueVariantForNetwork(currentNetworkKey),
        forceGatewayRescan: effectiveForceRescan,
      );
      final effectiveMtu = AetherLaunchBuilder.resolveEffectiveMtu(
        settings: settings,
        warpProfile: warpProfile,
      );
      final safeProto = AetherLaunchBuilder.resolveSafeProtocol(
        engine: VpnCoreEngine.aetherMasque,
        settings: settings,
      );
      // Do NOT OR warpProfile.fragment.enabled here: clean HTTP/2 (`h2`) runs
      // unfragmented first; Kotlin adds --fragment automatically on `h2_frag`.
      final effectiveFragmentEnabled = settings.tlsFragmentEnabled;
      final effectiveFragSize = settings.tlsFragmentEnabled
          ? settings.tlsFragmentSize
          : warpProfile.fragment.length;
      final effectiveFragDelay = settings.tlsFragmentEnabled
          ? settings.tlsFragmentDelay
          : warpProfile.fragment.intervalMs;
      final effectiveSni =
          AetherLaunchBuilder.sanitizeMasqueSni(warpProfile.masqueSni);

      onInfoLog?.call(
        'Android connect plan: mode=${settings.routeMode.storageKey}, chain=${resolvedPriority.join("->")}, masquePref=$preferredVariant, mtu=$effectiveMtu, sni=$effectiveSni, dns=${routing.dnsServer}, ipv6=$allowIpv6, rules=${resolvedRules.usedUpdated ? "updated" : "bundled"}',
      );

      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }
      final outcome = await _orchestrator.connectWithFallback(
        androidSdkInt: sdkInt,
        smartRouteEnabled: routing.smartRouteEnabled,
        geoipIrRulePath: resolvedRules.geoipPath,
        geositeIrRulePath: resolvedRules.geositePath,
        emergencyNodes: routing.emergencyNodes,
        globalNodes: resolvedGlobalNodes,
        customPriorityKeys: resolvedPriority,
        dnsServer: routing.dnsServer,
        clashApiPort: EndpointConstants.clashApiPort,
        customMtu: effectiveMtu,
        allowIpv6: allowIpv6,
        captureIpv6InTun: true,
        loopbackMixedPort: 18192,
        splitTunnelingEnabled: settings.splitTunnelingEnabled,
        splitTunnelingMode: settings.splitTunnelingMode,
        splitTunnelingApps: sanitizedAndroidApps,
        splitTunnelingDomains: settings.splitTunnelingDomains,
        splitTunnelingIps: settings.splitTunnelingIps,
        splitTunnelingExcludeLan: settings.splitTunnelingExcludeLan,
        handleAppsInPlatformVpn: true,
        smartConnectPlan: smartPlan,
        onAttemptingEngine: (engine) => onProgress?.call(engine.displayName),
        onAttemptingDirectNode: (engine, node) {
          final label = engine == VpnCoreEngine.globalReality
              ? (node.isVlessCdn ? 'VLESS + CDN' : 'VLESS + Reality')
              : engine.displayName;
          onProgress?.call(label);
        },
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          final isWarpEngine = engine == VpnCoreEngine.aetherMasque ||
              engine == VpnCoreEngine.aetherWireGuard;
          final isVlessCdn = engine == VpnCoreEngine.globalReality &&
              SingBoxConfigBuilder.isVlessCdnConfigJson(singboxConfigJson);
          final effectiveConnectTimeoutMs =
              isWarpEngine && !hasWarmCacheOnDisk && connectTimeoutMs < 20000
                  ? 20000
                  : connectTimeoutMs;
          try {
            final protoKey = engine == VpnCoreEngine.aetherWireGuard
                ? AetherProtocol.wireguard.storageKey
                : safeProto.storageKey;
            final result = await bridge.connectCore(
              engineKey: engine.remoteKey,
              singboxConfigJson: singboxConfigJson,
              hevSocks5Yaml: hevSocks5Yaml,
              socksPort: socksPort,
              mtu: mtu,
              allowIpv6: allowIpv6,
              connectTimeoutMs: effectiveConnectTimeoutMs,
              probeTimeoutMs: EndpointConstants.healthProbeTimeoutMs,
              smartRouteEnabled: routing.smartRouteEnabled,
              aetherProtocol: protoKey,
              exitCountryCode: settings.exitCountryCode,
              scanMode: settings.aetherScanMode.cliValue,
              dpiNoise: warpProfile.enableNoize
                  ? settings.dpiNoise.cliValue
                  : 'off',
              tlsFragmentEnabled: effectiveFragmentEnabled,
              tlsFragmentSize: effectiveFragSize,
              tlsFragmentDelay: effectiveFragDelay,
              echEnabled: settings.echEnabled,
              ipPreference: settings.ipPreference.cliValue,
              upstreamProxyUrl: settings.upstreamProxyUrl,
              preferredMasqueVariant: preferredVariant,
              forceGatewayRescan: effectiveForceRescan,
              masqueSni: effectiveSni,
              enableQuicV2Opener: warpProfile.enableQuicV2Opener,
              enableH2Fallback: warpProfile.enableH2Fallback,
              enableNoize: warpProfile.enableNoize,
              quickReconnect: warpProfile.quickReconnect,
              cleanWarpEndpoint: routing.cleanWarpEndpoint,
              splitTunnelingEnabled: settings.splitTunnelingEnabled,
              splitTunnelingMode: VpnOptionValidators.normalizeSplitTunnelingMode(
                settings.splitTunnelingMode,
              ),
              splitTunnelingApps: sanitizedAndroidApps,
            );
            final activeVariant = result.activeVariant;
            if (activeVariant != null &&
                activeVariant.isNotEmpty &&
                engine == VpnCoreEngine.aetherMasque) {
              final normalizedVariant =
                  activeVariant == 'mim_h2' ? 'h2' : activeVariant;
              await _smartConnectEngine.recordWinningMasqueVariant(
                networkKey: currentNetworkKey,
                variant: normalizedVariant,
              );
              onMasqueVariantSucceeded?.call(normalizedVariant);
            }
            if (result.clashApiPort > 0) {
              onClashApiPort?.call(result.clashApiPort);
            }
            if (result.loopbackProxyPort > 0) {
              _activeLoopbackProxyPort = result.loopbackProxyPort;
              onLoopbackProxyPort?.call(result.loopbackProxyPort);
            }
            final resolvedLabel = isVlessCdn
                ? 'VLESS + CDN'
                : result.transportLabel;
            return CoreAttemptOutcome(
              engine: engine,
              transportLabel: resolvedLabel,
              latencyMs: result.latencyMs,
              usedHevFallback: result.usedHevFallback,
            );
          } on AndroidVpnBridgeException catch (e) {
            final diag = e.diagnosticMessage?.trim();
            if (diag != null && diag.isNotEmpty) {
              onDiagnosticLog?.call(diag);
            }
            if (e.code == 'CANCELLED') {
              throw const VpnOrchestrationAbortException(
                errorCode: VpnErrorCode.none,
                reason: 'Connection attempt cancelled by user.',
              );
            }
            if (isWarpEngine) {
              final tripped = await _quickReconnectManager.recordHandshakeFailure(
                invalidateCache: () async {
                  await bridge.invalidateAetherCache();
                },
              );
              if (tripped) {
                effectiveForceRescan = true;
                onWarningLog?.call(
                  '2 consecutive WARP handshake failures within 5s; invalidated quick-reconnect cache.',
                );
              }
            }
            if (e.code == 'PERMISSION_DENIED') {
              throw VpnOrchestrationAbortException(
                errorCode: VpnErrorCode.vpnPermissionDenied,
                reason: e.message,
              );
            }
            if (e.code == 'NETWORK_UNAVAILABLE') {
              throw VpnOrchestrationAbortException(
                errorCode: VpnErrorCode.networkUnavailable,
                reason: e.message,
              );
            }
            rethrow;
          }
        },
      );

      final connectedWarp = outcome.engine == VpnCoreEngine.aetherMasque ||
          outcome.engine == VpnCoreEngine.aetherWireGuard;
      if (connectedWarp) {
        await _quickReconnectManager.recordHandshakeSuccess();
      }
      if (smartPlan != null) {
        final wonTransport = connectedWarp
            ? SmartConnectTransport.warp
            : (resolvedGlobalNodes.any((n) => n.isVlessCdn) &&
                    outcome.transportLabel.toLowerCase().contains('cdn')
                ? SmartConnectTransport.globalCdn
                : SmartConnectTransport.globalReality);
        await _smartConnectEngine.recordWinningTransport(
          networkKey: smartPlan.networkKey,
          transport: wonTransport,
        );
      }

      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }
      return VpnConnectResult(
        transportLabel: outcome.transportLabel,
        latencyMs: outcome.latencyMs,
        warpStage: connectedWarp
            ? WarpConnectionStage.connected
            : WarpConnectionStage.none,
      );
    } finally {
      if (_connectGeneration == myGen) {
        _inConnect = false;
      }
    }
  }

  @override
  Future<void> cancelConnect() async {
    ++_connectGeneration;
    _isStopping = true;
    _activeLoopbackProxyPort = null;
    onLoopbackProxyPort?.call(null);
    _orchestrator.cancel();
    await bridge.cancelConnecting();
  }

  @override
  Future<void> disconnect() async {
    ++_connectGeneration;
    _isStopping = true;
    _activeLoopbackProxyPort = null;
    onLoopbackProxyPort?.call(null);
    _orchestrator.cancel();
    await bridge.disconnect();
  }

  static VpnErrorCode _mapNativeErrorCode(String? code) {
    return switch (code) {
      'PERMISSION_DENIED' => VpnErrorCode.vpnPermissionDenied,
      'NETWORK_UNAVAILABLE' => VpnErrorCode.networkUnavailable,
      'CORE_UNAVAILABLE' => VpnErrorCode.coreEngineNotConnected,
      'NETWORK_HANDOFF_FAILED' ||
      'HANDSHAKE_TIMEOUT' ||
      'PROBE_TIMEOUT' =>
        VpnErrorCode.handshakeTimeout,
      _ => VpnErrorCode.handshakeTimeout,
    };
  }
}

final androidVpnBridgeProvider = Provider<AndroidVpnBridge>((ref) {
  return AndroidVpnBridge();
});
