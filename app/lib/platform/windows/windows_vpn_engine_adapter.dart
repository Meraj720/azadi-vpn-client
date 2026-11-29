import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/vpn/core_orchestrator.dart';
import '../../core/vpn/singbox_config_builder.dart';
import '../../core/vpn/vpn_controller.dart';
import '../../core/vpn/vpn_state.dart';
import 'socks5_health_prober.dart';
import 'windows_service_pipe_client.dart';
import 'windows_system_proxy_manager.dart';
import 'windows_user_proxy_runner.dart';

/// Bridges Azadi VPN's cross-platform `VpnController` to Windows' three
/// connection modes:
/// - `TUN` (default): `AzadiVpnService.exe` + `Wintun` via ACL-hardened Named Pipe
/// - `System Proxy` / `Local Proxy`: unprivileged `sing-box.exe` + WinINET guard
class WindowsVpnEngineAdapter implements VpnEngineAdapter {
  WindowsVpnEngineAdapter({
    required this.pipeClient,
    required this.proxyManager,
    required this.readSettings,
    RemoteConfigPayload Function()? readRemoteConfig,
    CoreOrchestrator? orchestrator,
  })  : _readRemoteConfig = readRemoteConfig ?? RemoteConfigPayload.defaults,
        _orchestrator = orchestrator ?? CoreOrchestrator() {
    _userProxyRunner = WindowsUserProxyRunner(
      proxyManager: proxyManager,
      onUnexpectedExit: (code) {
        if (_isStopping || _inConnect || !_connectedInUserProxy) return;
        _connectedInUserProxy = false;
        _emitStatus(
          VpnEngineStatusUpdate(
            status: VpnConnectionStatus.error,
            errorCode: _mapErrorCode(code),
          ),
        );
      },
    );
  }

  static const String _envPsiphonChannel = String.fromEnvironment(
    'AZADI_PSIPHON_PROPAGATION_CHANNEL_ID',
  );
  static const String _envPsiphonSponsor = String.fromEnvironment(
    'AZADI_PSIPHON_SPONSOR_ID',
  );

  final WindowsServicePipeClient pipeClient;
  final WindowsSystemProxyManager proxyManager;
  final AppSettings Function() readSettings;
  final RemoteConfigPayload Function() _readRemoteConfig;
  final CoreOrchestrator _orchestrator;
  late final WindowsUserProxyRunner _userProxyRunner;

  final StreamController<VpnEngineStatusUpdate> _statusController =
      StreamController<VpnEngineStatusUpdate>.broadcast();
  Timer? _tunWatchdogTimer;
  bool _isStopping = false;
  bool _inConnect = false;
  bool _connectedInUserProxy = false;
  String _preferMasqueVariant = 'quic';

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _statusController.stream;

  String get _psiphonPropagationChannelId =>
      _envPsiphonChannel.isNotEmpty
          ? _envPsiphonChannel
          : (Platform.environment['AZADI_PSIPHON_PROPAGATION_CHANNEL_ID'] ??
              '');

  String get _psiphonSponsorId =>
      _envPsiphonSponsor.isNotEmpty
          ? _envPsiphonSponsor
          : (Platform.environment['AZADI_PSIPHON_SPONSOR_ID'] ?? '');

