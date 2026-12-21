import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../../platform/android/android_vpn_engine_adapter.dart';
import '../../platform/window/window_bridge.dart';
import '../../platform/windows/windows_vpn_engine_adapter.dart';
import '../audio/audio_service.dart';
import '../audio/sound_effect.dart';
import '../remote_config/remote_config_service.dart';
import '../remote_config/telemetry_service.dart';
import '../remote_config/update_service.dart';
import '../telemetry/in_memory_log_store.dart';
import '../telemetry/live_traffic_monitor.dart';
import 'core_orchestrator.dart';
import 'smart_connect_engine.dart';
import 'stage1_relays.dart';
import 'vpn_state.dart';

class VpnConnectResult {
  const VpnConnectResult({
    required this.transportLabel,
    required this.latencyMs,
    this.warpStage = WarpConnectionStage.none,
  });

  final String transportLabel;
  final int latencyMs;
  final WarpConnectionStage warpStage;
}

class VpnEngineStatusUpdate {
  const VpnEngineStatusUpdate({
    required this.status,
    this.activeTransport,
    this.latencyMs,
    this.errorCode = VpnErrorCode.none,
    this.warpStage = WarpConnectionStage.none,
    this.isReconnecting = false,
    this.forceGatewayRescan = false,
    this.connectedSinceEpochMs,
    this.totalDownloadBytes = 0,
    this.totalUploadBytes = 0,
  });

  final VpnConnectionStatus status;
  final String? activeTransport;
  final int? latencyMs;
  final VpnErrorCode errorCode;
  final WarpConnectionStage warpStage;
  final bool isReconnecting;
  final bool forceGatewayRescan;
  final int? connectedSinceEpochMs;
  final int totalDownloadBytes;
  final int totalUploadBytes;
}

/// Bridge contract implemented by native Android (M3) and Windows (M4) engines.
abstract class VpnEngineAdapter {
  bool get isConfigured;

  Stream<VpnEngineStatusUpdate> get statusUpdates;

  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  });

  Future<void> cancelConnect();

  Future<void> disconnect();
}

/// Optional capability for adapters that can measure warm post-connect
/// tunnel RTT after handshake completion.
abstract interface class LiveLatencyMeasurableAdapter {
  Future<int?> measureLiveLatencyMs();
}

/// Optional capability for adapters supporting lightweight live tunnel health
/// checks (25s watchdog) and forced fresh gateway rescans.
abstract interface class SmartReconnectCapableAdapter {
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout});
  void prepareGatewayRescan();
}

/// Optional capability for adapters enforcing a native Kill Switch on tunnel
/// drop and during Smart Reconnect until intentional user disconnect or toggle off.
abstract interface class KillSwitchCapableAdapter {
  Future<void> disconnectForReconnect();
  Future<void> setKillSwitchEnabled(bool enabled);
}

/// Optional capability for adapters backed by a persistent OS VPN service
/// (such as Android `AzadiVpnService`) that can outlive Activity restarts.
abstract interface class StatusHydratableAdapter {
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus();
}

/// Default adapter prior to M4 Windows native tunnel integration. Never
/// fabricates a fake connected session in release builds.
class UnconfiguredVpnEngineAdapter implements VpnEngineAdapter {
  const UnconfiguredVpnEngineAdapter();

  @override
  bool get isConfigured => false;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates =>
      const Stream<VpnEngineStatusUpdate>.empty();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    throw StateError('Native VPN core engine is scheduled for M3/M4.');
  }

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}
}

final vpnEngineAdapterProvider = Provider<VpnEngineAdapter>((ref) {
  final settingsRepo = ref.read(settingsRepositoryProvider);
  final smartConnect = SmartConnectEngine(
    memoryStore: SmartConnectMemoryStore(repository: settingsRepo),
  );
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return AndroidVpnEngineAdapter(
      bridge: ref.read(androidVpnBridgeProvider),
      readSettings: () => ref.read(settingsProvider),
      readRemoteConfig: () => ref.read(remoteConfigProvider).config,
      readRemoteConfigDiagnostic: () =>
          ref.read(remoteConfigProvider).lastFetchDiagnostic,
      smartConnectEngine: smartConnect,
      onClashApiPort: (port) =>
          ref.read(activeClashApiPortProvider.notifier).setPort(port),
      onLoopbackProxyPort: (port) =>
          ref.read(activeLoopbackProxyPortProvider.notifier).setPort(port),
      onMasqueVariantSucceeded: (variant) => unawaited(
        ref
            .read(settingsProvider.notifier)
            .setLastSuccessfulMasqueVariant(variant),
      ),
      onInfoLog: (msg) => ref.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.info,
            module: 'core',
            message: msg,
          ),
      onWarningLog: (msg) => ref.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.warn,
            module: 'route',
            message: msg,
          ),
      onTileConnectRequested: () => unawaited(
        ref.read(vpnControllerProvider.notifier).connectIfIdle(),
      ),
      onDiagnosticLog: (msg) => ref.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.error,
            module: 'core',
            message: msg,
          ),
    );
  }
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    return WindowsVpnEngineAdapter(
      pipeClient: ref.read(windowsServicePipeClientProvider),
      proxyManager: ref.read(windowsSystemProxyManagerProvider),
      readSettings: () => ref.read(settingsProvider),
      readRemoteConfig: () => ref.read(remoteConfigProvider).config,
      readRemoteConfigDiagnostic: () =>
          ref.read(remoteConfigProvider).lastFetchDiagnostic,
      smartConnectEngine: smartConnect,
      onClashApiPort: (port) =>
          ref.read(activeClashApiPortProvider.notifier).setPort(port),
      onMasqueVariantSucceeded: (variant) => unawaited(
        ref
            .read(settingsProvider.notifier)
            .setLastSuccessfulMasqueVariant(variant),
      ),
      onWarningLog: (msg) => ref.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.warn,
            module: 'route',
            message: msg,
          ),
      onDiagnosticLog: (msg) => ref.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.error,
            module: 'core',
            message: msg,
          ),
    );
  }
  return const UnconfiguredVpnEngineAdapter();
});

/// Riverpod state machine for Azadi VPN's 4-state connection flow (`IDLE`,
/// `CONNECTING`, `CONNECTED`, `ERROR`) and synchronized sonic cues.
class VpnController extends Notifier<VpnSessionState> {
  static const int maxAutoReconnectAttempts = 3;
  static const int consecutiveFailuresBeforeReconnect = 2;
  @visibleForTesting
  static const Duration initialWarmLatencyDelay = Duration(milliseconds: 1500);
  @visibleForTesting
  static const Duration warmLatencyRefreshInterval = Duration(seconds: 20);

  /// Brief coalescing window before launching heavy native VPN processes on UI
  /// taps so rapid `Connect -> Cancel -> Connect` bursts feel instant (0ms UI
  /// response) while spawning at most ONE native engine operation.
  @visibleForTesting
  static const Duration uiConnectSettleDelay = Duration(milliseconds: 80);

