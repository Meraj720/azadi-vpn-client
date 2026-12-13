import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

/// Manages `Aether` `--quick-reconnect` gateway cache (`aether-*-lastconn.toml`)
/// and enforces `docs/08` §3 cache invalidation triggers:
/// 1. Network interface / carrier change (Zero-PII local SHA-256 fingerprint).
/// 2. `2` consecutive handshake failures within `5` seconds.
class AetherQuickReconnectManager {
  AetherQuickReconnectManager({
    DateTime Function()? nowUtc,
    Future<String> Function()? networkFingerprintReader,
  })  : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc()),
        _networkFingerprintReader =
            networkFingerprintReader ?? defaultNetworkFingerprintReader;

  static const Duration failureWindow = Duration(seconds: 5);
  static const int failuresThreshold = 2;

  final DateTime Function() _nowUtc;
  final Future<String> Function() _networkFingerprintReader;

  String? _lastNetworkFingerprint;
  DateTime? _firstFailureUtc;
  int _consecutiveFailures = 0;
  bool _forceFullScanPending = false;

  bool get isForceFullScanPending => _forceFullScanPending;
  int get consecutiveFailuresInWindow => _consecutiveFailures;
  String? get lastNetworkFingerprint => _lastNetworkFingerprint;

  void requestFullScan() {
    _forceFullScanPending = true;
  }

  /// Checks whether any `aether-*-lastconn.toml` quick-reconnect cache exists in [dir].
  static Future<bool> hasLastConnCacheInDir(Directory dir) async {
    try {
      if (!await dir.exists()) return false;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last.toLowerCase();
          if (name.startsWith('aether-') && name.endsWith('-lastconn.toml')) {
            if (await entity.length() > 0) {
              return true;
            }
          }
        }
      }
    } on Object {
      // Ignore filesystem errors safely.
    }
    return false;
  }

  /// Deletes all `aether-*-lastconn.toml` files in [dir] while preserving
  /// `aether-masque.toml` / `aether-wg.toml` WARP device registration identities.
  static Future<int> deleteLastConnCacheInDir(Directory dir) async {
    var deleted = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last.toLowerCase();
          if (name.startsWith('aether-') && name.endsWith('-lastconn.toml')) {
            try {
              await entity.delete();
              deleted++;
            } on Object {
              // Ignore locked file errors safely.
            }
          }
        }
      }
    } on Object {
      // Ignore filesystem errors safely.
    }
    return deleted;
  }

  /// Computes a zero-PII SHA-256 fingerprint of active non-loopback, non-TUN
  /// network interfaces and IP families so carrier/Wi-Fi switches are detected
  /// locally without logging or transmitting user IPs or SSIDs.
  static Future<String> defaultNetworkFingerprintReader() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return 'test-net';
    }
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final descriptors = <String>[];
      for (final iface in interfaces) {
        final lowerName = iface.name.toLowerCase();
        if (lowerName.contains('tun') ||
            lowerName.contains('wintun') ||
            lowerName.contains('azadi')) {
          continue;
        }
        final families = iface.addresses
            .map((a) => a.type == InternetAddressType.IPv6 ? 'v6' : 'v4')
            .toSet()
            .toList()
          ..sort();
        if (families.isNotEmpty) {
          descriptors.add('${iface.name}:${families.join('+')}');
        }
      }
      descriptors.sort();
      final hash = await Sha256().hash(utf8.encode(descriptors.join('|')));
      return base64Url.encode(hash.bytes);
    } on Object {
      return 'unknown';
    }
  }

  /// Checks for network/carrier change prior to connecting. If changed (or a
  /// previous failure threshold invalidated the cache), clears `lastconn.toml`
  /// via [invalidateCache] and returns `true` (meaning run full endpoint scan).
  Future<bool> prepareBeforeConnect({
    required Future<void> Function() invalidateCache,
  }) async {
    final currentFp = await _networkFingerprintReader();
    final networkChanged = _lastNetworkFingerprint != null &&
        currentFp != 'unknown' &&
        _lastNetworkFingerprint != 'unknown' &&
        _lastNetworkFingerprint != currentFp;

    if (networkChanged || _forceFullScanPending) {
      await invalidateCache();
      _forceFullScanPending = false;
      _consecutiveFailures = 0;
      _firstFailureUtc = null;
      _lastNetworkFingerprint = currentFp;
      return true;
    }

    _lastNetworkFingerprint ??= currentFp;
    return false;
  }

  /// Records a WARP handshake failure. If `2` consecutive failures occur within
  /// `5` seconds, deletes cached `aether-*-lastconn.toml` via [invalidateCache],
  /// arms full scan for the next attempt, and returns `true`.
  Future<bool> recordHandshakeFailure({
    required Future<void> Function() invalidateCache,
  }) async {
    final now = _nowUtc().toUtc();
    if (_firstFailureUtc == null ||
        now.difference(_firstFailureUtc!) > failureWindow) {
      _firstFailureUtc = now;
      _consecutiveFailures = 1;
      return false;
    }

    _consecutiveFailures++;
    if (_consecutiveFailures >= failuresThreshold) {
      _consecutiveFailures = 0;
      _firstFailureUtc = null;
      _forceFullScanPending = true;
      await invalidateCache();
      return true;
    }
    return false;
  }

  Future<void> recordHandshakeSuccess() async {
    _consecutiveFailures = 0;
    _firstFailureUtc = null;
    _forceFullScanPending = false;
    _lastNetworkFingerprint = await _networkFingerprintReader();
  }
}