  bool get _hasPsiphonCredentials =>
      _psiphonPropagationChannelId.isNotEmpty &&
      _psiphonSponsorId.isNotEmpty &&
      WindowsUserProxyRunner.hasPsiphonBinary();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    _isStopping = false;
    _inConnect = true;
    _connectedInUserProxy = false;
    _stopTunWatchdog();
    try {
      final settings = readSettings();
      final mode = settings.windowsConnectionMode;

      // Clear any stale WinINET backup left behind if UI was force-killed.
      await proxyManager.restoreBackupIfPresent();

      final inboundMode = switch (mode) {
        WindowsConnectionMode.tun => SingBoxInboundMode.tun,
        WindowsConnectionMode.systemProxy => SingBoxInboundMode.systemProxy,
        WindowsConnectionMode.localProxy => SingBoxInboundMode.localProxy,
      };

      if (inboundMode == SingBoxInboundMode.tun) {
        final ready = await pipeClient.ensureServiceReady(
          allowElevationPrompt: true,
        );
        if (!ready) {
          throw const VpnOrchestrationAbortException(
            errorCode: VpnErrorCode.vpnPermissionDenied,
            reason:
                'AzadiVpnService could not be started or elevation was declined.',
          );
        }
      }

      final rules = WindowsUserProxyRunner.resolveRulesPaths();
      final routing = EffectiveRemoteRouting.resolve(
        settings: settings,
        remoteConfig: _readRemoteConfig(),
      );

      final outcome = await _orchestrator.connectWithFallback(
        androidSdkInt: 0,
        hasPsiphonCredentials: _hasPsiphonCredentials,
        smartRouteEnabled: routing.smartRouteEnabled,
        geoipIrRulePath: rules.geoipPath,
        geositeIrRulePath: rules.geositePath,
        emergencyNodes: routing.emergencyNodes,
        customPriorityKeys: routing.priorityKeys,
        dnsServer: routing.dnsServer,
        clashApiPort: EndpointConstants.clashApiPort,
        inboundMode: inboundMode,
        localProxyPort: EndpointConstants.windowsMixedProxyPort,
        tunInterfaceName: 'AzadiVPN',
        strictRoute: inboundMode == SingBoxInboundMode.tun,
        processNamesBypass: const <String>[
          'aether.exe',
          'psiphon-tunnel-core.exe',
          'lyrebird.exe',
          'AzadiVpnService.exe',
        ],
        onAttemptingEngine: (engine) => onProgress?.call(engine.displayName),
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          if (inboundMode == SingBoxInboundMode.tun) {
            return _connectViaServicePipe(
              engine: engine,
              singboxConfigJson: singboxConfigJson,
              socksPort: socksPort,
              mtu: mtu,
              smartRouteEnabled: routing.smartRouteEnabled,
              connectTimeoutMs: connectTimeoutMs,
              cleanWarpEndpoint: routing.cleanWarpEndpoint,
            );
          }

          final latencyMs = await _userProxyRunner.startCandidate(
            engine: engine,
            inboundMode: inboundMode,
            singboxConfigJson: singboxConfigJson,
            socksPort: socksPort,
            mixedPort: EndpointConstants.windowsMixedProxyPort,
            torBridges: EndpointConstants.defaultTorBridges,
            psiphonPropagationChannelId: _psiphonPropagationChannelId,
            psiphonSponsorId: _psiphonSponsorId,
            connectTimeoutMs: connectTimeoutMs,
            probeTimeoutMs: EndpointConstants.healthProbeTimeoutMs,
            isCancelled: () => _orchestrator.isCancelled || _isStopping,
            cleanWarpEndpoint: routing.cleanWarpEndpoint,
          );
          if (latencyMs == null) {
            throw StateError('${engine.displayName} handshake or probe failed.');
          }
          final modeSuffix = inboundMode == SingBoxInboundMode.systemProxy
              ? 'System Proxy'
              : 'Local Proxy';
          return CoreAttemptOutcome(
            engine: engine,
            transportLabel: '${engine.displayName} ($modeSuffix)',
            latencyMs: latencyMs,
          );
        },
      );

      if (inboundMode == SingBoxInboundMode.tun) {
        _startTunWatchdog();
      } else {
        _connectedInUserProxy = true;
      }