  final List<Timer> _pendingTimers = <Timer>[];
  Timer? _healthWatchdogTimer;
  Timer? _initialWarmLatencyTimer;
  Timer? _warmLatencyTimer;
  Timer? _connectSettleTimer;
  Completer<void>? _connectSettleCompleter;
  DateTime Function() _clock = DateTime.now;
  bool _disposed = false;
  bool _cancelRequested = false;
  int _connectAttemptSeq = 0;
  int _activeConnectAttemptId = 0;
  int _consecutiveHealthFailures = 0;
  int _consecutiveAutoReconnects = 0;
  bool _healthCheckInFlight = false;
  bool _warmLatencyInFlight = false;
  bool _connectCallInFlight = false;
  bool _adapterConnectStarted = false;
  Future<void>? _activeAdapterConnectFuture;
  Future<void>? _teardownInFlight;
  Future<void>? _syncNativeStatusInFlight;
  DateTime? _lastManualLatencyRefreshAt;
  StreamSubscription<VpnEngineStatusUpdate>? _statusSubscription;

  /// True while a native cancel/disconnect teardown is finishing in the
  /// background (UI remains 100% responsive and queues the latest user intent).
  bool get isTeardownInFlight => _teardownInFlight != null;

  @override
  VpnSessionState build() {
    _disposed = false;
    _cancelRequested = false;

    final adapter = ref.read(vpnEngineAdapterProvider);
    _statusSubscription?.cancel();
    _statusSubscription = adapter.statusUpdates.listen(_handleExternalUpdate);
    if (adapter is StatusHydratableAdapter) {
      unawaited(Future<void>.microtask(syncNativeStatus));
    }

    ref.listen<bool>(
      settingsProvider.select((s) => s.killSwitchEnabled),
      (prev, next) {
        if (prev == next) return;
        final currentAdapter = ref.read(vpnEngineAdapterProvider);
        if (currentAdapter is KillSwitchCapableAdapter) {
          unawaited(
            (currentAdapter as KillSwitchCapableAdapter)
                .setKillSwitchEnabled(next),
          );
        }
      },
    );

    ref.listen<bool>(
      windowVisibilityProvider,
      (prev, visible) {
        if (prev == visible) return;
        final isAndroid =
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
        if (!visible) {
          _pauseWarmLatencyMonitoring();
          if (isAndroid) {
            _pauseHealthWatchdogForAndroidBackground();
          }
        } else {
          if (isAndroid) {
            _resumeHealthWatchdogForAndroidForeground();
          }
          _resumeWarmLatencyMonitoring();
        }
      },
    );

    ref.onDispose(() {
      _disposed = true;
      _cancelConnectSettle();
      _cancelTimers();
      _statusSubscription?.cancel();
      _statusSubscription = null;
    });
    return const VpnSessionState();
  }

  /// Overrides clock in tests for deterministic duration assertions.
  @visibleForTesting
  void setClockForTesting(DateTime Function() clock) {
    _clock = clock;
  }

  /// Records explicit user rejection of Android's Google Play VPN consent dialog.
  void reportDisclosureDeclined() {
    _transitionTo(
      VpnConnectionStatus.error,
      errorCode: VpnErrorCode.disclosureDeclined,
    );
    _playEffect(AzadiSoundEffect.error);
  }

  /// Idempotently initiates a VPN connection ONLY when currently idle/errored,
  /// after first hydrating from any persistent native VPN service (such as
  /// Android `AzadiVpnService`). Never disconnects or restarts an already
  /// active tunnel on cold relaunch when `autoConnectOnLaunch` is enabled.
  Future<void> connectIfIdle() async {
    if (_disposed) return;
    await syncNativeStatus();
    if (_disposed ||
        _connectCallInFlight ||
        state.isConnected ||
        state.isConnecting) {
      return;
    }
    _consecutiveAutoReconnects = 0;
    _consecutiveHealthFailures = 0;
    await _initiateConnect();
  }

  /// Resolves the accurate initial transport display label for the currently
  /// selected route/relay so the first `connecting` frame never flashes an
  /// unrelated protocol (e.g. `Aether MASQUE` while connecting in `Global`).
  String _resolveInitialConnectingTransport() {
    final settings = ref.read(settingsProvider);
    final pref = settings.preferredRelayId.trim();
    if (pref.startsWith('emergency:')) {
      return 'Emergency Rescue';
    }
    if (pref == 'aether_wg') {
      return 'Aether WireGuard';
    }
    if (pref == 'aether_masque') {
      return 'Aether MASQUE';
    }
    final remoteConfig = ref.read(remoteConfigProvider).config;
    final initialGlobalLabel =
        remoteConfig.isGlobalCdnOnly ? 'VLESS + CDN' : 'VLESS + Reality';
    switch (settings.routeMode) {
      case AzadiRouteMode.globalReality:
        return initialGlobalLabel;
      case AzadiRouteMode.autoDirect:
        return settings.aetherProtocol == AetherProtocol.wireguard
            ? 'Aether WireGuard'
            : 'Aether MASQUE';
      case AzadiRouteMode.smartConnect:
        final priority = remoteConfig.smartConnectPriority;
        if (priority.isNotEmpty && priority.first == 'global_cdn') {
          return 'VLESS + CDN';
        }
        if (priority.isNotEmpty && priority.first.startsWith('global')) {
          return initialGlobalLabel;
        }
        return settings.aetherProtocol == AetherProtocol.wireguard
            ? 'Aether WireGuard'
            : 'Aether MASQUE';
    }
  }

  /// Handles tapping the primary Squircle Connect button with optimistic 0ms UI
  /// responsiveness and latest-intent reconciliation:
  /// - Never drops or ignores user clicks, even while a prior cancel/disconnect
  ///   teardown is still finishing in the background.
  /// - Coalesces rapid UI bursts (`fromUiTap: true`) via [uiConnectSettleDelay]
  ///   and strictly serializes native adapter operations so two native
  ///   connect/teardown calls never overlap or freeze the UI.
  Future<void> handlePrimaryTap({bool fromUiTap = false}) async {
    if (_disposed) return;

    switch (state.status) {
      case VpnConnectionStatus.idle:
      case VpnConnectionStatus.error:
        _playEffect(AzadiSoundEffect.tap);
        _consecutiveAutoReconnects = 0;
        _consecutiveHealthFailures = 0;
        await _initiateConnect(fromUiTap: fromUiTap);
      case VpnConnectionStatus.connecting:
        // Cancel handshake in flight: play ONLY tap (never disconnected cue).
        _playEffect(AzadiSoundEffect.tap);
        _cancelRequested = true;
        _consecutiveAutoReconnects = 0;
        _consecutiveHealthFailures = 0;
        ++_connectAttemptSeq;
        _cancelTimers();
        _cancelConnectSettle();
        _transitionTo(VpnConnectionStatus.idle);
        final needsNativeCancel = _adapterConnectStarted ||
            _connectCallInFlight ||
            _activeAdapterConnectFuture != null;
        _adapterConnectStarted = false;
        if (needsNativeCancel) {
          await _runSerializedTeardown(
            () => ref.read(vpnEngineAdapterProvider).cancelConnect(),
          );
        }
      case VpnConnectionStatus.connected:
        _playEffect(AzadiSoundEffect.tap);
        await disconnect();
    }
  }

