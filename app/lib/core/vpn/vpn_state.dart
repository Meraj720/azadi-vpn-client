import 'package:material_ui/material_ui.dart';

/// Canonical 4-state VPN connection lifecycle matching docs/02 Section 8 &
/// assets/azadi-connect-button-studio.html.
enum VpnConnectionStatus {
  idle,
  connecting,
  connected,
  error,
}

/// Sanitized connection failure categories surfaced to the UI without leaking
/// user traffic, destination IPs, or raw credentials.
enum VpnErrorCode {
  none,
  handshakeTimeout,
  coreEngineNotConnected,
  networkUnavailable,
}

@immutable
class VpnSessionState {
  const VpnSessionState({
    this.status = VpnConnectionStatus.idle,
    this.activeTransport,
    this.latencyMs,
    this.errorCode = VpnErrorCode.none,
    this.connectedAt,
    this.transitionSeq = 0,
  });

  final VpnConnectionStatus status;
  final String? activeTransport;
  final int? latencyMs;
  final VpnErrorCode errorCode;
  final DateTime? connectedAt;

  /// Monotonic counter incremented on state entries so one-shot choreography
  /// (Connected spring-lock / Error tactile shake) replays deterministically.
  final int transitionSeq;

  bool get isIdle => status == VpnConnectionStatus.idle;
  bool get isConnecting => status == VpnConnectionStatus.connecting;
  bool get isConnected => status == VpnConnectionStatus.connected;
  bool get isError => status == VpnConnectionStatus.error;

  VpnSessionState copyWith({
    VpnConnectionStatus? status,
    String? activeTransport,
    bool clearActiveTransport = false,
    int? latencyMs,
    bool clearLatency = false,
    VpnErrorCode? errorCode,
    DateTime? connectedAt,
    bool clearConnectedAt = false,
    int? transitionSeq,
  }) {
    return VpnSessionState(
      status: status ?? this.status,
      activeTransport:
          clearActiveTransport ? null : (activeTransport ?? this.activeTransport),
      latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
      errorCode: errorCode ?? this.errorCode,
      connectedAt: clearConnectedAt ? null : (connectedAt ?? this.connectedAt),
      transitionSeq: transitionSeq ?? this.transitionSeq,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is VpnSessionState &&
            other.status == status &&
            other.activeTransport == activeTransport &&
            other.latencyMs == latencyMs &&
            other.errorCode == errorCode &&
            other.connectedAt == connectedAt &&
            other.transitionSeq == transitionSeq);
  }

  @override
  int get hashCode => Object.hash(
        status,
        activeTransport,
        latencyMs,
        errorCode,
        connectedAt,
        transitionSeq,
      );
}
