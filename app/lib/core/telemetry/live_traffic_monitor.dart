import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/window/window_bridge.dart';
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
    this.exitCountryCode,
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

  /// 2-letter ISO exit country resolved from tunnel trace while connected.
  final String? exitCountryCode;
  final bool ipMasked;
  final List<TrafficSample> history;

  LiveTelemetryState copyWith({
    double? downBytesPerSec,
    double? upBytesPerSec,
    int? totalDownBytes,
    int? totalUpBytes,
    String? exitIp,
    bool clearExitIp = false,
    String? exitCountryCode,
    bool clearExitCountryCode = false,
    bool? ipMasked,
    List<TrafficSample>? history,
  }) {
    return LiveTelemetryState(
      downBytesPerSec: downBytesPerSec ?? this.downBytesPerSec,
      upBytesPerSec: upBytesPerSec ?? this.upBytesPerSec,
      totalDownBytes: totalDownBytes ?? this.totalDownBytes,
      totalUpBytes: totalUpBytes ?? this.totalUpBytes,
      exitIp: clearExitIp ? null : (exitIp ?? this.exitIp),
      exitCountryCode: clearExitCountryCode
          ? null
          : (exitCountryCode ?? this.exitCountryCode),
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
  bool _isWindowVisible = true;

  @visibleForTesting
  bool get isTelemetryPollingActive => _activeConnected && _isWindowVisible;

  @override
  LiveTelemetryState build() {
    _isWindowVisible = ref.read(windowVisibilityProvider);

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

    ref.listen<(int, int)>(
      vpnControllerProvider.select(
        (s) => (s.sessionTotalDownBytes, s.sessionTotalUpBytes),
      ),
      (_, totals) {
        if (!_activeConnected) return;
        hydrateSessionTotals(
          downBytes: totals.$1,
          upBytes: totals.$2,
        );
      },
    );

    ref.listen<bool>(
      windowVisibilityProvider,
      (_, visible) {
        _isWindowVisible = visible;
        if (!_activeConnected) return;
        if (visible) {
          _resumeMonitoringOnVisible();
        } else {
          _pauseMonitoringWhenHidden();
        }
      },
    );

    ref.onDispose(_disposeNetwork);
    final initialVpn = ref.read(vpnControllerProvider);
    if (initialVpn.status == VpnConnectionStatus.connected) {
      unawaited(
        Future<void>.microtask(() {
          if (ref.read(vpnControllerProvider).status ==
              VpnConnectionStatus.connected) {
            _startMonitoring();
          }
        }),
      );
      return LiveTelemetryState(
        totalDownBytes: initialVpn.sessionTotalDownBytes,
        totalUpBytes: initialVpn.sessionTotalUpBytes,
      );
    }
    return const LiveTelemetryState();
  }

  /// Monotonically merges cumulative native / Clash API session byte counters
  /// into live UI totals without resetting elapsed traffic on Android Recents
  /// restart or Windows Tray hide/restore.
  void hydrateSessionTotals({
    required int downBytes,
    required int upBytes,
  }) {
    if (!_activeConnected) return;
    final nextDown = math.max(state.totalDownBytes, downBytes < 0 ? 0 : downBytes);
    final nextUp = math.max(state.totalUpBytes, upBytes < 0 ? 0 : upBytes);
    if (nextDown != state.totalDownBytes || nextUp != state.totalUpBytes) {
      state = state.copyWith(
        totalDownBytes: nextDown,
        totalUpBytes: nextUp,
      );
    }
  }

  /// One-shot loopback Clash API `/connections` query returning cumulative
  /// session `{downloadTotal, uploadTotal}` maintained inside `sing-box`.
  static Future<({int downBytes, int upBytes})?> fetchClashSessionTotals({
    required int clashApiPort,
  }) async {
    if (clashApiPort < 1024 ||
        clashApiPort > 65535 ||
        kIsWeb ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = const Duration(milliseconds: 500);
    try {
      final req = await client.get(
        EndpointConstants.clashApiHost,
        clashApiPort,
        '/connections',
      );
      final resp =
          await req.close().timeout(const Duration(milliseconds: 600));
      if (resp.statusCode != 200) return null;
      final body = await resp
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(milliseconds: 600));
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final dl = (decoded['downloadTotal'] as num?)?.toInt() ?? -1;
        final ul = (decoded['uploadTotal'] as num?)?.toInt() ?? -1;
        if (dl >= 0 && ul >= 0) {
          return (downBytes: dl, upBytes: ul);
        }
      }
      return null;
    } on Object {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _syncClashSessionTotalsOnce() async {
    if (!_activeConnected) return;
    final clashPort = ref.read(activeClashApiPortProvider);
    final totals = await fetchClashSessionTotals(clashApiPort: clashPort);
    if (totals != null && _activeConnected) {
      hydrateSessionTotals(
        downBytes: totals.downBytes,
        upBytes: totals.upBytes,
      );
    }
  }

  void toggleIpMask() {
    state = state.copyWith(ipMasked: !state.ipMasked);
  }

  void _startMonitoring() {
    _activeConnected = true;
    final vpn = ref.read(vpnControllerProvider);
    state = LiveTelemetryState(
      ipMasked: state.ipMasked,
      totalDownBytes: math.max(state.totalDownBytes, vpn.sessionTotalDownBytes),
      totalUpBytes: math.max(state.totalUpBytes, vpn.sessionTotalUpBytes),
    );
    if (!_isWindowVisible ||
        kIsWeb ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _connectClashTrafficStream();
    unawaited(_syncClashSessionTotalsOnce());
    unawaited(_lookupTunnelExitIpOnce());
  }

  void _pauseMonitoringWhenHidden() {
    _disposeNetwork();
    state = state.copyWith(
      downBytesPerSec: 0,
      upBytesPerSec: 0,
    );
  }

  void _resumeMonitoringOnVisible() {
    if (!_activeConnected ||
        !_isWindowVisible ||
        kIsWeb ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    _connectClashTrafficStream();
    unawaited(_syncClashSessionTotalsOnce());
    if (state.exitIp == null) {
      unawaited(_lookupTunnelExitIpOnce());
    }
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
    if (!_activeConnected || !_isWindowVisible) return;
    _trafficSub?.cancel();
    _trafficClient?.close(force: true);

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2);
    _trafficClient = client;

    final clashPort = ref.read(activeClashApiPortProvider);
    client
        .get(EndpointConstants.clashApiHost, clashPort, '/traffic')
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
    if (!_activeConnected || !_isWindowVisible) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 2), () {
      if (_activeConnected && _isWindowVisible) {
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
    final loopbackPort = ref.read(activeLoopbackProxyPortProvider);
    if (loopbackPort != null && loopbackPort > 0) {
      client.findProxy = (_) => 'PROXY 127.0.0.1:$loopbackPort';
    }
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
            final parsed = extractTraceIpAndCountry(body);
            if (parsed.ip != null && _activeConnected) {
              state = state.copyWith(
                exitIp: parsed.ip,
                exitCountryCode: parsed.countryCode,
              );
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

  /// Extracts IP and optional 2-letter `loc=` country code from Cloudflare trace
  /// or plain-IP responses without persisting any PII.
  static ({String? ip, String? countryCode}) extractTraceIpAndCountry(
    String body,
  ) {
    String? foundIp;
    String? foundCountry;
    final lines = const LineSplitter().convert(body);
    for (final line in lines) {
      if (line.startsWith('ip=')) {
        final candidate = line.substring(3).trim();
        if (InternetAddress.tryParse(candidate) != null) {
          foundIp = candidate;
        }
      } else if (line.startsWith('loc=')) {
        final cc = line.substring(4).trim().toUpperCase();
        if (cc.length == 2 &&
            cc != 'XX' &&
            cc != 'T1' &&
            RegExp(r'^[A-Z]{2}$').hasMatch(cc)) {
          foundCountry = cc;
        }
      }
    }
    if (foundIp != null) {
      return (ip: foundIp, countryCode: foundCountry);
    }
    final trimmed = body.trim();
    if (InternetAddress.tryParse(trimmed) != null) {
      return (ip: trimmed, countryCode: foundCountry);
    }
    return (ip: null, countryCode: null);
  }
}

class ActiveClashApiPortNotifier extends Notifier<int> {
  @override
  int build() => EndpointConstants.clashApiPort;

  void setPort(int port) {
    if (port >= 1024 && port <= 65535) {
      state = port;
    }
  }
}

/// Tracks the active local Clash API port (defaults to 18290, or dynamic free
/// fallback if 18290 was occupied by another app on Windows/Android).
final activeClashApiPortProvider =
    NotifierProvider<ActiveClashApiPortNotifier, int>(
  ActiveClashApiPortNotifier.new,
);

class ActiveLoopbackProxyPortNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  void setPort(int? port) {
    if (port == null || port < 1024 || port > 65535) {
      state = null;
    } else {
      state = port;
    }
  }
}

/// Tracks the active local `sing-box` loopback mixed proxy port on Android
/// (`127.0.0.1:<port>`) so exit-IP lookups and warm tunnel probes traverse the
/// VPN tunnel even though `me.azadivpn.app` is excluded from Android TUN.
final activeLoopbackProxyPortProvider =
    NotifierProvider<ActiveLoopbackProxyPortNotifier, int?>(
  ActiveLoopbackProxyPortNotifier.new,
);

final liveTrafficMonitorProvider =
    NotifierProvider<LiveTrafficMonitorNotifier, LiveTelemetryState>(
  LiveTrafficMonitorNotifier.new,
);
