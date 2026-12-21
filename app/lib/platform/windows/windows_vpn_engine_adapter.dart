import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/telemetry/live_traffic_monitor.dart';
import '../../core/vpn/aether_launch_config.dart';
import '../../core/vpn/aether_quick_reconnect_manager.dart';
import '../../core/vpn/core_orchestrator.dart';
import '../../core/vpn/singbox_config_builder.dart';
import '../../core/vpn/smart_connect_engine.dart';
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
class WindowsVpnEngineAdapter
    implements
        VpnEngineAdapter,
        LiveLatencyMeasurableAdapter,
        SmartReconnectCapableAdapter,
        KillSwitchCapableAdapter,
        StatusHydratableAdapter {
  WindowsVpnEngineAdapter({
    required this.pipeClient,
    required this.proxyManager,
    required this.readSettings,
    RemoteConfigPayload Function()? readRemoteConfig,
    this.readRemoteConfigDiagnostic,
    CoreOrchestrator? orchestrator,
    AetherQuickReconnectManager? quickReconnectManager,
    SmartConnectEngine? smartConnectEngine,
    this.onClashApiPort,
    this.onMasqueVariantSucceeded,
    this.onWarningLog,
    this.onDiagnosticLog,
  })  : _readRemoteConfig = readRemoteConfig ?? RemoteConfigPayload.defaults,
        _orchestrator = orchestrator ?? CoreOrchestrator(),
        _quickReconnectManager =
            quickReconnectManager ?? AetherQuickReconnectManager(),
        _smartConnectEngine = smartConnectEngine ?? SmartConnectEngine() {
    _userProxyRunner = WindowsUserProxyRunner(
      proxyManager: proxyManager,
      onDiagnosticLog: onDiagnosticLog,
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

  final WindowsServicePipeClient pipeClient;
  final WindowsSystemProxyManager proxyManager;
  final AppSettings Function() readSettings;
  final RemoteConfigPayload Function() _readRemoteConfig;
  final String? Function()? readRemoteConfigDiagnostic;
  final CoreOrchestrator _orchestrator;
  final AetherQuickReconnectManager _quickReconnectManager;
  final SmartConnectEngine _smartConnectEngine;
  final void Function(int port)? onClashApiPort;
  final void Function(String variant)? onMasqueVariantSucceeded;
  final void Function(String message)? onWarningLog;
  final void Function(String message)? onDiagnosticLog;
  late final WindowsUserProxyRunner _userProxyRunner;

  final StreamController<VpnEngineStatusUpdate> _statusController =
      StreamController<VpnEngineStatusUpdate>.broadcast();
  Timer? _tunWatchdogTimer;
  bool _isStopping = false;
  bool _inConnect = false;
  int _connectGeneration = 0;
  bool _connectedInUserProxy = false;
  bool _connectedInTun = false;
  bool _connectedGlobalIsCdn = false;
  bool _killSwitchEngaged = false;
  int? _connectedMixedPort;
  int _connectedClashApiPort = 0;
  String _preferMasqueVariant = 'h2';
  bool _forceGatewayRescan = false;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _statusController.stream;

  @override
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus() async {
    if (_inConnect ||
        _isStopping ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    if (_connectedInUserProxy && _connectedClashApiPort > 0) {
      final totals = await LiveTrafficMonitorNotifier.fetchClashSessionTotals(
        clashApiPort: _connectedClashApiPort,
      );
      if (totals == null) return null;
      return VpnEngineStatusUpdate(
        status: VpnConnectionStatus.connected,
        totalDownloadBytes: totals.downBytes,
        totalUploadBytes: totals.upBytes,
      );
    }
    final ping = await pipeClient.tryPing();
    if (ping == null || ping.status != 'connected') {
      return null;
    }
    _connectedInTun = true;
    _connectedInUserProxy = false;
    _isStopping = false;
    if (ping.clashApiPort > 0) {
      _connectedClashApiPort = ping.clashApiPort;
      onClashApiPort?.call(ping.clashApiPort);
    }
    _killSwitchEngaged = ping.killSwitchActive;
    _startTunWatchdog();

    final totals = ping.clashApiPort > 0
        ? await LiveTrafficMonitorNotifier.fetchClashSessionTotals(
            clashApiPort: ping.clashApiPort,
          )
        : null;
    final engine = VpnCoreEngine.fromRemoteKey(ping.engineKey ?? '') ??
        VpnCoreEngine.aetherMasque;
    final settings = readSettings();
    final isCdn = engine == VpnCoreEngine.globalReality &&
        (_connectedGlobalIsCdn || _readRemoteConfig().isGlobalCdnOnly);
    final transportLabel =
        '${_describeEngineLabel(engine, settings, isVlessCdn: isCdn)} (TUN)';
    final connectedSinceMs = ping.uptimeSec > 0
        ? DateTime.now().millisecondsSinceEpoch - (ping.uptimeSec * 1000)
        : null;
    return VpnEngineStatusUpdate(
      status: VpnConnectionStatus.connected,
      activeTransport: transportLabel,
      warpStage: (engine == VpnCoreEngine.aetherMasque ||
              engine == VpnCoreEngine.aetherWireGuard)
          ? WarpConnectionStage.connected
          : WarpConnectionStage.none,
      connectedSinceEpochMs: connectedSinceMs,
      totalDownloadBytes: totals?.downBytes ?? 0,
      totalUploadBytes: totals?.upBytes ?? 0,
    );
  }

  @override
  void prepareGatewayRescan() {
    _forceGatewayRescan = true;
    _preferMasqueVariant = 'h2';
    _quickReconnectManager.requestFullScan();
  }

  Future<void> _invalidateAllAetherCaches() async {
    await _userProxyRunner.invalidateQuickReconnectCache();
    if (await pipeClient.isPipeAvailable()) {
      try {
        await pipeClient.sendCommand(
          const <String, Object?>{'op': 'invalidate_aether_cache'},
        );
      } on Object {
        // Safe fallback if service pipe is not running yet.
      }
    }
  }

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async {
    if (_isStopping || _inConnect) return false;
    final probeTimeout = allowLongerTimeout ? 7000 : 4000;
    if (_connectedInTun) {
      final ping = await pipeClient.tryPing();
      if (ping == null || ping.status != 'connected') {
        return false;
      }
      final rtt = await Socks5HealthProber.probeTunDirect204(
        timeoutMs: probeTimeout,
      );
      return rtt != null;
    }
    if (_connectedInUserProxy && _connectedMixedPort != null) {
      if (!_userProxyRunner.hasLiveProcesses) {
        return false;
      }
      final rtt = await Socks5HealthProber.probeViaSocks5(
        socksPort: _connectedMixedPort!,
        timeoutMs: probeTimeout,
      );
      return rtt != null;
    }
    return false;
  }

  @override
  Future<int?> measureLiveLatencyMs() async {
    if (_isStopping || _inConnect) return null;
    if (_connectedInTun) {
      return Socks5HealthProber.measureWarmTunnelLatencyMs(isTunMode: true);
    }
    if (_connectedInUserProxy && _connectedMixedPort != null) {
      return Socks5HealthProber.measureWarmTunnelLatencyMs(
        socksPort: _connectedMixedPort,
        isTunMode: false,
      );
    }
    return null;
  }

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    final myGen = ++_connectGeneration;
    _isStopping = false;
    _orchestrator.resetCancellation();
    _inConnect = true;
    _connectedInUserProxy = false;
    _connectedInTun = false;
    _connectedGlobalIsCdn = false;
    _connectedMixedPort = null;
    _connectedClashApiPort = 0;
    _stopTunWatchdog();
    bool isStale() =>
        _connectGeneration != myGen || _orchestrator.isCancelled || _isStopping;
    try {
      final settings = readSettings();
      final forceRescan = _forceGatewayRescan;
      _forceGatewayRescan = false;
      final mode = settings.windowsConnectionMode;

      // Clear any stale WinINET proxy / user-proxy cores before connecting
      // without performing redundant full-OS process sweeps in pure TUN mode.
      final needsUserCleanup = mode != WindowsConnectionMode.tun ||
          _userProxyRunner.hasActiveState;
      if (needsUserCleanup) {
        await _userProxyRunner.stopAll(
          sweepOrphans: mode != WindowsConnectionMode.tun,
        );
      }
      await proxyManager.clearStaleAzadiProxyIfMatching(
        port: EndpointConstants.windowsMixedProxyPort,
      );
      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }

      final inboundMode = switch (mode) {
        WindowsConnectionMode.tun => SingBoxInboundMode.tun,
        WindowsConnectionMode.systemProxy => SingBoxInboundMode.systemProxy,
        WindowsConnectionMode.localProxy => SingBoxInboundMode.localProxy,
      };

      if (inboundMode == SingBoxInboundMode.tun) {
        final ready = await pipeClient.ensureServiceReady(
          allowElevationPrompt: true,
        );
        if (isStale()) {
          throw const VpnOrchestrationAbortException(
            errorCode: VpnErrorCode.none,
            reason: 'Connection attempt cancelled by user.',
          );
        }
        if (!ready) {
          throw const VpnOrchestrationAbortException(
            errorCode: VpnErrorCode.vpnPermissionDenied,
            reason:
                'AzadiVpnService could not be started or elevation was declined.',
          );
        }
        await _safeStopService(
          preserveKillSwitch: _killSwitchEngaged,
          fastStop: true,
        );
      } else {
        _killSwitchEngaged = false;
        await _safeStopService(preserveKillSwitch: false, fastStop: true);
      }
      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }

      final rules = await WindowsUserProxyRunner.resolveRulesPaths();
      if (settings.smartRouteEnabled &&
          (rules.geoipPath.isEmpty || rules.geositePath.isEmpty)) {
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
          invalidateCache: _invalidateAllAetherCaches,
        );
        if (invalidated) {
          effectiveForceRescan = true;
          onWarningLog?.call(
            'Cleared WARP quick-reconnect cache due to network change or recent failures; scanning fresh.',
          );
        }
      }

      final resolvedMasqueSni = usesAetherInChain
          ? await AetherLaunchBuilder.pickPreferredWorkingSni(
              warpProfile.masqueSni,
            )
          : warpProfile.masqueSni;
      final effectiveWarpProfile = warpProfile.copyWith(
        masqueSni: resolvedMasqueSni,
      );

      // Only treat WARP as warm when an actual `aether-*-lastconn.toml` file
      // exists on disk; otherwise Cold-Start WARP gets the full discovery budget
      // and never exposes `quickReconnecting`.
      var hasWarmCacheOnDisk = false;
      if (!effectiveForceRescan && effectiveWarpProfile.quickReconnect) {
        if (inboundMode == SingBoxInboundMode.tun) {
          try {
            hasWarmCacheOnDisk =
                (await pipeClient.tryPing())?.hasQuickReconnectCache == true;
          } on Object {
            hasWarmCacheOnDisk = false;
          }
        } else {
          hasWarmCacheOnDisk = await _userProxyRunner.hasQuickReconnectCache();
        }
      }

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
      if (isStale()) {
        throw const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Connection attempt cancelled by user.',
        );
      }
      final currentNetworkKey = smartPlan?.networkKey ??
          await _smartConnectEngine.readCurrentNetworkKey();
      _preferMasqueVariant = AetherLaunchBuilder.resolvePreferredMasqueVariant(
        warpProfile: effectiveWarpProfile,
        networkPreferredVariant: _smartConnectEngine
            .getPreferredMasqueVariantForNetwork(currentNetworkKey),
        forceGatewayRescan: effectiveForceRescan,
      );

      final effectiveMtu = AetherLaunchBuilder.resolveEffectiveMtu(
        settings: settings,
        warpProfile: warpProfile,
      );

      var lastWarpStage = WarpConnectionStage.none;

      final outcome = await _orchestrator.connectWithFallback(
        androidSdkInt: 0,
        smartRouteEnabled: routing.smartRouteEnabled,
        geoipIrRulePath: rules.geoipPath,
        geositeIrRulePath: rules.geositePath,
        emergencyNodes: routing.emergencyNodes,
        globalNodes: resolvedGlobalNodes,
        customPriorityKeys: resolvedPriority,
        dnsServer: routing.dnsServer,
        clashApiPort: EndpointConstants.clashApiPort,
        customMtu: effectiveMtu,
        inboundMode: inboundMode,
        localProxyPort: EndpointConstants.windowsMixedProxyPort,
        tunInterfaceName: 'AzadiVPN',
        strictRoute: inboundMode == SingBoxInboundMode.tun,
        processNamesBypass: const <String>[
          'aether.exe',
          'AzadiVpnService.exe',
          'sing-box.exe',
        ],
        splitTunnelingEnabled: settings.splitTunnelingEnabled,
        splitTunnelingMode: settings.splitTunnelingMode,
        splitTunnelingApps: settings.splitTunnelingApps,
        splitTunnelingDomains: settings.splitTunnelingDomains,
        splitTunnelingIps: settings.splitTunnelingIps,
        splitTunnelingExcludeLan: settings.splitTunnelingExcludeLan,
        smartConnectPlan: smartPlan,
        onAttemptingEngine: (engine) {
          final label = _describeEngineLabel(engine, settings);
          onProgress?.call(label);
        },
        onAttemptingDirectNode: (engine, node) {
          final label = _describeEngineLabel(
            engine,
            settings,
            isVlessCdn: node.isVlessCdn,
          );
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

          void emitWarpStage(WarpConnectionStage stage, String label) {
            lastWarpStage = stage;
            _emitStatus(
              VpnEngineStatusUpdate(
                status: VpnConnectionStatus.connecting,
                activeTransport: label,
                warpStage: stage,
              ),
            );
          }

          try {
            if (inboundMode == SingBoxInboundMode.tun) {
              return await _connectViaServicePipe(
                engine: engine,
                singboxConfigJson: singboxConfigJson,
                socksPort: socksPort,
                mtu: mtu,
                settings: settings,
                warpProfile: effectiveWarpProfile,
                networkKey: currentNetworkKey,
                smartRouteEnabled: routing.smartRouteEnabled,
                dnsServer: routing.dnsServer,
                connectTimeoutMs: connectTimeoutMs,
                cleanWarpEndpoint: routing.cleanWarpEndpoint,
                rulesDir: rules.rulesDir,
                forceGatewayRescan: effectiveForceRescan,
                isVlessCdn: isVlessCdn,
                onWarpStage: isWarpEngine
                    ? (s) => emitWarpStage(s, _describeEngineLabel(engine, settings))
                    : null,
              );
            }

            final proxyResult = await _userProxyRunner.startCandidate(
              engine: engine,
              inboundMode: inboundMode,
              singboxConfigJson: singboxConfigJson,
              socksPort: socksPort,
              mixedPort: EndpointConstants.windowsMixedProxyPort,
              settings: settings,
              warpProfile: effectiveWarpProfile,
              preferredMasqueVariant: _preferMasqueVariant,
              connectTimeoutMs: connectTimeoutMs,
              probeTimeoutMs: EndpointConstants.healthProbeTimeoutMs,
              isCancelled: () => _orchestrator.isCancelled || _isStopping,
              forceGatewayRescan: effectiveForceRescan,
              onMasqueVariantSucceeded: (variant) {
                _preferMasqueVariant = variant;
                unawaited(
                  _smartConnectEngine.recordWinningMasqueVariant(
                    networkKey: currentNetworkKey,
                    variant: variant,
                  ),
                );
                onMasqueVariantSucceeded?.call(variant);
              },
              onWarpStage: isWarpEngine
                  ? (s) => emitWarpStage(s, _describeEngineLabel(engine, settings))
                  : null,
              cleanWarpEndpoint: routing.cleanWarpEndpoint,
            );
            if (proxyResult == null) {
              final failLabel = _describeEngineLabel(
                engine,
                settings,
                isVlessCdn: isVlessCdn,
              );
              throw StateError('$failLabel handshake or probe failed.');
            }
            _connectedMixedPort = proxyResult.mixedPort;
            _connectedClashApiPort = proxyResult.clashApiPort;
            onClashApiPort?.call(proxyResult.clashApiPort);
            final modeSuffix = switch (inboundMode) {
              SingBoxInboundMode.systemProxy => 'System Proxy',
              SingBoxInboundMode.localProxy =>
                proxyResult.mixedPort == EndpointConstants.windowsMixedProxyPort
                    ? 'Local Proxy'
                    : 'Local Proxy :${proxyResult.mixedPort}',
              SingBoxInboundMode.tun => 'TUN',
            };
            final label = _describeEngineLabel(
              engine,
              settings,
              activeVariant: proxyResult.activeVariant,
              isVlessCdn: isVlessCdn,
            );
            return CoreAttemptOutcome(
              engine: engine,
              transportLabel: '$label ($modeSuffix)',
              latencyMs: proxyResult.latencyMs,
            );
          } on Object {
            if (isWarpEngine && !_orchestrator.isCancelled && !_isStopping) {
              final tripped = await _quickReconnectManager.recordHandshakeFailure(
                invalidateCache: _invalidateAllAetherCaches,
              );
              if (tripped) {
                effectiveForceRescan = true;
                onWarningLog?.call(
                  '2 consecutive WARP handshake failures within 5s; invalidated quick-reconnect cache.',
                );
              }
              emitWarpStage(
                WarpConnectionStage.failed,
                _describeEngineLabel(engine, settings),
              );
            }
            rethrow;
          }
        },
      );

      final connectedWarp = outcome.engine == VpnCoreEngine.aetherMasque ||
          outcome.engine == VpnCoreEngine.aetherWireGuard;
      _connectedGlobalIsCdn = outcome.engine == VpnCoreEngine.globalReality &&
          outcome.transportLabel.toLowerCase().contains('cdn');
      if (connectedWarp) {
        await _quickReconnectManager.recordHandshakeSuccess();
        lastWarpStage = WarpConnectionStage.connected;
      } else {
        lastWarpStage = WarpConnectionStage.none;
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
      if (inboundMode == SingBoxInboundMode.tun) {
        _connectedInTun = true;
        _startTunWatchdog();
      } else {
        _connectedInUserProxy = true;
      }

      return VpnConnectResult(
        transportLabel: outcome.transportLabel,
        latencyMs: outcome.latencyMs,
        warpStage: lastWarpStage,
      );
    } finally {
      if (_connectGeneration == myGen) {
        _inConnect = false;
      }
    }
  }

  static String _describeEngineLabel(
    VpnCoreEngine engine,
    AppSettings settings, {
    String? activeVariant,
    bool isVlessCdn = false,
  }) {
    if (engine == VpnCoreEngine.globalReality) {
      return isVlessCdn ? 'VLESS + CDN' : 'VLESS + Reality';
    }
    if (engine == VpnCoreEngine.emergencyNodes) return engine.displayName;
    final resolvedProto = activeVariant == 'mim_h2'
        ? AetherProtocol.mim
        : (engine == VpnCoreEngine.aetherWireGuard
            ? AetherProtocol.wireguard
            : (settings.aetherProtocol == AetherProtocol.gool
                ? AetherProtocol.masqueAuto
                : settings.aetherProtocol));
    return switch (resolvedProto) {
      AetherProtocol.masqueAuto ||
      AetherProtocol.gool =>
        'Aether MASQUE (Direct)',
      AetherProtocol.masqueH3 => 'Aether MASQUE H3',
      AetherProtocol.masqueH2 => 'Aether MASQUE H2',
      AetherProtocol.mim => 'Aether MiM H2',
      AetherProtocol.wireguard => 'Aether WireGuard',
    };
  }

  Future<CoreAttemptOutcome> _connectViaServicePipe({
    required VpnCoreEngine engine,
    required String singboxConfigJson,
    required int socksPort,
    required int mtu,
    required AppSettings settings,
    required WarpProfileConfig warpProfile,
    required String networkKey,
    required bool smartRouteEnabled,
    required String dnsServer,
    required int connectTimeoutMs,
    String? cleanWarpEndpoint,
    String rulesDir = '',
    bool forceGatewayRescan = false,
    bool isVlessCdn = false,
    void Function(WarpConnectionStage stage)? onWarpStage,
  }) async {
    int? latencyMs;
    String? succeededVariant;
    var activeSocksPort = socksPort;
    final isDirectSingBox = engine == VpnCoreEngine.emergencyNodes ||
        engine == VpnCoreEngine.globalReality;
    final directLabel = _describeEngineLabel(
      engine,
      settings,
      isVlessCdn: isVlessCdn,
    );

    if (!isDirectSingBox) {
      if (!(await pipeClient.isPipeAvailable())) {
        await pipeClient.ensureServiceReady(allowElevationPrompt: true);
      }
      final effProto = AetherLaunchBuilder.resolveSafeProtocol(
        engine: engine,
        settings: settings,
      );
      final autoMasque = engine == VpnCoreEngine.aetherMasque &&
          (effProto == AetherProtocol.masqueAuto ||
              effProto == AetherProtocol.mim);
      final variants = AetherLaunchBuilder.resolveMasqueVariants(
        engine: engine,
        protocol: effProto,
        warpProfile: warpProfile,
        preferredVariant: _preferMasqueVariant,
      );
      final useFragmentFromProfile = settings.tlsFragmentEnabled;
      final effectiveFragSize = settings.tlsFragmentEnabled
          ? settings.tlsFragmentSize
          : warpProfile.fragment.length;
      final effectiveFragDelay = settings.tlsFragmentEnabled
          ? settings.tlsFragmentDelay
          : warpProfile.fragment.intervalMs;

      var serviceHasWarmCache = false;
      try {
        final prePing = await pipeClient.tryPing();
        serviceHasWarmCache = prePing?.hasQuickReconnectCache == true;
      } on Object {
        serviceHasWarmCache = false;
      }

      for (final variant in variants) {
        if (_orchestrator.isCancelled || _isStopping) break;
        final isWarmQuickAttempt = warpProfile.quickReconnect &&
            !forceGatewayRescan &&
            serviceHasWarmCache &&
            variant != 'h2_frag';
        onWarpStage?.call(
          isWarmQuickAttempt
              ? WarpConnectionStage.quickReconnecting
              : WarpConnectionStage.scanningEndpoints,
        );

        final variantWaitMs = AetherLaunchBuilder.resolveVariantWaitBudgetMs(
          protocol: effProto,
          variant: variant,
          warpProfile: warpProfile,
          isWarmQuickAttempt: isWarmQuickAttempt,
          connectTimeoutMs: connectTimeoutMs,
        );
        final isColdScan = !isWarmQuickAttempt;
        final effectiveScanMode =
            settings.aetherScanMode == AetherScanMode.turbo && isColdScan
                ? 'balanced'
                : settings.aetherScanMode.cliValue;
        final coreStartRes = await pipeClient.sendCommand(<String, Object?>{
          'op': 'start_core',
          'engineKey': engine.remoteKey,
          'socksPort': socksPort,
          'connectTimeoutMs': variantWaitMs,
          'asyncStart': true,
          if (forceGatewayRescan || !warpProfile.quickReconnect)
            'noQuickReconnect': true,
          if (engine == VpnCoreEngine.aetherMasque) 'masqueVariant': variant,
          'aetherProtocol': effProto.storageKey,
          'masqueSni': AetherLaunchBuilder.sanitizeMasqueSni(
            warpProfile.masqueSni,
          ),
          'enableQuicV2Opener': warpProfile.enableQuicV2Opener,
          'enableH2Fallback': warpProfile.enableH2Fallback,
          'enableNoize': warpProfile.enableNoize,
          'exitCountryCode': effProto == AetherProtocol.mim
              ? (AzadiCountries.normalizeCode(settings.exitCountryCode) == 'auto'
                  ? AzadiCountries.nonIranSpec
                  : AzadiCountries.normalizeCode(settings.exitCountryCode))
              : AzadiCountries.normalizeCode(settings.exitCountryCode),
          'scanMode': effectiveScanMode,
          'dpiNoise': warpProfile.enableNoize
              ? settings.dpiNoise.cliValue
              : 'off',
          'tlsFragmentEnabled': useFragmentFromProfile,
          'tlsFragmentSize': effectiveFragSize,
          'tlsFragmentDelay': effectiveFragDelay,
          'echEnabled': settings.echEnabled,
          'ipPreference': settings.ipPreference.cliValue,
          if (settings.upstreamProxyUrl.isNotEmpty)
            'upstreamProxyUrl': settings.upstreamProxyUrl,
          if (cleanWarpEndpoint != null && cleanWarpEndpoint.isNotEmpty)
            'cleanEndpoint': cleanWarpEndpoint,
        });
        if (!coreStartRes.ok) {
          final diag = coreStartRes.lastDiagnostic ?? coreStartRes.message;
          if (diag != null && diag.isNotEmpty) {
            onDiagnosticLog?.call('${engine.displayName} [$variant]: $diag');
          }
          continue;
        }
        activeSocksPort =
            coreStartRes.socksPort > 0 ? coreStartRes.socksPort : socksPort;

        var lastPingCheck = DateTime.fromMillisecondsSinceEpoch(0);
        WindowsServiceResponse? crashPing;
        latencyMs = await Socks5HealthProber.waitForSocks5Ready(
          socksPort: activeSocksPort,
          timeoutMs: variantWaitMs,
          perAttemptTimeoutMs: EndpointConstants.healthProbeTimeoutMs,
          isProcessAlive: () async {
            final now = DateTime.now();
            if (now.difference(lastPingCheck).inMilliseconds < 650) {
              return true;
            }
            lastPingCheck = now;
            final ping = await pipeClient.tryPing();
            if (ping != null &&
                ping.status == 'idle' &&
                ping.errorCode == 'CORE_UNAVAILABLE') {
              crashPing = ping;
              return false;
            }
            return ping == null || ping.status != 'error';
          },
          isCancelled: () => _orchestrator.isCancelled || _isStopping,
        );
        if (latencyMs != null && !_orchestrator.isCancelled && !_isStopping) {
          succeededVariant = variant;
          if (autoMasque) {
            final normalizedHint = variant == 'mim_h2' ? 'h2' : variant;
            _preferMasqueVariant = normalizedHint;
            await _smartConnectEngine.recordWinningMasqueVariant(
              networkKey: networkKey,
              variant: normalizedHint,
            );
            onMasqueVariantSucceeded?.call(normalizedHint);
          }
          break;
        }
        latencyMs = null;
        if (!_orchestrator.isCancelled && !_isStopping) {
          final diag = crashPing?.lastDiagnostic ??
              (await pipeClient.tryPing())?.lastDiagnostic;
          final probeErr = Socks5HealthProber.lastFailureDiagnostic;
          final probePart =
              (probeErr != null && probeErr.isNotEmpty) ? ' | probe=$probeErr' : '';
          onDiagnosticLog?.call(
            diag != null && diag.isNotEmpty
                ? '${engine.displayName} [$variant] failed: $diag$probePart'
                : '${engine.displayName} [$variant] timed out after ${variantWaitMs}ms on port $activeSocksPort$probePart.',
          );
        }
        await _safeStopService(preserveKillSwitch: _killSwitchEngaged);
      }

      if (latencyMs == null || _orchestrator.isCancelled || _isStopping) {
        await _safeStopService(preserveKillSwitch: _killSwitchEngaged);
        throw StateError('${engine.displayName} SOCKS5 204 health probe failed.');
      }
    }

    Map<String, Object?>? emergencyOutbound;
    if (isDirectSingBox) {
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

    Future<WindowsServiceResponse> invokeActivateTun(String stack) {
      return pipeClient.sendCommand(<String, Object?>{
        'op': 'activate_tun',
        'engineKey': engine.remoteKey,
        'socksPort': activeSocksPort,
        'mtu': mtu,
        'smartRouteEnabled': smartRouteEnabled,
        'allowIpv6': false,
        'debugLogging': false,
        'dnsServer': dnsServer,
        'clashApiPort': EndpointConstants.clashApiPort,
        'tunStack': stack,
        'killSwitchEnabled': settings.killSwitchEnabled,
        'preserveKillSwitch': _killSwitchEngaged,
        'splitTunnelingEnabled': settings.splitTunnelingEnabled,
        'splitTunnelingMode': VpnOptionValidators.normalizeSplitTunnelingMode(
          settings.splitTunnelingMode,
        ),
        'splitTunnelingApps': VpnOptionValidators.sanitizeProcessNames(
          settings.splitTunnelingApps,
        ),
        'splitTunnelingDomains': VpnOptionValidators.sanitizeDomainRules(
          settings.splitTunnelingDomains,
        ),
        'splitTunnelingIps': VpnOptionValidators.sanitizeIpCidrRules(
          settings.splitTunnelingIps,
        ),
        'splitTunnelingExcludeLan': settings.splitTunnelingExcludeLan,
        if (rulesDir.isNotEmpty) 'rulesDir': rulesDir,
        'emergencyOutbound': ?emergencyOutbound,
      });
    }

    final tunGateTimeoutMs = isDirectSingBox ? 9500 : 8500;
    const tunGatePerAttemptMs = 4500;

    if (_orchestrator.isCancelled || _isStopping) {
      throw const VpnOrchestrationAbortException(
        errorCode: VpnErrorCode.none,
        reason: 'Connection attempt cancelled by user.',
      );
    }
    var tunRes = await invokeActivateTun('auto');
    if (!tunRes.ok) {
      final diag = tunRes.lastDiagnostic ?? tunRes.message;
      if (diag != null && diag.isNotEmpty) {
        onDiagnosticLog?.call('$directLabel TUN activation failed: $diag');
      }
      await _safeStopService(preserveKillSwitch: _killSwitchEngaged);
      throw StateError(
        tunRes.message ??
            'Failed to activate Wintun interface for $directLabel.',
      );
    }
    if (tunRes.clashApiPort > 0) {
      _connectedClashApiPort = tunRes.clashApiPort;
      onClashApiPort?.call(tunRes.clashApiPort);
    }

    // Tunnel-Ready Gate: verify real end-to-end HTTPS 204 traffic flows through
    // the active Wintun TUN + sing-box DNS/routing before showing Connected.
    int? tunLatencyMs = await Socks5HealthProber.waitForTunDirect204Ready(
      timeoutMs: tunGateTimeoutMs,
      perAttemptTimeoutMs: tunGatePerAttemptMs,
      isTunnelAlive: () async {
        final ping = await pipeClient.tryPing();
        return ping != null && ping.status == 'connected';
      },
      isCancelled: () => _orchestrator.isCancelled || _isStopping,
    );

    if (tunLatencyMs == null &&
        tunRes.tunStack == 'mixed' &&
        !_orchestrator.isCancelled &&
        !_isStopping) {
      // Automatic runtime fallback from mixed -> gvisor if Wintun mixed stack
      // initialized cleanly yet failed to pass end-to-end traffic.
      tunRes = await invokeActivateTun('gvisor');
      if (tunRes.ok) {
        if (tunRes.clashApiPort > 0) {
          _connectedClashApiPort = tunRes.clashApiPort;
          onClashApiPort?.call(tunRes.clashApiPort);
        }
        tunLatencyMs = await Socks5HealthProber.waitForTunDirect204Ready(
          timeoutMs: tunGateTimeoutMs,
          perAttemptTimeoutMs: tunGatePerAttemptMs,
          isTunnelAlive: () async {
            final ping = await pipeClient.tryPing();
            return ping != null && ping.status == 'connected';
          },
          isCancelled: () => _orchestrator.isCancelled || _isStopping,
        );
      }
    }

    if (tunLatencyMs == null || _orchestrator.isCancelled || _isStopping) {
      await _safeStopService(preserveKillSwitch: _killSwitchEngaged);
      throw StateError(
        '$directLabel Wintun end-to-end 204 health probe failed.',
      );
    }

    try {
      await pipeClient.sendCommand(<String, Object?>{
        'op': 'confirm_tun_ready',
        'killSwitchEnabled': settings.killSwitchEnabled,
      });
    } on Object {
      // Best-effort confirmation to disarm any reconnect kill-switch lock.
    }
    _killSwitchEngaged = false;

    // Ensure both SYSTEM and current-user Windows DNS caches are flushed once
    // Wintun routes are live so the first `.ir` request hits sing-box DNS directly.
    try {
      await pipeClient.sendCommand(const <String, Object?>{'op': 'flush_dns'});
    } on Object {
      // Best-effort service DNS flush.
    }
    unawaited(
      Process.run('ipconfig', const <String>['/flushdns'], runInShell: false)
          .catchError((Object _) => ProcessResult(0, 0, '', '')),
    );

    return CoreAttemptOutcome(
      engine: engine,
      transportLabel:
          '${_describeEngineLabel(engine, settings, activeVariant: succeededVariant, isVlessCdn: isVlessCdn)} (TUN)',
      latencyMs: latencyMs ?? tunLatencyMs,
    );
  }

  void _startTunWatchdog() {
    _stopTunWatchdog();
    _tunWatchdogTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_isStopping) return;
      final res = await pipeClient.tryPing();
      if (_isStopping) return;
      if (res == null || res.status == 'error') {
        _connectedInTun = false;
        _stopTunWatchdog();
        if (res != null && res.killSwitchActive) {
          _killSwitchEngaged = true;
        }
        _emitStatus(
          VpnEngineStatusUpdate(
            status: VpnConnectionStatus.error,
            errorCode: _mapErrorCode(res?.errorCode),
          ),
        );
      } else if (res.status == 'idle') {
        _connectedInTun = false;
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
    ++_connectGeneration;
    _isStopping = true;
    _connectedInUserProxy = false;
    _connectedInTun = false;
    _connectedGlobalIsCdn = false;
    _killSwitchEngaged = false;
    _connectedMixedPort = null;
    _connectedClashApiPort = 0;
    _orchestrator.cancel();
    _stopTunWatchdog();
    if (_userProxyRunner.hasActiveState) {
      await _userProxyRunner.stopAll(sweepOrphans: false);
    }
    await _safeStopService(preserveKillSwitch: false, fastStop: true);
    await proxyManager.clearStaleAzadiProxyIfMatching(
      port: EndpointConstants.windowsMixedProxyPort,
    );
  }

  @override
  Future<void> disconnect() async {
    ++_connectGeneration;
    _isStopping = true;
    _connectedInUserProxy = false;
    _connectedInTun = false;
    _connectedGlobalIsCdn = false;
    _killSwitchEngaged = false;
    _connectedMixedPort = null;
    _connectedClashApiPort = 0;
    _orchestrator.cancel();
    _stopTunWatchdog();
    if (_userProxyRunner.hasActiveState) {
      await _userProxyRunner.stopAll(sweepOrphans: false);
    }
    await _safeStopService(preserveKillSwitch: false, fastStop: true);
    await proxyManager.clearStaleAzadiProxyIfMatching(
      port: EndpointConstants.windowsMixedProxyPort,
    );
  }

  @override
  Future<void> disconnectForReconnect() async {
    ++_connectGeneration;
    _isStopping = true;
    _connectedInUserProxy = false;
    _connectedInTun = false;
    _connectedGlobalIsCdn = false;
    _connectedMixedPort = null;
    _connectedClashApiPort = 0;
    _orchestrator.cancel();
    _stopTunWatchdog();
    if (_userProxyRunner.hasActiveState) {
      await _userProxyRunner.stopAll(sweepOrphans: false);
    }
    final settings = readSettings();
    final shouldPreserve = _killSwitchEngaged ||
        (settings.killSwitchEnabled &&
            settings.windowsConnectionMode == WindowsConnectionMode.tun);
    if (shouldPreserve) {
      _killSwitchEngaged = true;
    }
    await _safeStopService(
      preserveKillSwitch: shouldPreserve,
      engageKillSwitch: shouldPreserve,
      fastStop: true,
    );
    await proxyManager.clearStaleAzadiProxyIfMatching(
      port: EndpointConstants.windowsMixedProxyPort,
    );
  }

  @override
  Future<void> setKillSwitchEnabled(bool enabled) async {
    if (!enabled) {
      _killSwitchEngaged = false;
    }
    if (await pipeClient.isPipeAvailable()) {
      try {
        await pipeClient.sendCommand(<String, Object?>{
          'op': 'set_kill_switch',
          'enabled': enabled && (_connectedInTun || _inConnect),
        });
      } on Object {
        // Ignore IPC error if service is not currently running.
      }
    }
  }

  Future<void> _safeStopService({
    bool preserveKillSwitch = false,
    bool engageKillSwitch = false,
    bool fastStop = false,
  }) async {
    if (fastStop) {
      try {
        await pipeClient.sendCommand(
          <String, Object?>{
            'op': 'stop',
            if (preserveKillSwitch) 'preserveKillSwitch': true,
            if (engageKillSwitch) 'engageKillSwitch': true,
          },
          notFoundRetries: 0,
        );
      } on Object {
        // Ignore IPC stop error if service pipe is absent or already stopped.
      }
      return;
    }
    if (await pipeClient.isPipeAvailable()) {
      try {
        await pipeClient.sendCommand(<String, Object?>{
          'op': 'stop',
          if (preserveKillSwitch) 'preserveKillSwitch': true,
          if (engageKillSwitch) 'engageKillSwitch': true,
        });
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
