import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidPreparedRuleSets {
  const AndroidPreparedRuleSets({
    required this.geoipIrPath,
    required this.geositeIrPath,
    required this.dataDir,
  });

  final String geoipIrPath;
  final String geositeIrPath;
  final String dataDir;
}

class AndroidCoreConnectResult {
  const AndroidCoreConnectResult({
    required this.engineKey,
    required this.transportLabel,
    required this.latencyMs,
    this.usedHevFallback = false,
  });

  final String engineKey;
  final String transportLabel;
  final int latencyMs;
  final bool usedHevFallback;
}

class AndroidVpnStatusEvent {
  const AndroidVpnStatusEvent({
    required this.status,
    this.engineKey,
    this.transportLabel,
    this.latencyMs,
    this.errorCode,
    this.isReconnecting = false,
  });

  final String status;
  final String? engineKey;
  final String? transportLabel;
  final int? latencyMs;
  final String? errorCode;
  final bool isReconnecting;

  factory AndroidVpnStatusEvent.fromMap(Map<Object?, Object?> map) {
    return AndroidVpnStatusEvent(
      status: map['status'] as String? ?? 'idle',
      engineKey: map['engineKey'] as String?,
      transportLabel: map['transportLabel'] as String?,
      latencyMs: (map['latencyMs'] as num?)?.toInt(),
      errorCode: map['errorCode'] as String?,
      isReconnecting: map['isReconnecting'] as bool? ?? false,
    );
  }
}

class AndroidVpnBridgeException implements Exception {
  const AndroidVpnBridgeException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  @override
  String toString() => 'AndroidVpnBridgeException($code: $message)';
}

/// Native Kotlin MethodChannel + EventChannel bridge for `AzadiVpnService`.
class AndroidVpnBridge {
  static const MethodChannel _methodChannel =
      MethodChannel('me.azadivpn.app/vpn');
  static const EventChannel _eventChannel =
      EventChannel('me.azadivpn.app/vpn_status');

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<AndroidVpnStatusEvent> get statusEvents {
    if (!_isAndroid) {
      return const Stream<AndroidVpnStatusEvent>.empty();
    }
    return _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map(
          (event) => AndroidVpnStatusEvent.fromMap(
            event as Map<Object?, Object?>,
          ),
        );
  }

  Future<int> getAndroidSdkInt() async {
    if (!_isAndroid) return 0;
    try {
      return await _methodChannel.invokeMethod<int>('getAndroidSdkInt') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  Future<bool> hasVpnPermission() async {
    if (!_isAndroid) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('hasVpnPermission') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> requestVpnPermission() async {
    if (!_isAndroid) return false;
    try {
      return await _methodChannel.invokeMethod<bool>('requestVpnPermission') ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> requestPostNotificationsIfNeeded() async {
    if (!_isAndroid) return true;
    try {
      return await _methodChannel
              .invokeMethod<bool>('requestPostNotifications') ??
          true;
    } on MissingPluginException {
      return true;
    }
  }

  Future<bool> hasPsiphonCredentials() async {
    if (!_isAndroid) return false;
    try {
      return await _methodChannel
              .invokeMethod<bool>('hasPsiphonCredentials') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Reads Android productFlavor metadata (`IS_PLAY_FLAVOR` in `BuildConfig`)
  /// so Google Play In-App Updates only run on `play` builds and NEVER `direct`.
  Future<bool> isPlayFlavor() async {
    if (!_isAndroid) return false;
    try {
      final info = await _methodChannel
          .invokeMapMethod<String, Object?>('getBuildFlavorInfo');
      return info?['isPlayFlavor'] == true;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> openAndroidVpnSettings() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod<void>('openAndroidVpnSettings');
    } on MissingPluginException {
      // Ignored cleanly in non-Android test environments.
    }
  }

  Future<AndroidPreparedRuleSets> prepareRuleSets() async {
    if (!_isAndroid) {
      return const AndroidPreparedRuleSets(
        geoipIrPath: '',
        geositeIrPath: '',
        dataDir: '',
      );
    }
    final result = await _methodChannel
        .invokeMapMethod<String, Object?>('prepareRuleSets');
    if (result == null) {
      throw const AndroidVpnBridgeException(
        code: 'RULESET_PREP_FAILED',
        message: 'Failed to unpack Smart Route rule-sets.',
      );
    }
    return AndroidPreparedRuleSets(
      geoipIrPath: result['geoipIrPath'] as String? ?? '',
      geositeIrPath: result['geositeIrPath'] as String? ?? '',
      dataDir: result['dataDir'] as String? ?? '',
    );
  }

  Future<AndroidCoreConnectResult> connectCore({
    required String engineKey,
    required String singboxConfigJson,
    required String hevSocks5Yaml,
    required int socksPort,
    required int mtu,
    required List<String> torBridges,
    required int connectTimeoutMs,
    required int probeTimeoutMs,
    required bool smartRouteEnabled,
    String? cleanWarpEndpoint,
  }) async {
    try {
      final result = await _methodChannel.invokeMapMethod<String, Object?>(
        'connectCore',
        <String, Object?>{
          'engineKey': engineKey,
          'singboxConfigJson': singboxConfigJson,
          'hevSocks5Yaml': hevSocks5Yaml,
          'socksPort': socksPort,
          'mtu': mtu,
          'torBridges': torBridges,
          'connectTimeoutMs': connectTimeoutMs,
          'probeTimeoutMs': probeTimeoutMs,
          'smartRouteEnabled': smartRouteEnabled,
          if (cleanWarpEndpoint != null && cleanWarpEndpoint.isNotEmpty)
            'cleanWarpEndpoint': cleanWarpEndpoint,
        },
      );
      if (result == null) {
        throw const AndroidVpnBridgeException(
          code: 'HANDSHAKE_FAILED',
          message: 'Empty result from native VPN service.',
        );
      }
      return AndroidCoreConnectResult(
        engineKey: result['engineKey'] as String? ?? engineKey,
        transportLabel:
            result['transportLabel'] as String? ?? engineKey,
        latencyMs: (result['latencyMs'] as num?)?.toInt() ?? 0,
        usedHevFallback: result['usedHevFallback'] as bool? ?? false,
      );
    } on PlatformException catch (e) {
      throw AndroidVpnBridgeException(
        code: e.code,
        message: e.message ?? 'Native VPN handshake error',
      );
    }
  }

  Future<void> cancelConnecting() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod<void>('cancelConnecting');
    } on MissingPluginException {
      // Safe no-op outside Android runtime.
    }
  }

  Future<void> disconnect() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod<void>('disconnect');
    } on MissingPluginException {
      // Safe no-op outside Android runtime.
    }
  }
}
