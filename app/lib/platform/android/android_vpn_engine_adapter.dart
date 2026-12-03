import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/remote_config/global_node_loader.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/vpn/core_orchestrator.dart';
import '../../core/vpn/singbox_config_builder.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import 'android_vpn_bridge.dart';

/// Bridges Azadi VPN's cross-platform `VpnController` to Android's Kotlin
/// `AzadiVpnService` via `AndroidVpnBridge` and `CoreOrchestrator`.
class AndroidVpnEngineAdapter implements VpnEngineAdapter {
  AndroidVpnEngineAdapter({
    required AndroidVpnBridge bridge,
    required AppSettings Function() readSettings,
    RemoteConfigPayload Function()? readRemoteConfig,
    CoreOrchestrator? orchestrator,
  }) : this._internal(
          bridge,
          readSettings,
          readRemoteConfig ?? RemoteConfigPayload.defaults,
          orchestrator ?? CoreOrchestrator(),
        );

  AndroidVpnEngineAdapter._internal(
    this._bridge,
    this._readSettings,
    this._readRemoteConfig,
    this._orchestrator,
  );

  final AndroidVpnBridge _bridge;
  final AppSettings Function() _readSettings;
  final RemoteConfigPayload Function() _readRemoteConfig;
  final CoreOrchestrator _orchestrator;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates =>
      _bridge.statusEvents.map((event) {
        final status = switch (event.status) {
          'connecting' => VpnConnectionStatus.connecting,
          'connected' => VpnConnectionStatus.connected,
          'error' => VpnConnectionStatus.error,
          _ => VpnConnectionStatus.idle,
        };
        final errorCode = _mapNativeErrorCode(event.errorCode);
        return VpnEngineStatusUpdate(
          status: status,
          activeTransport: event.transportLabel,
          latencyMs: event.latencyMs,
          errorCode: errorCode,
          isReconnecting: event.isReconnecting,
        );
      });

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    final settings = _readSettings();
    if (!settings.vpnDisclosureAccepted) {
      throw const VpnOrchestrationAbortException(
        errorCode: VpnErrorCode.disclosureDeclined,
        reason: 'Google Play VPN consent disclosure has not been accepted.',
      );
    }

    var granted = await _bridge.hasVpnPermission();
    if (!granted) {
      granted = await _bridge.requestVpnPermission();
    }
    if (!granted) {
      throw const VpnOrchestrationAbortException(
        errorCode: VpnErrorCode.vpnPermissionDenied,
        reason: 'Android VpnService permission was denied by the user.',
      );
    }

    // Request Android 13+ notification permission silently; never block VPN if denied.
    await _bridge.requestPostNotificationsIfNeeded();

    final sdkInt = await _bridge.getAndroidSdkInt();
    final rules = await _bridge.prepareRuleSets();
    final remoteConfig = _readRemoteConfig();
    final routing = EffectiveRemoteRouting.resolve(
      settings: settings,
      remoteConfig: remoteConfig,
    );

    final isGlobalRealityMode =
        settings.routeMode == AzadiRouteMode.globalReality &&
            !settings.preferredRelayId.startsWith('emergency:');
    var resolvedPriority = routing.priorityKeys;
    var resolvedGlobalNodes = const <EmergencyRescueNode>[];
    if (isGlobalRealityMode) {
      resolvedGlobalNodes = await GlobalNodeLoader.resolveGlobalRealityNodes(
        remoteConfig: remoteConfig,
      );
      if (resolvedGlobalNodes.isEmpty) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.globalNodeUnavailable,
          reason:
              'Global VLESS + Reality node is not configured yet in remote config.',
        );
      }
      resolvedPriority = const <String>['global_reality'];
    }

    final outcome = await _orchestrator.connectWithFallback(
      androidSdkInt: sdkInt,
      smartRouteEnabled: routing.smartRouteEnabled,
      geoipIrRulePath: rules.geoipIrPath,
      geositeIrRulePath: rules.geositeIrPath,
      emergencyNodes: routing.emergencyNodes,
      globalNodes: resolvedGlobalNodes,
      customPriorityKeys: resolvedPriority,
      dnsServer: routing.dnsServer,
      clashApiPort: EndpointConstants.clashApiPort,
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
          final result = await _bridge.connectCore(
            engineKey: engine.remoteKey,
            singboxConfigJson: singboxConfigJson,
            hevSocks5Yaml: hevSocks5Yaml,
            socksPort: socksPort,
            mtu: mtu,
            torBridges: const <String>[],
            connectTimeoutMs: connectTimeoutMs,
            probeTimeoutMs: EndpointConstants.healthProbeTimeoutMs,
            smartRouteEnabled: routing.smartRouteEnabled,
            cleanWarpEndpoint: routing.cleanWarpEndpoint,
          );
          return CoreAttemptOutcome(
            engine: engine,
            transportLabel: result.transportLabel,
            latencyMs: result.latencyMs,
            usedHevFallback: result.usedHevFallback,
          );
        } on AndroidVpnBridgeException catch (e) {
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
  }

  @override
  Future<void> cancelConnect() async {
    _orchestrator.cancel();
    await _bridge.cancelConnecting();
  }

  @override
  Future<void> disconnect() async {
    _orchestrator.cancel();
    await _bridge.disconnect();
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
