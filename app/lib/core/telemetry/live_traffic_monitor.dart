import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/endpoint_constants.dart';
import '../vpn/vpn_controller.dart';
import '../vpn/vpn_state.dart';

@immutable
class TrafficSample {
  const TrafficSample({
    required this.downBytesPerSec,
    required this.upBytesPerSec,
  });

  final double downBytesPerSec;
  final double upBytesPerSec;
}

@immutable
class LiveTelemetryState {
  const LiveTelemetryState({
    this.downBytesPerSec = 0,
    this.upBytesPerSec = 0,
    this.totalDownBytes = 0,
    this.totalUpBytes = 0,
    this.exitIp,
    this.ipMasked = false,
    this.history = const <TrafficSample>[],
  });

  final double downBytesPerSec;
  final double upBytesPerSec;
  final int totalDownBytes;
  final int totalUpBytes;

  /// Populated strictly while `status == VpnConnectionStatus.connected`.
  /// Strictly `null` when disconnected/connecting/error (`--.--.--.--`).
  final String? exitIp;
  final bool ipMasked;
  final List<TrafficSample> history;

  LiveTelemetryState copyWith({
    double? downBytesPerSec,
    double? upBytesPerSec,
    int? totalDownBytes,
    int? totalUpBytes,
    String? exitIp,
    bool clearExitIp = false,
    bool? ipMasked,
    List<TrafficSample>? history,
  }) {
    return LiveTelemetryState(
      downBytesPerSec: downBytesPerSec ?? this.downBytesPerSec,
      upBytesPerSec: upBytesPerSec ?? this.upBytesPerSec,
      totalDownBytes: totalDownBytes ?? this.totalDownBytes,
      totalUpBytes: totalUpBytes ?? this.totalUpBytes,
      exitIp: clearExitIp ? null : (exitIp ?? this.exitIp),
      ipMasked: ipMasked ?? this.ipMasked,
      history: history ?? this.history,
    );
  }
}

/// Reads real-time download/upload throughput from `sing-box` loopback Clash
/// API (`127.0.0.1:18290/traffic`) ONLY while connected (`VpnConnectionStatus.connected`).
/// Never polls or exposes real ISP IP when disconnected.
class LiveTrafficMonitorNotifier extends Notifier<LiveTelemetryState> {
  static const int maxHistoryPoints = 32;
  HttpClient? _trafficClient;
  StreamSubscription<String>? _trafficSub;
  Timer? _retryTimer;
  bool _activeConnected = false;

  @override
  LiveTelemetryState build() {
    ref.listen<VpnConnectionStatus>(
      vpnControllerProvider.select((s) => s.status),
      (prev, next) {
        if (next == VpnConnectionStatus.connected) {
          if (prev != VpnConnectionStatus.connected) {
            _startMonitoring();
          }
        } else {
          _stopMonitoring();
        }
      },
    );

    ref.onDispose(_disposeNetwork);
    return const LiveTelemetryState();
  }

  void toggleIpMask() {
    state = state.copyWith(ipMasked: !state.ipMasked);
  }

  void _startMonitoring() {
    _activeConnected = true;
    state = LiveTelemetryState(ipMasked: state.ipMasked);
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _connectClashTrafficStream();
    unawaited(_lookupTunnelExitIpOnce());
  }

  void _stopMonitoring() {
    _activeConnected = false;
    _disposeNetwork();
    state = LiveTelemetryState(ipMasked: state.ipMasked);
  }

  void _disposeNetwork() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _trafficSub?.cancel();
    _trafficSub = null;
    _trafficClient?.close(force: true);
    _trafficClient = null;
  }

  void _connectClashTrafficStream() {
    if (!_activeConnected) return;
    _trafficSub?.cancel();
    _trafficClient?.close(force: true);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2);
    _trafficClient = client;

    client
        .get(EndpointConstants.clashApiHost, EndpointConstants.clashApiPort,
            '/traffic')
        .then((req) => req.close())
        .then((resp) {
      if (!_activeConnected) return;
      _trafficSub = resp
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (!_activeConnected) return;
          final trimmed = line.trim();
          if (trimmed.isEmpty) return;
          try {
            final decoded = jsonDecode(trimmed);
            if (decoded is Map<String, Object?>) {
              final down = (decoded['down'] as num?)?.toDouble() ?? 0.0;
              final up = (decoded['up'] as num?)?.toDouble() ?? 0.0;
              _recordSample(downBps: down, upBps: up);
            }
          } on Object {
            // Ignore partial chunk lines safely.
          }
        },
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    }).catchError((_) {
      _scheduleReconnect();
    });
  }

  void _scheduleReconnect() {
    if (!_activeConnected) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 2), () {
      if (_activeConnected) {
        _connectClashTrafficStream();
      }
    });
  }

  void _recordSample({required double downBps, required double upBps}) {
    final safeDown = downBps < 0 ? 0.0 : downBps;
    final safeUp = upBps < 0 ? 0.0 : upBps;
    final nextHistory = List<TrafficSample>.from(state.history)
      ..add(TrafficSample(downBytesPerSec: safeDown, upBytesPerSec: safeUp));
    if (nextHistory.length > maxHistoryPoints) {
      nextHistory.removeRange(0, nextHistory.length - maxHistoryPoints);
    }

    state = state.copyWith(
      downBytesPerSec: safeDown,
      upBytesPerSec: safeUp,
      totalDownBytes: state.totalDownBytes + safeDown.round(),
      totalUpBytes: state.totalUpBytes + safeUp.round(),
      history: List<TrafficSample>.unmodifiable(nextHistory),
    );
  }

  /// Queries tunnel exit IP strictly over HTTPS when CONNECTED. Never runs while
  /// disconnected and never logs or persists the IP anywhere.
  Future<void> _lookupTunnelExitIpOnce() async {
    if (!_activeConnected) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      for (final rawUrl in EndpointConstants.connectedExitIpLookupUrls) {
        if (!_activeConnected) return;
        try {
          final uri = Uri.parse(rawUrl);
          final req = await client.getUrl(uri);
          final resp = await req.close().timeout(const Duration(seconds: 4));
          if (resp.statusCode == 200) {
            final body = await resp
                .transform(utf8.decoder)
                .join()
                .timeout(const Duration(seconds: 3));
            final parsedIp = _extractIpFromBody(body);
            if (parsedIp != null && _activeConnected) {
              state = state.copyWith(exitIp: parsedIp);
              return;
            }
          }
        } on Object {
          // Try next endpoint quietly.
        }
      }
    } finally {
      client.close(force: true);
    }
  }

  static String? _extractIpFromBody(String body) {
    final lines = const LineSplitter().convert(body);
    for (final line in lines) {
      if (line.startsWith('ip=')) {
        final candidate = line.substring(3).trim();
        if (InternetAddress.tryParse(candidate) != null) return candidate;
      }
    }
    final trimmed = body.trim();
    if (InternetAddress.tryParse(trimmed) != null) {
      return trimmed;
    }
    return null;
  }
}

final liveTrafficMonitorProvider =
    NotifierProvider<LiveTrafficMonitorNotifier, LiveTelemetryState>(
  LiveTrafficMonitorNotifier.new,
);