      return VpnConnectResult(
        transportLabel: outcome.transportLabel,
        latencyMs: outcome.latencyMs,
      );
    } finally {
      _inConnect = false;
    }
  }

  Future<CoreAttemptOutcome> _connectViaServicePipe({
    required VpnCoreEngine engine,
    required String singboxConfigJson,
    required int socksPort,
    required int mtu,
    required bool smartRouteEnabled,
    required int connectTimeoutMs,
    String? cleanWarpEndpoint,
  }) async {
    int? latencyMs;

    if (engine != VpnCoreEngine.emergencyNodes) {
      final variants = engine == VpnCoreEngine.aetherMasque
          ? switch (_preferMasqueVariant) {
              'h2' => const <String>['h2', 'h2_frag', 'quic'],
              'h2_frag' => const <String>['h2_frag', 'h2', 'quic'],
              _ => const <String>['quic', 'h2', 'h2_frag'],
            }
          : const <String>['default'];

      for (final variant in variants) {
        if (_orchestrator.isCancelled || _isStopping) break;
        final variantWaitMs = switch (variant) {
          'quic' => 11000,
          'h2' => 24000,
          'h2_frag' => 26000,
          _ => connectTimeoutMs.clamp(3000, 60000),
        };
        final coreStartRes = await pipeClient.sendCommand(<String, Object?>{
          'op': 'start_core',
          'engineKey': engine.remoteKey,
          'socksPort': socksPort,
          'connectTimeoutMs': variantWaitMs,
          'asyncStart': true,
          if (engine == VpnCoreEngine.aetherMasque) 'masqueVariant': variant,
          if (cleanWarpEndpoint != null && cleanWarpEndpoint.isNotEmpty)
            'cleanEndpoint': cleanWarpEndpoint,
          if (engine == VpnCoreEngine.tor)
            'torBridges': EndpointConstants.defaultTorBridges,
          if (engine == VpnCoreEngine.psiphon) ...<String, Object?>{
            'psiphonPropagationChannelId': _psiphonPropagationChannelId,
            'psiphonSponsorId': _psiphonSponsorId,
          },
        });
        if (!coreStartRes.ok) {
          continue;
        }

        latencyMs = await Socks5HealthProber.waitForSocks5Ready(
          socksPort: socksPort,
          timeoutMs: variantWaitMs,
          perAttemptTimeoutMs: 6000,
          isCancelled: () => _orchestrator.isCancelled || _isStopping,
        );
        if (latencyMs != null && !_orchestrator.isCancelled && !_isStopping) {
          if (engine == VpnCoreEngine.aetherMasque) {
            _preferMasqueVariant = variant;
          }
          break;
        }
        latencyMs = null;
        await _safeStopService();
      }

      if (latencyMs == null || _orchestrator.isCancelled || _isStopping) {
        await _safeStopService();
        throw StateError('${engine.displayName} SOCKS5 204 health probe failed.');
      }
    }

    Map<String, Object?>? emergencyOutbound;
    if (engine == VpnCoreEngine.emergencyNodes) {
      final decoded = jsonDecode(singboxConfigJson) as Map<String, Object?>;
      final outbounds = (decoded['outbounds'] as List<Object?>?)
              ?.whereType<Map<String, Object?>>() ??
          const Iterable<Map<String, Object?>>.empty();
      for (final ob in outbounds) {
        if (ob['tag'] == 'proxy') {
          emergencyOutbound = ob;
          break;
        }
      }
    }

    final tunRes = await pipeClient.sendCommand(<String, Object?>{
      'op': 'activate_tun',
      'engineKey': engine.remoteKey,
      'socksPort': socksPort,
      'mtu': mtu,
      'smartRouteEnabled': smartRouteEnabled,
      'allowIpv6': false,
      'debugLogging': false,
      'emergencyOutbound': ?emergencyOutbound,
    });
    if (!tunRes.ok) {
      await _safeStopService();
      throw StateError(
        tunRes.message ?? 'Failed to activate Wintun interface for ${engine.displayName}.',
      );
    }

    return CoreAttemptOutcome(
      engine: engine,
      transportLabel: '${engine.displayName} (TUN)',
      latencyMs: latencyMs ?? 1,
    );
  }

  void _startTunWatchdog() {
    _stopTunWatchdog();
    _tunWatchdogTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_isStopping) return;
      final res = await pipeClient.tryPing();
      if (_isStopping) return;
      if (res == null || res.status == 'error') {
        _stopTunWatchdog();
        _emitStatus(
          VpnEngineStatusUpdate(
            status: VpnConnectionStatus.error,
            errorCode: _mapErrorCode(res?.errorCode),
          ),
        );
      } else if (res.status == 'idle') {
        _stopTunWatchdog();
        _emitStatus(
          const VpnEngineStatusUpdate(status: VpnConnectionStatus.idle),
        );
      }
    });
  }

  void _stopTunWatchdog() {
    _tunWatchdogTimer?.cancel();
    _tunWatchdogTimer = null;
  }

  @override
  Future<void> cancelConnect() async {
    _isStopping = true;
    _connectedInUserProxy = false;
    _orchestrator.cancel();
    _stopTunWatchdog();
    await _userProxyRunner.stopAll();
    await _safeStopService();
  }

  @override
  Future<void> disconnect() async {
    _isStopping = true;
    _connectedInUserProxy = false;
    _orchestrator.cancel();
    _stopTunWatchdog();
    await _userProxyRunner.stopAll();
    await _safeStopService();
    await proxyManager.restoreBackupIfPresent();
  }

  Future<void> _safeStopService() async {
    if (await pipeClient.isPipeAvailable()) {
      try {
        await pipeClient.sendCommand(const <String, Object?>{'op': 'stop'});
      } on Object {
        // Ignore IPC stop error if helper already tore down on close.
      }
    }
  }

  void _emitStatus(VpnEngineStatusUpdate update) {
    if (!_statusController.isClosed) {
      _statusController.add(update);
    }
  }

  static VpnErrorCode _mapErrorCode(String? code) {
    return switch (code) {
      'PERMISSION_DENIED' => VpnErrorCode.vpnPermissionDenied,
      'NETWORK_UNAVAILABLE' => VpnErrorCode.networkUnavailable,
      'CORE_UNAVAILABLE' => VpnErrorCode.coreEngineNotConnected,
      _ => VpnErrorCode.handshakeTimeout,
    };
  }
}

final windowsServicePipeClientProvider =
    Provider<WindowsServicePipeClient>((ref) {
  return WindowsServicePipeClient();
});

final windowsSystemProxyManagerProvider =
    Provider<WindowsSystemProxyManager>((ref) {
  return WindowsSystemProxyManager();
});
