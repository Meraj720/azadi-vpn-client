import 'package:material_ui/material_ui.dart';

/// Canonical 4-state VPN connection lifecycle matching docs/02 Section 8 &
/// assets/azadi-connect-button-studio.html.
enum VpnConnectionStatus {
  idle,
  connecting,
  connected,
  error,
}

/// Structured WARP (`Aether v2.4.0+`) connection stages exposed to the
/// controller/state layer for Phase M6.5-D live UI status pills (`docs/08` §3 & §6).
enum WarpConnectionStage {
  none,
  scanningEndpoints,
  quickReconnecting,
  connected,
  failed,
}

/// Sanitized connection failure categories surfaced to the UI without leaking
/// user traffic, destination IPs, or raw credentials.
enum VpnErrorCode {
  none,
  handshakeTimeout,
  coreEngineNotConnected,
  networkUnavailable,
  vpnPermissionDenied,
  disclosureDeclined,
  globalNodeUnavailable,
}

@immutable
class VpnSessionState {
  const VpnSessionState({
    this.status = VpnConnectionStatus.idle,
    this.activeTransport,
    this.connectingStage,
    this.warpStage = WarpConnectionStage.none,
    this.isReconnecting = false,
    this.isRefreshingLatency = false,
    this.latencyMs,
    this.sessionTotalDownBytes = 0,
    this.sessionTotalUpBytes = 0,
    this.errorCode = VpnErrorCode.none,
    this.connectedAt,
    this.transitionSeq = 0,
  });

  final VpnConnectionStatus status;
  final String? activeTransport;
  final String? connectingStage;
  final WarpConnectionStage warpStage;
  final bool isReconnecting;
  final bool isRefreshingLatency;
  final int? latencyMs;
  final int sessionTotalDownBytes;
  final int sessionTotalUpBytes;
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
    String? connectingStage,
    bool clearConnectingStage = false,
    WarpConnectionStage? warpStage,
    bool? isReconnecting,
    bool? isRefreshingLatency,
    int? latencyMs,
    bool clearLatency = false,
    int? sessionTotalDownBytes,
    int? sessionTotalUpBytes,
    VpnErrorCode? errorCode,
    DateTime? connectedAt,
    bool clearConnectedAt = false,
    int? transitionSeq,
  }) {
    return VpnSessionState(
      status: status ?? this.status,
      activeTransport:
          clearActiveTransport ? null : (activeTransport ?? this.activeTransport),
      connectingStage:
          clearConnectingStage ? null : (connectingStage ?? this.connectingStage),
      warpStage: warpStage ?? this.warpStage,
      isReconnecting: isReconnecting ?? this.isReconnecting,
      isRefreshingLatency: isRefreshingLatency ?? this.isRefreshingLatency,
      latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
      sessionTotalDownBytes:
          sessionTotalDownBytes ?? this.sessionTotalDownBytes,
      sessionTotalUpBytes: sessionTotalUpBytes ?? this.sessionTotalUpBytes,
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
            other.connectingStage == connectingStage &&
            other.warpStage == warpStage &&
            other.isReconnecting == isReconnecting &&
            other.isRefreshingLatency == isRefreshingLatency &&
            other.latencyMs == latencyMs &&
            other.sessionTotalDownBytes == sessionTotalDownBytes &&
            other.sessionTotalUpBytes == sessionTotalUpBytes &&
            other.errorCode == errorCode &&
            other.connectedAt == connectedAt &&
            other.transitionSeq == transitionSeq);
  }

  @override
  int get hashCode => Object.hash(
        status,
        activeTransport,
        connectingStage,
        warpStage,
        isReconnecting,
        isRefreshingLatency,
        latencyMs,
        sessionTotalDownBytes,
        sessionTotalUpBytes,
        errorCode,
        connectedAt,
        transitionSeq,
      );
}