  Future<void> _awaitConnectSettle(Duration delay) async {
    _cancelConnectSettle();
    if (delay <= Duration.zero || _disposed) return;
    final completer = Completer<void>();
    _connectSettleCompleter = completer;
    _connectSettleTimer = Timer(delay, () {
      _connectSettleTimer = null;
      if (identical(_connectSettleCompleter, completer)) {
        _connectSettleCompleter = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    });
    await completer.future;
  }

  void _cancelConnectSettle() {
    _connectSettleTimer?.cancel();
    _connectSettleTimer = null;
    final completer = _connectSettleCompleter;
    _connectSettleCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _runSerializedTeardown(Future<void> Function() action) async {
    final existing = _teardownInFlight;
    if (existing != null) {
      await existing;
      return;
    }
    final completer = Completer<void>();
    _teardownInFlight = completer.future;
    try {
      await action();
    } finally {
      if (identical(_teardownInFlight, completer.future)) {
        _teardownInFlight = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  /// Forces a fresh Aether gateway rescan while already connected.
  Future<void> rescanGateway() async {
    if (_disposed || !state.isConnected) return;
    final adapter = ref.read(vpnEngineAdapterProvider);
    if (!adapter.isConfigured) return;

    _playEffect(AzadiSoundEffect.tap);
    _cancelTimers();
    _cancelRequested = false;
    _consecutiveHealthFailures = 0;
    _consecutiveAutoReconnects = 0;
    final attemptId = ++_connectAttemptSeq;

    if (adapter is SmartReconnectCapableAdapter) {
      (adapter as SmartReconnectCapableAdapter).prepareGatewayRescan();
    }
    _transitionTo(
      VpnConnectionStatus.connecting,
      activeTransport:
          state.activeTransport ?? _resolveInitialConnectingTransport(),
      connectingStage: 'Rescanning Gateway...',
      isReconnecting: true,
    );
    _addLog(
      AzadiLogLevel.info,
      'probe',
      'User triggered gateway rescan (--no-quick-reconnect)',
    );
    try {
      if (adapter is KillSwitchCapableAdapter) {
        await (adapter as KillSwitchCapableAdapter).disconnectForReconnect();
      } else {
        await adapter.disconnect();
      }
    } on Object {
      // Proceed to fresh connect attempt even if cleanup reported already stopped.
    }
    // Give the Windows SCM pipe server a brief moment to close and recreate its
    // listening handle before issuing the fresh start_core command.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
      return;
    }
    await _initiateConnect(isReconnect: true, existingAttemptId: attemptId);
  }

  /// Persists a new Windows capture mode and automatically reconnects if the
  /// tunnel is currently connected or connecting (idle/error only persists).
  Future<void> switchWindowsConnectionMode(WindowsConnectionMode mode) async {
    final prev = ref.read(settingsProvider).windowsConnectionMode;
    if (prev == mode) return;
    await ref.read(settingsProvider.notifier).setWindowsConnectionMode(mode);
    if (mode != WindowsConnectionMode.tun && state.isError) {
      final adapter = ref.read(vpnEngineAdapterProvider);
      if (adapter.isConfigured) {
        try {
          await adapter.disconnect();
        } on Object {
          // Best-effort cleanup of TUN kill switch when leaving TUN mode.
        }
      }
    }
    await reconnectForWindowsModeChange(mode);
  }

  /// Persists a Stage 1 Free Plan mode (`Smart Connect` / `Turbo` / `Global`)
  /// and automatically reconnects if the tunnel is currently connected or connecting.
  Future<void> switchFreeRouteMode(AzadiRouteMode mode) async {
    final current = ref.read(settingsProvider);
    final changed =
        current.preferredRelayId != 'auto' || current.routeMode != mode;
    if (!changed) return;

    await ref.read(settingsProvider.notifier).selectFreePlanMode(mode);
    if (!state.isConnected) {
      unawaited(
        ref.read(stage1RelaysProvider.notifier).measureSelectedRelayPing(
              remoteConfig: ref.read(remoteConfigProvider).config,
              routeMode: mode,
              preferredRelayId: 'auto',
            ),
      );
    }

    final modeLabel = switch (mode) {
      AzadiRouteMode.smartConnect => 'Smart Connect',
      AzadiRouteMode.autoDirect => 'Turbo',
      AzadiRouteMode.globalReality => 'Global',
    };
    final keepKillSwitch =
        current.windowsConnectionMode == WindowsConnectionMode.tun &&
            current.killSwitchEnabled;
    await _reconnectAfterSettingChange(
      connectingStage: 'Switching to $modeLabel...',
      logCategory: 'route',
      logMessage: 'Switching Free Plan mode to $modeLabel — reconnecting...',
      keepKillSwitch: keepKillSwitch,
    );
  }

  /// Cuts the active/connecting tunnel and reconnects on the updated [mode],
  /// logging clearly without starting a connection when currently idle or error.
  Future<void> reconnectForWindowsModeChange(WindowsConnectionMode mode) async {
    final modeLabel = switch (mode) {
      WindowsConnectionMode.tun => 'TUN',
      WindowsConnectionMode.systemProxy => 'System Proxy',
      WindowsConnectionMode.localProxy => 'Local Proxy',
    };
    await _reconnectAfterSettingChange(
      connectingStage: 'Switching to $modeLabel...',
      logCategory: 'tunnel',
      logMessage: 'Switching Windows mode to $modeLabel — reconnecting...',
      keepKillSwitch: false,
    );
  }

  /// Soft-reconnects an active or connecting tunnel so updated Split Tunneling
  /// rules take effect immediately without altering idle state.
  Future<void> reconnectForSplitTunnelingChange() async {
    final settings = ref.read(settingsProvider);
    final keepKillSwitch = settings.killSwitchEnabled &&
        settings.windowsConnectionMode == WindowsConnectionMode.tun;
    await _reconnectAfterSettingChange(
      connectingStage: 'Applying Split Tunneling...',
      logCategory: 'route',
      logMessage: 'Applying updated Split Tunneling rules — reconnecting...',
      keepKillSwitch: keepKillSwitch,
    );
  }

  Future<void> _reconnectAfterSettingChange({
    required String connectingStage,
    required String logCategory,
    required String logMessage,
    required bool keepKillSwitch,
  }) async {
    if (_disposed) return;
    final wasConnected = state.isConnected;
    final wasConnecting = state.isConnecting;
    if (!wasConnected && !wasConnecting) {
      return;
    }

    _addLog(AzadiLogLevel.info, logCategory, logMessage);

    final adapter = ref.read(vpnEngineAdapterProvider);
    if (!adapter.isConfigured && !kDebugMode) {
      return;
    }

    _cancelTimers();
    _cancelRequested = false;
    _consecutiveHealthFailures = 0;
    _consecutiveAutoReconnects = 0;
    final attemptId = ++_connectAttemptSeq;

    final nextTransport = _resolveInitialConnectingTransport();
    _transitionTo(
      VpnConnectionStatus.connecting,
      activeTransport: nextTransport,
      connectingStage: connectingStage,
      isReconnecting: true,
    );
    try {
      if (wasConnecting) {
        await adapter.cancelConnect();
      } else if (keepKillSwitch && adapter is KillSwitchCapableAdapter) {
        await (adapter as KillSwitchCapableAdapter).disconnectForReconnect();
      } else {
        await adapter.disconnect();
      }
    } on Object {
      // Proceed cleanly to establish tunnel under the newly saved setting.
    }
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
      return;
    }
    await _initiateConnect(isReconnect: true, existingAttemptId: attemptId);
  }

  Future<void> _initiateConnect({
    bool isReconnect = false,
    int? existingAttemptId,
    bool fromUiTap = false,
  }) async {
    _cancelTimers();
    _cancelConnectSettle();
    _cancelRequested = false;
    _consecutiveHealthFailures = 0;
    final attemptId = existingAttemptId ?? ++_connectAttemptSeq;

    if (ref.read(appUpdateEvaluationProvider).isUpdateBlocked) {
      final failedWarpStage = state.warpStage != WarpConnectionStage.none
          ? WarpConnectionStage.failed
          : WarpConnectionStage.none;
      _transitionTo(
        VpnConnectionStatus.error,
        errorCode: VpnErrorCode.coreEngineNotConnected,
        warpStage: failedWarpStage,
      );
      _playEffect(AzadiSoundEffect.error);
      return;
    }

    final adapter = ref.read(vpnEngineAdapterProvider);
    if (!adapter.isConfigured && kDebugMode) {
      await debugRunSimulation(succeed: true, includePreIdle: false);
      return;
    }

    final stopwatch = Stopwatch()..start();
    final initialTransport = _resolveInitialConnectingTransport();
    var lastAttemptedStage = initialTransport;

    // Optimistic 0ms UI transition so every tap responds immediately.
    _transitionTo(
      VpnConnectionStatus.connecting,
      activeTransport: initialTransport,
      connectingStage:
          isReconnect ? 'Reconnecting Tunnel...' : initialTransport,
      isReconnecting: isReconnect,
    );

    // Phase A: Brief UI coalescing window so rapid Connect->Cancel->Connect
    // bursts settle to the latest intent before spawning native cores/pipes.
    if (fromUiTap && !isReconnect && uiConnectSettleDelay > Duration.zero) {
      await _awaitConnectSettle(uiConnectSettleDelay);
      if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
        return;
      }
    }

    // Phase B: Seamlessly drain any in-flight teardown or prior cancelled
    // adapter connect in the background while keeping UI smoothly animating.
    while (_teardownInFlight != null || _activeAdapterConnectFuture != null) {
      final pendingTeardown = _teardownInFlight;
      if (pendingTeardown != null) {
        try {
          await pendingTeardown;
        } on Object {
          // Proceed cleanly once previous teardown finishes.
        }
      } else {
        final pendingConnect = _activeAdapterConnectFuture;
        if (pendingConnect != null) {
          try {
            await pendingConnect.timeout(const Duration(seconds: 4));
          } on Object {
            // Prior cancelled connect timed out or errored; safe to proceed.
          }
        }
      }
      if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
        return;
      }
    }

    final connectDoneCompleter = Completer<void>();
    _activeAdapterConnectFuture = connectDoneCompleter.future;
    _connectCallInFlight = true;
    _adapterConnectStarted = true;
    _activeConnectAttemptId = attemptId;

    _addLog(
      AzadiLogLevel.info,
      'core',
      isReconnect
          ? 'Re-establishing encrypted tunnel sequence'
          : 'Initiating Stage 1 encrypted tunnel sequence',
    );

    try {
      final settings = ref.read(settingsProvider);
      final pref = settings.preferredRelayId.trim();
      final needsRemoteConfigSync = (pref.isEmpty || pref == 'auto') &&
          (settings.routeMode == AzadiRouteMode.globalReality ||
              settings.routeMode == AzadiRouteMode.smartConnect);
      if (needsRemoteConfigSync) {
        await ref
            .read(remoteConfigProvider.notifier)
            .ensureConfigReadyForConnect(
              requireGlobalNodes: true,
              isCancelled: () =>
                  _disposed ||
                  _cancelRequested ||
                  attemptId != _connectAttemptSeq,
            );
        if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
          return;
        }
        final refreshedInitial = _resolveInitialConnectingTransport();
        if (refreshedInitial != initialTransport && state.isConnecting) {
          lastAttemptedStage = refreshedInitial;
          state = state.copyWith(
            activeTransport: refreshedInitial,
            connectingStage:
                isReconnect ? 'Reconnecting Tunnel...' : refreshedInitial,
          );
        }
      }

      final result = await adapter.connect(
        onProgress: (transportLabel) {
          if (_disposed ||
              _cancelRequested ||
              attemptId != _connectAttemptSeq ||
              !state.isConnecting) {
            return;
          }
          lastAttemptedStage = transportLabel;
          _addLog(
            AzadiLogLevel.debug,
            'probe',
            'Probing transport candidate: $transportLabel',
          );
          state = state.copyWith(
            activeTransport: transportLabel,
            connectingStage: transportLabel,
          );
        },
      );
      stopwatch.stop();
      if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
        // Tunnel finished connecting right after user cancelled; ensure no
        // orphan tunnel remains active if teardown wasn't already dispatched.
        if (!_disposed && _cancelRequested && _teardownInFlight == null) {
          unawaited(
            _runSerializedTeardown(() => adapter.disconnect()),
          );
        }
        return;
      }
      _consecutiveHealthFailures = 0;
      final supportsLiveWarmPing = adapter is LiveLatencyMeasurableAdapter;
      final showInitialWarmSpinner =
          supportsLiveWarmPing && ref.read(windowVisibilityProvider);
      _transitionTo(
        VpnConnectionStatus.connected,
        activeTransport: result.transportLabel,
        // Never surface cold handshake/initial health-probe latency spikes in
        // the ping capsule; keep loading spinner until first warm 1-RTT arrives.
        latencyMs: supportsLiveWarmPing ? null : result.latencyMs,
        isRefreshingLatency: showInitialWarmSpinner,
        warpStage: result.warpStage,
      );
      _addLog(
        AzadiLogLevel.ok,
        'tun',
        'Tunnel protected via ${result.transportLabel} (${result.latencyMs} ms)',
      );
      if (!isReconnect) {
        _playEffect(AzadiSoundEffect.connected);
      }
      _startHealthWatchdog(attemptId: attemptId, adapter: adapter);
      _startWarmLatencyMonitoring(
        attemptId: attemptId,
        adapter: adapter,
        immediateFirst: true,
        showInitialSpinner: showInitialWarmSpinner,
      );

      unawaited(ref.read(remoteConfigProvider.notifier).onVpnConnected());
      unawaited(
        ref.read(telemetryServiceProvider).sendVpnConnectResult(
              engineKey: result.transportLabel,
              success: true,
              durationMs: stopwatch.elapsedMilliseconds,
            ),
      );
    } on VpnOrchestrationAbortException catch (e) {
      stopwatch.stop();
      if (_disposed || attemptId != _connectAttemptSeq) return;
      if (_cancelRequested && e.errorCode == VpnErrorCode.none) {
        if (!state.isIdle) {
          _transitionTo(VpnConnectionStatus.idle);
        }
        return;
      }
      final resolvedCode = e.errorCode == VpnErrorCode.none
          ? VpnErrorCode.handshakeTimeout
          : e.errorCode;
      final failedWarpStage = state.warpStage != WarpConnectionStage.none
          ? WarpConnectionStage.failed
          : WarpConnectionStage.none;
      _transitionTo(
        VpnConnectionStatus.error,
        errorCode: resolvedCode,
        warpStage: failedWarpStage,
      );
      _addLog(
        AzadiLogLevel.error,
        'core',
        'Tunnel handshake failed (${resolvedCode.name}): ${e.reason}',
      );
      _playEffect(AzadiSoundEffect.error);
      unawaited(
        ref.read(telemetryServiceProvider).sendVpnConnectResult(
              engineKey: lastAttemptedStage,
              success: false,
              errorCode: resolvedCode.name,
              durationMs: stopwatch.elapsedMilliseconds,
            ),
      );
    } on Object {
      stopwatch.stop();
      if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
        return;
      }
      final failedWarpStage = state.warpStage != WarpConnectionStage.none
          ? WarpConnectionStage.failed
          : WarpConnectionStage.none;
      _transitionTo(
        VpnConnectionStatus.error,
        errorCode: VpnErrorCode.coreEngineNotConnected,
        warpStage: failedWarpStage,
      );
      _addLog(
        AzadiLogLevel.error,
        'core',
        'Native VPN core engine error during connect',
      );
      _playEffect(AzadiSoundEffect.error);
      unawaited(
        ref.read(telemetryServiceProvider).sendVpnConnectResult(
              engineKey: lastAttemptedStage,
              success: false,
              errorCode: VpnErrorCode.coreEngineNotConnected.name,
              durationMs: stopwatch.elapsedMilliseconds,
            ),
      );
    } finally {
      if (_activeConnectAttemptId == attemptId) {
        _connectCallInFlight = false;
        _adapterConnectStarted = false;
      }
      if (identical(_activeAdapterConnectFuture, connectDoneCompleter.future)) {
        _activeAdapterConnectFuture = null;
      }
      if (!connectDoneCompleter.isCompleted) {
        connectDoneCompleter.complete();
      }
    }
  }

  /// Queries the persistent native VPN service (if supported) to re-hydrate
  /// live connection status, transport, latency, and `connectedSince` timer on
  /// app startup or foreground resume without re-running `connect()` or SFX.
  Future<void> syncNativeStatus() async {
    if (_disposed || _connectCallInFlight) return;
    final inFlight = _syncNativeStatusInFlight;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final adapter = ref.read(vpnEngineAdapterProvider);
    if (adapter is! StatusHydratableAdapter) return;
    final completer = Completer<void>();
    _syncNativeStatusInFlight = completer.future;
    try {
      final snapshot =
          await (adapter as StatusHydratableAdapter).fetchCurrentStatus();
      if (_disposed || _connectCallInFlight || snapshot == null) return;
      _applyExternalStatus(snapshot, silentHydration: true);
    } finally {
      if (identical(_syncNativeStatusInFlight, completer.future)) {
        _syncNativeStatusInFlight = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  void _handleExternalUpdate(VpnEngineStatusUpdate update) {
    _applyExternalStatus(update, silentHydration: false);
  }

  void _applyExternalStatus(
    VpnEngineStatusUpdate update, {
    required bool silentHydration,
  }) {
    if (_disposed) return;

    switch (update.status) {
      case VpnConnectionStatus.idle:
        if (state.isConnecting && !_cancelRequested) {
          // Ignore stale watchdog idle notices during active handshakes.
          return;
        }
        if (silentHydration && state.isError) {
          // Preserve user-visible connection error when service is idle.
          return;
        }
        final wasConnected = state.isConnected;
        _cancelTimers();
        if (!state.isIdle) {
          _transitionTo(VpnConnectionStatus.idle);
        }
        if (wasConnected && !silentHydration) {
          _playEffect(AzadiSoundEffect.disconnected);
        }
      case VpnConnectionStatus.connecting:
        final nextWarpStage = update.warpStage != WarpConnectionStage.none
            ? update.warpStage
            : state.warpStage;
        if (_connectCallInFlight && !silentHydration) {
          _transitionTo(
            VpnConnectionStatus.connecting,
            activeTransport: update.activeTransport ?? state.activeTransport,
            connectingStage: update.activeTransport ?? state.connectingStage,
            warpStage: nextWarpStage,
            isReconnecting: update.isReconnecting || state.isReconnecting,
          );
          return;
        }
        if (silentHydration && _connectCallInFlight) return;
        _transitionTo(
          VpnConnectionStatus.connecting,
          activeTransport: update.activeTransport ?? state.activeTransport,
          connectingStage: update.activeTransport,
          warpStage: nextWarpStage,
          isReconnecting: update.isReconnecting,
        );
      case VpnConnectionStatus.connected:
        if (_cancelRequested && !silentHydration) {
          // Ignore late connected notices emitted right after user Cancel/Disconnect.
          return;
        }
        final adapter = ref.read(vpnEngineAdapterProvider);
        final supportsLiveWarmPing = adapter is LiveLatencyMeasurableAdapter;
        final alreadyConnected = state.isConnected;
        final wasReconnecting = state.isConnecting && state.isReconnecting;
        if (wasReconnecting) {
          _consecutiveHealthFailures = 0;
        }
        final resolvedTransport =
            update.activeTransport ?? state.activeTransport ?? 'Azadi VPN';
        final restoredAt = (update.connectedSinceEpochMs != null &&
                update.connectedSinceEpochMs! > 0)
            ? DateTime.fromMillisecondsSinceEpoch(update.connectedSinceEpochMs!)
            : null;
        final isReplayHydration = silentHydration ||
            (update.connectedSinceEpochMs != null && !state.isConnecting);
        final suppressColdSpike =
            !alreadyConnected && !isReplayHydration && supportsLiveWarmPing;
        final resolvedLatency = suppressColdSpike
            ? null
            : (update.latencyMs ?? state.latencyMs);
        final showInitialWarmSpinner = suppressColdSpike &&
            ref.read(windowVisibilityProvider);
        final resolvedWarpStage = update.warpStage != WarpConnectionStage.none
            ? update.warpStage
            : (resolvedTransport.toLowerCase().contains('aether')
                ? WarpConnectionStage.connected
                : state.warpStage);
        final resolvedDownBytes = math.max(
          alreadyConnected ? state.sessionTotalDownBytes : 0,
          update.totalDownloadBytes < 0 ? 0 : update.totalDownloadBytes,
        );
        final resolvedUpBytes = math.max(
          alreadyConnected ? state.sessionTotalUpBytes : 0,
          update.totalUploadBytes < 0 ? 0 : update.totalUploadBytes,
        );
        if (!alreadyConnected ||
            state.activeTransport != resolvedTransport ||
            state.latencyMs != resolvedLatency ||
            state.warpStage != resolvedWarpStage ||
            state.sessionTotalDownBytes != resolvedDownBytes ||
            state.sessionTotalUpBytes != resolvedUpBytes ||
            (restoredAt != null && state.connectedAt != restoredAt)) {
          _cancelRequested = false;
          _transitionTo(
            VpnConnectionStatus.connected,
            activeTransport: resolvedTransport,
            latencyMs: resolvedLatency,
            isRefreshingLatency:
                showInitialWarmSpinner || state.isRefreshingLatency,
            warpStage: resolvedWarpStage,
            sessionTotalDownBytes: resolvedDownBytes,
            sessionTotalUpBytes: resolvedUpBytes,
            connectedAtOverride:
                restoredAt ?? (alreadyConnected ? state.connectedAt : null),
          );
        }
        if (_healthWatchdogTimer == null) {
          _startHealthWatchdog(
            attemptId: _connectAttemptSeq,
            adapter: adapter,
          );
        }
        if (_warmLatencyTimer == null && _initialWarmLatencyTimer == null) {
          _startWarmLatencyMonitoring(
            attemptId: _connectAttemptSeq,
            adapter: adapter,
            immediateFirst: true,
            showInitialSpinner: showInitialWarmSpinner,
          );
        }
        if (!alreadyConnected &&
            !update.isReconnecting &&
            !wasReconnecting &&
            !isReplayHydration) {
          _playEffect(AzadiSoundEffect.connected);
        }
      case VpnConnectionStatus.error:
        if (state.isConnecting &&
            !state.isReconnecting &&
            (_connectCallInFlight ||
                _teardownInFlight != null ||
                _connectSettleTimer != null)) {
          // Ignore stale teardown error notices while a newer connect intent is
          // active or draining the previous attempt.
          return;
        }
        final wasActiveOrReconnecting = state.isConnected ||
            (state.isConnecting && state.isReconnecting);
        _cancelTimers();
        if (wasActiveOrReconnecting &&
            !_cancelRequested &&
            !silentHydration &&
            !_connectCallInFlight &&
            _consecutiveAutoReconnects < maxAutoReconnectAttempts) {
          unawaited(
            _triggerSmartReconnect(
              reason: update.forceGatewayRescan
                  ? 'network handoff recovery'
                  : 'core process stopped unexpectedly',
              forceGatewayRescan: update.forceGatewayRescan,
            ),
          );
          return;
        }
        if (!state.isError) {
          final failedStage = update.warpStage != WarpConnectionStage.none
              ? update.warpStage
              : (state.warpStage != WarpConnectionStage.none
                  ? WarpConnectionStage.failed
                  : WarpConnectionStage.none);
          _transitionTo(
            VpnConnectionStatus.error,
            errorCode: update.errorCode == VpnErrorCode.none
                ? VpnErrorCode.handshakeTimeout
                : update.errorCode,
            warpStage: failedStage,
          );
          if (!silentHydration) {
            _playEffect(AzadiSoundEffect.error);
          }
        }
    }
  }

  @visibleForTesting
  bool get isHealthWatchdogActiveForTesting =>
      _healthWatchdogTimer != null && _healthWatchdogTimer!.isActive;

  void _startHealthWatchdog({
    required int attemptId,
    required VpnEngineAdapter adapter,
  }) {
    _healthWatchdogTimer?.cancel();
    _healthWatchdogTimer = null;
    if (adapter is! SmartReconnectCapableAdapter) return;
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        !ref.read(windowVisibilityProvider)) {
      return;
    }
    _healthWatchdogTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      unawaited(runHealthCheckTickForTesting(expectedAttemptId: attemptId));
    });
  }

  void _pauseHealthWatchdogForAndroidBackground() {
    _healthWatchdogTimer?.cancel();
    _healthWatchdogTimer = null;
  }

  void _resumeHealthWatchdogForAndroidForeground() {
    if (_disposed || _cancelRequested || !state.isConnected) return;
    final adapter = ref.read(vpnEngineAdapterProvider);
    if (adapter is! SmartReconnectCapableAdapter) return;
    if (_healthWatchdogTimer == null) {
      _startHealthWatchdog(
        attemptId: _connectAttemptSeq,
        adapter: adapter,
      );
    }
    unawaited(
      runHealthCheckTickForTesting(expectedAttemptId: _connectAttemptSeq),
    );
  }

  /// Exposed for deterministic unit verification of Smart Reconnect thresholds.
  @visibleForTesting
  Future<void> runHealthCheckTickForTesting({int? expectedAttemptId}) async {
    if (_disposed ||
        _cancelRequested ||
        !state.isConnected ||
        _healthCheckInFlight) {
      return;
    }
    if (expectedAttemptId != null && expectedAttemptId != _connectAttemptSeq) {
      return;
    }
    final adapter = ref.read(vpnEngineAdapterProvider);
    if (adapter is! SmartReconnectCapableAdapter) return;

    _healthCheckInFlight = true;
    try {
      final healthy = await (adapter as SmartReconnectCapableAdapter)
          .checkTunnelHealth(allowLongerTimeout: false);
      if (_disposed ||
          _cancelRequested ||
          !state.isConnected ||
          (expectedAttemptId != null &&
              expectedAttemptId != _connectAttemptSeq)) {
        return;
      }
      if (healthy) {
        _consecutiveHealthFailures = 0;
        _consecutiveAutoReconnects = 0;
        return;
      }
      ++_consecutiveHealthFailures;
      _addLog(
        AzadiLogLevel.warn,
        'watchdog',
        'Tunnel health probe missed ($_consecutiveHealthFailures/$consecutiveFailuresBeforeReconnect)',
      );
      if (_consecutiveHealthFailures >= consecutiveFailuresBeforeReconnect) {
        await _triggerSmartReconnect(
          reason: '$consecutiveFailuresBeforeReconnect consecutive health checks failed',
        );
      }
    } finally {
      _healthCheckInFlight = false;
    }
  }

  Future<void> _triggerSmartReconnect({
    required String reason,
    bool forceGatewayRescan = false,
  }) async {
    if (_disposed || _cancelRequested) return;
    if (_consecutiveAutoReconnects >= maxAutoReconnectAttempts) {
      _cancelTimers();
      _addLog(
        AzadiLogLevel.error,
        'watchdog',
        'Smart Reconnect limit reached ($maxAutoReconnectAttempts/$maxAutoReconnectAttempts); halting to prevent loop',
      );
      _transitionTo(
        VpnConnectionStatus.error,
        errorCode: VpnErrorCode.handshakeTimeout,
      );
      _playEffect(AzadiSoundEffect.error);
      return;
    }

    final attemptNum = ++_consecutiveAutoReconnects;
    final attemptId = ++_connectAttemptSeq;
    _cancelTimers();
    _consecutiveHealthFailures = 0;
    _addLog(
      AzadiLogLevel.warn,
      'watchdog',
      'Smart Reconnect triggered (attempt $attemptNum/$maxAutoReconnectAttempts): $reason',
    );
    _transitionTo(
      VpnConnectionStatus.connecting,
      activeTransport:
          state.activeTransport ?? _resolveInitialConnectingTransport(),
      connectingStage: 'Smart Reconnect ($attemptNum/$maxAutoReconnectAttempts)...',
      isReconnecting: true,
    );

    final adapter = ref.read(vpnEngineAdapterProvider);
    if (forceGatewayRescan && adapter is SmartReconnectCapableAdapter) {
      (adapter as SmartReconnectCapableAdapter).prepareGatewayRescan();
    }
    try {
      if (adapter is KillSwitchCapableAdapter) {
        await (adapter as KillSwitchCapableAdapter).disconnectForReconnect();
      } else {
        await adapter.disconnect();
      }
    } on Object {
      // Continue cleanly to fresh connect sequence.
    }
    if (_disposed || _cancelRequested || attemptId != _connectAttemptSeq) {
      return;
    }
    await _initiateConnect(isReconnect: true, existingAttemptId: attemptId);
  }

  /// Terminates an active session and triggers the disconnected chime.
  Future<void> disconnect() async {
    if (_disposed) return;
    final wasConnected = state.isConnected;
    _cancelRequested = true;
    ++_connectAttemptSeq;
    _cancelTimers();
    _cancelConnectSettle();
    _adapterConnectStarted = false;
    // Optimistic 0ms UI transition to idle so subsequent taps respond instantly.
    if (!state.isIdle) {
      _transitionTo(VpnConnectionStatus.idle);
    }
    _addLog(
      AzadiLogLevel.info,
      'tun',
      'Tunnel disconnected cleanly; local routes restored',
    );
    if (wasConnected) {
      _playEffect(AzadiSoundEffect.disconnected);
    }
    await _runSerializedTeardown(
      () => ref.read(vpnEngineAdapterProvider).disconnect(),
    );
  }

  void _addLog(AzadiLogLevel level, String module, String message) {
    if (_disposed) return;
    ref.read(inMemoryLogStoreProvider.notifier).add(
          level: level,
          module: module,
          message: message,
        );
  }

  @visibleForTesting
  bool get isWarmLatencyTimerActiveForTesting =>
      _warmLatencyTimer != null && _warmLatencyTimer!.isActive;

  @visibleForTesting
  bool get isInitialWarmLatencyTimerPendingForTesting =>
      _initialWarmLatencyTimer != null && _initialWarmLatencyTimer!.isActive;

  void _startWarmLatencyMonitoring({
    required int attemptId,
    required VpnEngineAdapter adapter,
    bool immediateFirst = false,
    bool showInitialSpinner = false,
  }) {
    _pauseWarmLatencyMonitoring();
    if (_disposed ||
        _cancelRequested ||
        !state.isConnected ||
        adapter is! LiveLatencyMeasurableAdapter) {
      return;
    }
    if (!ref.read(windowVisibilityProvider)) {
      return;
    }
    final measurable = adapter as LiveLatencyMeasurableAdapter;
    if (immediateFirst) {
      unawaited(
        _measureWarmLatencyOnce(
          attemptId: attemptId,
          measurable: measurable,
          showSpinner: showInitialSpinner || state.latencyMs == null,
        ),
      );
    } else {
      _initialWarmLatencyTimer = Timer(initialWarmLatencyDelay, () {
        _initialWarmLatencyTimer = null;
        if (_disposed ||
            _cancelRequested ||
            attemptId != _connectAttemptSeq ||
            !state.isConnected ||
            !ref.read(windowVisibilityProvider)) {
          return;
        }
        unawaited(
          _measureWarmLatencyOnce(
            attemptId: attemptId,
            measurable: measurable,
            showSpinner: showInitialSpinner || state.latencyMs == null,
          ),
        );
      });
    }
    _warmLatencyTimer = Timer.periodic(warmLatencyRefreshInterval, (_) {
      if (_disposed ||
          _cancelRequested ||
          attemptId != _connectAttemptSeq ||
          !state.isConnected ||
          !ref.read(windowVisibilityProvider)) {
        _pauseWarmLatencyMonitoring();
        return;
      }
      unawaited(
        _measureWarmLatencyOnce(
          attemptId: attemptId,
          measurable: measurable,
        ),
      );
    });
  }

  void _pauseWarmLatencyMonitoring() {
    _initialWarmLatencyTimer?.cancel();
    _initialWarmLatencyTimer = null;
    _warmLatencyTimer?.cancel();
    _warmLatencyTimer = null;
  }

  void _resumeWarmLatencyMonitoring() {
    if (_disposed || _cancelRequested || !state.isConnected) return;
    final adapter = ref.read(vpnEngineAdapterProvider);
    final needsInitialPing = state.latencyMs == null;
    if (_warmLatencyTimer == null) {
      _startWarmLatencyMonitoring(
        attemptId: _connectAttemptSeq,
        adapter: adapter,
        immediateFirst: true,
        showInitialSpinner: needsInitialPing,
      );
    } else if (adapter is LiveLatencyMeasurableAdapter) {
      unawaited(
        _measureWarmLatencyOnce(
          attemptId: _connectAttemptSeq,
          measurable: adapter as LiveLatencyMeasurableAdapter,
          showSpinner: needsInitialPing,
        ),
      );
    }
  }

  /// Refreshes live end-to-end tunnel latency immediately on manual user
  /// request while connected (instead of running bogus direct server pings).
  /// Pass [minInterval] for UI surfaces (such as the clickable Home ping pill)
  /// to enforce anti-spam debounce between completed manual refreshes.
  Future<int?> refreshLiveLatencyNow({
    Duration minInterval = Duration.zero,
  }) async {
    if (_disposed || _cancelRequested || !state.isConnected) return null;
    if (state.isRefreshingLatency) return state.latencyMs;
    if (minInterval > Duration.zero && _lastManualLatencyRefreshAt != null) {
      final elapsed = _clock().difference(_lastManualLatencyRefreshAt!);
      if (elapsed >= Duration.zero && elapsed < minInterval) {
        return state.latencyMs;
      }
    }
    final adapter = ref.read(vpnEngineAdapterProvider);
    if (adapter is! LiveLatencyMeasurableAdapter) return null;
    state = state.copyWith(isRefreshingLatency: true);
    try {
      await _measureWarmLatencyOnce(
        attemptId: _connectAttemptSeq,
        measurable: adapter as LiveLatencyMeasurableAdapter,
        forceManual: true,
      );
      _lastManualLatencyRefreshAt = _clock();
      return state.latencyMs;
    } finally {
      if (!_disposed) {
        state = state.copyWith(isRefreshingLatency: false);
      }
    }
  }

  Future<void> _measureWarmLatencyOnce({
    required int attemptId,
    required LiveLatencyMeasurableAdapter measurable,
    bool forceManual = false,
    bool showSpinner = false,
  }) async {
    if (_disposed ||
        _cancelRequested ||
        attemptId != _connectAttemptSeq ||
        !state.isConnected) {
      return;
    }
    if (_warmLatencyInFlight) {
      if (!forceManual) return;
      // Wait briefly if a background tick is already finishing before probing fresh.
      while (_warmLatencyInFlight && !_disposed && !_cancelRequested) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      if (_disposed ||
          _cancelRequested ||
          attemptId != _connectAttemptSeq ||
          !state.isConnected) {
        return;
      }
    }
    _warmLatencyInFlight = true;
    if (showSpinner && !state.isRefreshingLatency) {
      state = state.copyWith(isRefreshingLatency: true);
    }
    try {
      final warmMs = await measurable.measureLiveLatencyMs();
      if (_disposed ||
          _cancelRequested ||
          attemptId != _connectAttemptSeq ||
          !state.isConnected) {
        return;
      }
      if (warmMs != null) {
        state = state.copyWith(
          latencyMs: warmMs,
          isRefreshingLatency: forceManual ? state.isRefreshingLatency : false,
        );
      } else if (showSpinner && !forceManual && state.isRefreshingLatency) {
        state = state.copyWith(isRefreshingLatency: false);
      }
    } finally {
      _warmLatencyInFlight = false;
      if (!_disposed &&
          showSpinner &&
          !forceManual &&
          state.isRefreshingLatency) {
        state = state.copyWith(isRefreshingLatency: false);
      }
    }
  }

  /// Debug-only instant state jump for inspecting all 4 Squircle states & SFX.
  void debugSetState(VpnConnectionStatus target) {
    if (!kDebugMode) return;
    _cancelTimers();
    final previous = state.status;

    switch (target) {
      case VpnConnectionStatus.idle:
        _transitionTo(VpnConnectionStatus.idle);
        if (previous == VpnConnectionStatus.connected) {
          _playEffect(AzadiSoundEffect.disconnected);
        } else {
          _playEffect(AzadiSoundEffect.tap);
        }
      case VpnConnectionStatus.connecting:
        _transitionTo(
          VpnConnectionStatus.connecting,
          activeTransport: 'Aether MASQUE',
          connectingStage: 'Aether MASQUE',
          latencyMs: 118,
        );
        _playEffect(AzadiSoundEffect.tap);
      case VpnConnectionStatus.connected:
        _transitionTo(
          VpnConnectionStatus.connected,
          activeTransport: 'Aether MASQUE',
          latencyMs: 46,
        );
        _playEffect(AzadiSoundEffect.connected);
      case VpnConnectionStatus.error:
        _transitionTo(
          VpnConnectionStatus.error,
          errorCode: VpnErrorCode.handshakeTimeout,
        );
        _playEffect(AzadiSoundEffect.error);
    }
  }

  /// Debug-only studio sequence matching `azadi-connect-button-studio.html`
  /// (`IDLE` -> `600ms` -> `CONNECTING` -> `2500ms` -> `CONNECTED` / `ERROR`).
  Future<void> debugRunSimulation({
    required bool succeed,
    bool includePreIdle = true,
  }) async {
    if (!kDebugMode) return;
    _cancelTimers();

    if (includePreIdle) {
      _transitionTo(VpnConnectionStatus.idle);
      _schedule(const Duration(milliseconds: 600), () {
        _enterSimulatedConnecting(succeed: succeed);
      });
    } else {
      _enterSimulatedConnecting(succeed: succeed);
    }
  }

  void _enterSimulatedConnecting({required bool succeed}) {
    _transitionTo(
      VpnConnectionStatus.connecting,
      activeTransport: 'Aether MASQUE',
      connectingStage: 'Aether MASQUE',
      latencyMs: 118,
    );
    _schedule(const Duration(milliseconds: 2500), () {
      if (succeed) {
        _transitionTo(
          VpnConnectionStatus.connected,
          activeTransport: 'Aether MASQUE',
          latencyMs: 46,
        );
        _playEffect(AzadiSoundEffect.connected);
      } else {
        _transitionTo(
          VpnConnectionStatus.error,
          errorCode: VpnErrorCode.handshakeTimeout,
        );
        _playEffect(AzadiSoundEffect.error);
      }
    });
  }

  void _transitionTo(
    VpnConnectionStatus nextStatus, {
    String? activeTransport,
    String? connectingStage,
    WarpConnectionStage warpStage = WarpConnectionStage.none,
    bool isReconnecting = false,
    bool isRefreshingLatency = false,
    int? latencyMs,
    int sessionTotalDownBytes = 0,
    int sessionTotalUpBytes = 0,
    VpnErrorCode errorCode = VpnErrorCode.none,
    DateTime? connectedAtOverride,
  }) {
    final now = _clock();
    final resolvedWarpStage = switch (nextStatus) {
      VpnConnectionStatus.idle => WarpConnectionStage.none,
      VpnConnectionStatus.connecting => warpStage,
      VpnConnectionStatus.connected => warpStage,
      VpnConnectionStatus.error => warpStage,
    };
    state = VpnSessionState(
      status: nextStatus,
      activeTransport: nextStatus == VpnConnectionStatus.idle ||
              nextStatus == VpnConnectionStatus.error
          ? null
          : activeTransport,
      connectingStage:
          nextStatus == VpnConnectionStatus.connecting ? connectingStage : null,
      warpStage: resolvedWarpStage,
      isReconnecting:
          nextStatus == VpnConnectionStatus.connecting && isReconnecting,
      isRefreshingLatency:
          nextStatus == VpnConnectionStatus.connected && isRefreshingLatency,
      latencyMs: nextStatus == VpnConnectionStatus.idle ||
              nextStatus == VpnConnectionStatus.error
          ? null
          : latencyMs,
      sessionTotalDownBytes: nextStatus == VpnConnectionStatus.connected
          ? sessionTotalDownBytes
          : 0,
      sessionTotalUpBytes: nextStatus == VpnConnectionStatus.connected
          ? sessionTotalUpBytes
          : 0,
      errorCode: nextStatus == VpnConnectionStatus.error
          ? errorCode
          : VpnErrorCode.none,
      connectedAt: nextStatus == VpnConnectionStatus.connected
          ? (connectedAtOverride ?? now)
          : null,
      transitionSeq: state.transitionSeq + 1,
    );
    ref
        .read(tunnelConnectedFlagProvider.notifier)
        .setConnected(nextStatus == VpnConnectionStatus.connected);
  }

  void _playEffect(AzadiSoundEffect effect) {
    final settings = ref.read(settingsProvider);
    ref.read(audioServiceProvider).playFireAndForget(
          effect,
          settings: settings,
        );
  }

  void _schedule(Duration delay, VoidCallback action) {
    final timer = Timer(delay, () {
      if (_disposed) return;
      action();
    });
    _pendingTimers.add(timer);
  }

  void _cancelTimers() {
    _healthWatchdogTimer?.cancel();
    _healthWatchdogTimer = null;
    _pauseWarmLatencyMonitoring();
    for (final timer in _pendingTimers) {
      timer.cancel();
    }
    _pendingTimers.clear();
  }
}

final vpnControllerProvider =
    NotifierProvider<VpnController, VpnSessionState>(VpnController.new);

/// Isolated 1-second session duration stream so updating the `HH:MM:SS`
/// timer never rebuilds the 60fps Squircle Connect button.
final sessionElapsedSecondsProvider = StreamProvider<int>((ref) {
  final connectedAt =
      ref.watch(vpnControllerProvider.select((s) => s.connectedAt));
  if (connectedAt == null) {
    return Stream<int>.value(0);
  }

  return Stream<int>.multi((controller) {
    void emit() {
      final elapsed = DateTime.now().difference(connectedAt).inSeconds;
      controller.add(elapsed < 0 ? 0 : elapsed);
    }

    emit();
    final timer = Timer.periodic(const Duration(seconds: 1), (_) => emit());
    controller.onCancel = timer.cancel;
  });
});

/// Formats elapsed seconds strictly as zero-padded `HH:MM:SS` for tabular-nums display.
String formatSessionDuration(int totalSeconds) {
  final safe = totalSeconds < 0 ? 0 : totalSeconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final seconds = safe % 60;
  return '${hours.toString().padLeft(2, '0')}:'
      '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}
