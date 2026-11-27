import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/settings/settings_provider.dart';
import '../audio/audio_service.dart';
import '../audio/sound_effect.dart';
import 'vpn_state.dart';

/// Bridge contract implemented by native Android (M3) and Windows (M4) engines.
abstract class VpnEngineAdapter {
  Future<void> connect();
  Future<void> disconnect();
}

/// Default adapter prior to M3/M4 native tunnel integration. Never fabricates a
/// fake connected session in release builds.
class UnconfiguredVpnEngineAdapter implements VpnEngineAdapter {
  const UnconfiguredVpnEngineAdapter();

  @override
  Future<void> connect() async {
    throw StateError('Native VPN core engine is scheduled for M3/M4.');
  }

  @override
  Future<void> disconnect() async {}
}

final vpnEngineAdapterProvider = Provider<VpnEngineAdapter>((ref) {
  return const UnconfiguredVpnEngineAdapter();
});

/// Riverpod state machine for Azadi VPN's 4-state connection flow (`IDLE`,
/// `CONNECTING`, `CONNECTED`, `ERROR`) and synchronized sonic cues.
class VpnController extends Notifier<VpnSessionState> {
  final List<Timer> _pendingTimers = <Timer>[];
  DateTime Function() _clock = DateTime.now;
  bool _disposed = false;

  @override
  VpnSessionState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _cancelTimers();
    });
    return const VpnSessionState();
  }

  /// Overrides clock in tests for deterministic duration assertions.
  @visibleForTesting
  void setClockForTesting(DateTime Function() clock) {
    _clock = clock;
  }

  /// Handles tapping the primary Squircle Connect button.
  Future<void> handlePrimaryTap() async {
    _playEffect(AzadiSoundEffect.tap);

    switch (state.status) {
      case VpnConnectionStatus.idle:
      case VpnConnectionStatus.error:
        await _initiateConnect();
      case VpnConnectionStatus.connecting:
        // Cancel handshake in flight: play ONLY tap (never disconnected cue).
        _cancelTimers();
        _transitionTo(VpnConnectionStatus.idle);
      case VpnConnectionStatus.connected:
        await disconnect();
    }
  }

  Future<void> _initiateConnect() async {
    _cancelTimers();
    if (kDebugMode) {
      await debugRunSimulation(succeed: true, includePreIdle: false);
      return;
    }

    _transitionTo(
      VpnConnectionStatus.connecting,
      activeTransport: 'Aether MASQUE',
    );
    try {
      await ref.read(vpnEngineAdapterProvider).connect();
      _transitionTo(
        VpnConnectionStatus.connected,
        activeTransport: 'Aether MASQUE',
        latencyMs: 46,
      );
      _playEffect(AzadiSoundEffect.connected);
    } on Object {
      _transitionTo(
        VpnConnectionStatus.error,
        errorCode: VpnErrorCode.coreEngineNotConnected,
      );
      _playEffect(AzadiSoundEffect.error);
    }
  }

  /// Terminates an active session and triggers the disconnected chime.
  Future<void> disconnect() async {
    final wasConnected = state.isConnected;
    _cancelTimers();
    await ref.read(vpnEngineAdapterProvider).disconnect();
    _transitionTo(VpnConnectionStatus.idle);
    if (wasConnected) {
      _playEffect(AzadiSoundEffect.disconnected);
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
    int? latencyMs,
    VpnErrorCode errorCode = VpnErrorCode.none,
  }) {
    final now = _clock();
    state = VpnSessionState(
      status: nextStatus,
      activeTransport: nextStatus == VpnConnectionStatus.idle ||
              nextStatus == VpnConnectionStatus.error
          ? null
          : activeTransport,
      latencyMs: nextStatus == VpnConnectionStatus.idle ||
              nextStatus == VpnConnectionStatus.error
          ? null
          : latencyMs,
      errorCode: nextStatus == VpnConnectionStatus.error
          ? errorCode
          : VpnErrorCode.none,
      connectedAt: nextStatus == VpnConnectionStatus.connected ? now : null,
      transitionSeq: state.transitionSeq + 1,
    );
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
