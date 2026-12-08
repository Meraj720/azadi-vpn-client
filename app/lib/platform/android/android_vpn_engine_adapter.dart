import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/vpn/core_orchestrator.dart';
import '../../core/vpn/geo_rules_updater_service.dart';
import '../../core/vpn/singbox_config_builder.dart';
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
    CoreOrchestrator? orchestrator,
    this.onClashApiPort,
    this.onLoopbackProxyPort,
    this.onMasqueVariantSucceeded,
    this.onInfoLog,
    this.onWarningLog,
    this.onDiagnosticLog,
  })  : _readRemoteConfig = readRemoteConfig ?? RemoteConfigPayload.defaults,
        _orchestrator = orchestrator ?? CoreOrchestrator();

  final AndroidVpnBridge bridge;
  final AppSettings Function() readSettings;
  final RemoteConfigPayload Function() _readRemoteConfig;
  final CoreOrchestrator _orchestrator;

  final void Function(int port)? onClashApiPort;
  final void Function(int? port)? onLoopbackProxyPort;
  final void Function(String variant)? onMasqueVariantSucceeded;
  final void Function(String message)? onInfoLog;
  final void Function(String message)? onWarningLog;
  final void Function(String message)? onDiagnosticLog;

  bool _isStopping = false;
  bool _inConnect = false;
  bool _forceGatewayRescan = false;
  int? _activeLoopbackProxyPort;

  @override
  bool get isConfigured => true;

  @override
  void prepareGatewayRescan() {
    _forceGatewayRescan = true;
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
        return event.status != 'diagnostic';
      }).map(_toEngineUpdate);

  @override
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus() async {
    if (_inConnect) return null;
    final event = await bridge.getVpnStatus();
    if (event == null || event.status == 'diagnostic') return null;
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
    final errorCode = _mapNativeErrorCode(event.errorCode);
    return VpnEngineStatusUpdate(
      status: status,
      activeTransport: event.transportLabel,
      latencyMs: event.latencyMs,
      errorCode: errorCode,
      isReconnecting: event.isReconnecting,
      connectedSinceEpochMs: event.connectedSinceEpochMs,
    );
  }

  @override
  Future<int?> measureLiveLatencyMs() async {
    final port = _activeLoopbackProxyPort;
    if (_isStopping ||
        _inConnect ||
        port == null ||
        port <= 0 ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    return Socks5HealthProber.measureWarmTunnelLatencyMs(
      socksPort: port,
      isTunMode: false,
    );
  }

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async {
    final port = _activeLoopbackProxyPort;
    if (_isStopping ||
        _inConnect ||
        port == null ||
        port <= 0 ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return false;
    }
    final rtt = await Socks5HealthProber.probeViaSocks5(
      socksPort: port,
      timeoutMs: allowLongerTimeout ? 7000 : 4000,
    );
    return rtt != null;
  }

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    _isStopping = false;
    _inConnect = true;
    _activeLoopbackProxyPort = null;
    onLoopbackProxyPort?.call(null);
    final forceRescan = _forceGatewayRescan;
    _forceGatewayRescan = false;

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

      final sdkInt = await bridge.getAndroidSdkInt();
      final bundledRules = await bridge.prepareRuleSets();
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
      final routing = EffectiveRemoteRouting.resolve(
        settings: settings,
        remoteConfig: remoteConfig,
      );

      final routingPlan = await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
        settings: settings,
        remoteConfig: remoteConfig,
        routing: routing,
      );
      final resolvedPriority = routingPlan.priorityKeys;
      final resolvedGlobalNodes = routingPlan.globalNodes;

      final allowIpv6 = settings.ipPreference != AetherIpPreference.v4;
      final sanitizedAndroidApps = VpnOptionValidators.sanitizeAndroidPackageNames(
        settings.splitTunnelingApps,
      );
      final preferredVariant = forceRescan
          ? 'quic'
          : settings.lastSuccessfulMasqueVariant;

      onInfoLog?.call(
        'Android connect plan: mode=${settings.routeMode.storageKey}, chain=${resolvedPriority.join("->")}, mtu=${settings.customMtu}, dns=${routing.dnsServer}, ipv6=$allowIpv6, rules=${resolvedRules.usedUpdated ? "updated" : "bundled"}',
      );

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
        customMtu: settings.customMtu,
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
        onAttemptingEngine: (engine) => onProgress?.call(engine.displayName),
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          try {
            final result = await bridge.connectCore(
              engineKey: engine.remoteKey,
              singboxConfigJson: singboxConfigJson,
              hevSocks5Yaml: hevSocks5Yaml,
              socksPort: socksPort,
              mtu: mtu,
              allowIpv6: allowIpv6,
              connectTimeoutMs: connectTimeoutMs,
              probeTimeoutMs: EndpointConstants.healthProbeTimeoutMs,
              smartRouteEnabled: routing.smartRouteEnabled,
              aetherProtocol: settings.aetherProtocol.storageKey,
              exitCountryCode: settings.exitCountryCode,
              scanMode: settings.aetherScanMode.cliValue,
              dpiNoise: settings.dpiNoise.cliValue,
              tlsFragmentEnabled: settings.tlsFragmentEnabled,
              tlsFragmentSize: settings.tlsFragmentSize,
              tlsFragmentDelay: settings.tlsFragmentDelay,
              echEnabled: settings.echEnabled,
              ipPreference: settings.ipPreference.cliValue,
              upstreamProxyUrl: settings.upstreamProxyUrl,
              preferredMasqueVariant: preferredVariant,
              forceGatewayRescan: forceRescan,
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
              onMasqueVariantSucceeded?.call(
                activeVariant == 'mim_h2' ? 'h2' : activeVariant,
              );
            }
            if (result.clashApiPort > 0) {
              onClashApiPort?.call(result.clashApiPort);
            }
            if (result.loopbackProxyPort > 0) {
              _activeLoopbackProxyPort = result.loopbackProxyPort;
              onLoopbackProxyPort?.call(result.loopbackProxyPort);
            }
            return CoreAttemptOutcome(
              engine: engine,
              transportLabel: result.transportLabel,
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

      return VpnConnectResult(
        transportLabel: outcome.transportLabel,
        latencyMs: outcome.latencyMs,
      );
    } finally {
      _inConnect = false;
    }
  }

  @override
  Future<void> cancelConnect() async {
    _isStopping = true;
    _activeLoopbackProxyPort = null;
    onLoopbackProxyPort?.call(null);
    _orchestrator.cancel();
    await bridge.cancelConnecting();
  }

  @override
  Future<void> disconnect() async {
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
      'HANDSHAKE_TIMEOUT' || 'PROBE_TIMEOUT' => VpnErrorCode.handshakeTimeout,
      _ => VpnErrorCode.handshakeTimeout,
    };
  }
}

final androidVpnBridgeProvider = Provider<AndroidVpnBridge>((ref) {
  return AndroidVpnBridge();
});
