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

class AndroidInstalledApp {
  const AndroidInstalledApp({
    required this.packageName,
    required this.appName,
    this.isSystemApp = false,
  });

  final String packageName;
  final String appName;
  final bool isSystemApp;

  factory AndroidInstalledApp.fromMap(Map<Object?, Object?> map) {
    final pkg = map['packageName'] as String? ?? '';
    final name = map['appName'] as String? ?? '';
    return AndroidInstalledApp(
      packageName: pkg,
      appName: name.isNotEmpty ? name : pkg,
      isSystemApp: map['isSystemApp'] as bool? ?? false,
    );
  }
}

class AndroidCoreConnectResult {
  const AndroidCoreConnectResult({
    required this.engineKey,
    required this.transportLabel,
    required this.latencyMs,
    this.usedHevFallback = false,
    this.activeVariant,
    this.clashApiPort = 0,
    this.loopbackProxyPort = 0,
  });

  final String engineKey;
  final String transportLabel;
  final int latencyMs;
  final bool usedHevFallback;
  final String? activeVariant;
  final int clashApiPort;
  final int loopbackProxyPort;
}

class AndroidVpnStatusEvent {
  const AndroidVpnStatusEvent({
    required this.status,
    this.engineKey,
    this.transportLabel,
    this.warpStage,
    this.latencyMs,
    this.errorCode,
    this.isReconnecting = false,
    this.connectedSinceEpochMs,
    this.clashApiPort,
    this.loopbackProxyPort,
    this.totalDownloadBytes = 0,
    this.totalUploadBytes = 0,
    this.diagnosticMessage,
    this.diagnosticLevel,
  });

  final String status;
  final String? engineKey;
  final String? transportLabel;
  final String? warpStage;
  final int? latencyMs;
  final String? errorCode;
  final bool isReconnecting;
  final int? connectedSinceEpochMs;
  final int? clashApiPort;
  final int? loopbackProxyPort;
  final int totalDownloadBytes;
  final int totalUploadBytes;
  final String? diagnosticMessage;
  final String? diagnosticLevel;

  factory AndroidVpnStatusEvent.fromMap(Map<Object?, Object?> map) {
    final rawDown = (map['totalDownloadBytes'] as num?)?.toInt() ?? 0;
    final rawUp = (map['totalUploadBytes'] as num?)?.toInt() ?? 0;
    return AndroidVpnStatusEvent(
      status: map['status'] as String? ?? 'idle',
      engineKey: map['engineKey'] as String?,
      transportLabel: map['transportLabel'] as String?,
      warpStage: map['warpStage'] as String?,
      latencyMs: (map['latencyMs'] as num?)?.toInt(),
      errorCode: map['errorCode'] as String?,
      isReconnecting: map['isReconnecting'] as bool? ?? false,
      connectedSinceEpochMs: (map['connectedSinceEpochMs'] as num?)?.toInt(),
      clashApiPort: (map['clashApiPort'] as num?)?.toInt(),
      loopbackProxyPort: (map['loopbackProxyPort'] as num?)?.toInt(),
      totalDownloadBytes: rawDown < 0 ? 0 : rawDown,
      totalUploadBytes: rawUp < 0 ? 0 : rawUp,
      diagnosticMessage: map['diagnosticMessage'] as String?,
      diagnosticLevel: map['diagnosticLevel'] as String?,
    );
  }
}

class AndroidQuickSettingsTileStatus {
  const AndroidQuickSettingsTileStatus({
    required this.supported,
    required this.canRequestAdd,
    required this.isAdded,
  });

  final bool supported;
  final bool canRequestAdd;
  final bool isAdded;

  static const AndroidQuickSettingsTileStatus unsupported =
      AndroidQuickSettingsTileStatus(
    supported: false,
    canRequestAdd: false,
    isAdded: false,
  );
}

enum AndroidQuickSettingsTileAddResult {
  added,
  alreadyAdded,
  declined,
  manualRequired,
  error,
}

class AndroidVpnBridgeException implements Exception {
  const AndroidVpnBridgeException({
    required this.code,
    required this.message,
    this.diagnosticMessage,
  });

  final String code;
  final String message;
  final String? diagnosticMessage;

  @override
  String toString() => 'AndroidVpnBridgeException($code: $message)';
}

/// Native Kotlin MethodChannel + EventChannel bridge for `AzadiVpnService`.
class AndroidVpnBridge {
  static const MethodChannel _methodChannel =
      MethodChannel('me.azadivpn.app/vpn');
  static const EventChannel _eventChannel =
      EventChannel('me.azadivpn.app/vpn_status');

  static List<AndroidInstalledApp>? _sessionAppsCache;
  static DateTime? _sessionCacheTime;
  static final Map<String, Uint8List> _sessionIconCache = <String, Uint8List>{};
  static const Duration _sessionCacheTtl = Duration(seconds: 45);

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  List<AndroidInstalledApp>? get cachedInstalledApps =>
      runtimeType == AndroidVpnBridge ? _sessionAppsCache : null;

  Map<String, Uint8List> get cachedIcons =>
      runtimeType == AndroidVpnBridge
          ? Map<String, Uint8List>.unmodifiable(_sessionIconCache)
          : const <String, Uint8List>{};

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

  Future<List<AndroidInstalledApp>> getInstalledApps({
    bool forceRefresh = false,
  }) async {
    if (!_isAndroid) return const <AndroidInstalledApp>[];
    if (runtimeType == AndroidVpnBridge &&
        !forceRefresh &&
        _sessionAppsCache != null &&
        _sessionCacheTime != null &&
        DateTime.now().difference(_sessionCacheTime!) < _sessionCacheTtl) {
      return _sessionAppsCache!;
    }
    try {
      final raw = await _methodChannel.invokeListMethod<Object?>(
        'getInstalledApps',
        <String, Object?>{'forceRefresh': forceRefresh},
      );
      if (raw == null) return const <AndroidInstalledApp>[];
      final apps = raw
          .whereType<Map<Object?, Object?>>()
          .map(AndroidInstalledApp.fromMap)
          .where((a) => a.packageName.isNotEmpty)
          .toList(growable: false);
      if (runtimeType == AndroidVpnBridge) {
        _sessionAppsCache = apps;
        _sessionCacheTime = DateTime.now();
      }
      return apps;
    } on MissingPluginException {
      return const <AndroidInstalledApp>[];
    } on PlatformException {
      return const <AndroidInstalledApp>[];
    }
  }

  Future<Uint8List?> getAppIcon(String packageName) async {
    if (!_isAndroid || packageName.trim().isEmpty) return null;
    final key = packageName.trim().toLowerCase();
    if (runtimeType == AndroidVpnBridge) {
      final cached = _sessionIconCache[key];
      if (cached != null) return cached;
    }
    try {
      final bytes = await _methodChannel.invokeMethod<Uint8List>(
        'getAppIcon',
        <String, Object?>{'packageName': packageName.trim()},
      );
      if (bytes != null && bytes.isNotEmpty && runtimeType == AndroidVpnBridge) {
        _sessionIconCache[key] = bytes;
      }
      return bytes;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<Map<String, Uint8List>> loadAppIconsPng(
    List<String> packageNames,
  ) async {
    if (!_isAndroid || packageNames.isEmpty) {
      return const <String, Uint8List>{};
    }
    final out = <String, Uint8List>{};
    final missing = <String>[];
    for (final pkg in packageNames) {
      final trimmed = pkg.trim();
      if (trimmed.isEmpty) continue;
      final key = trimmed.toLowerCase();
      final cached =
          runtimeType == AndroidVpnBridge ? _sessionIconCache[key] : null;
      if (cached != null && cached.isNotEmpty) {
        out[key] = cached;
      } else {
        missing.add(trimmed);
      }
    }
    if (missing.isEmpty) return out;

    const batchSize = 24;
    for (var i = 0; i < missing.length; i += batchSize) {
      final end = (i + batchSize < missing.length)
          ? i + batchSize
          : missing.length;
      final batch = missing.sublist(i, end);
      try {
        final result = await _methodChannel.invokeMapMethod<String, Object?>(
          'getAppIcons',
          <String, Object?>{'packageNames': batch},
        );
        if (result == null) continue;
        for (final entry in result.entries) {
          final val = entry.value;
          if (val is Uint8List && val.isNotEmpty) {
            final key = entry.key.toLowerCase();
            out[key] = val;
            if (runtimeType == AndroidVpnBridge) {
              _sessionIconCache[key] = val;
            }
          }
        }
      } on MissingPluginException {
        break;
      } on PlatformException {
        // Keep loading remaining batches cleanly.
      }
    }
    return out;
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
    required int connectTimeoutMs,
    required int probeTimeoutMs,
    required bool smartRouteEnabled,
    bool allowIpv6 = false,
    String aetherProtocol = 'masque_auto',
    String exitCountryCode = 'auto',
    String scanMode = 'turbo',
    String dpiNoise = 'firewall',
    bool tlsFragmentEnabled = false,
    String tlsFragmentSize = '8-16',
    String tlsFragmentDelay = '2-10',
    bool echEnabled = false,
    String ipPreference = 'v4',
    String upstreamProxyUrl = '',
    String preferredMasqueVariant = 'quic',
    bool forceGatewayRescan = false,
    String masqueSni = 'www.cloudflare.com',
    bool enableQuicV2Opener = true,
    bool enableH2Fallback = true,
    bool enableNoize = true,
    bool quickReconnect = true,
    String? cleanWarpEndpoint,
    bool splitTunnelingEnabled = false,
    String splitTunnelingMode = 'bypass',
    List<String> splitTunnelingApps = const <String>[],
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
          'allowIpv6': allowIpv6,
          'connectTimeoutMs': connectTimeoutMs,
          'probeTimeoutMs': probeTimeoutMs,
          'smartRouteEnabled': smartRouteEnabled,
          'aetherProtocol': aetherProtocol,
          'exitCountryCode': exitCountryCode,
          'scanMode': scanMode,
          'dpiNoise': dpiNoise,
          'tlsFragmentEnabled': tlsFragmentEnabled,
          'tlsFragmentSize': tlsFragmentSize,
          'tlsFragmentDelay': tlsFragmentDelay,
          'echEnabled': echEnabled,
          'ipPreference': ipPreference,
          'upstreamProxyUrl': upstreamProxyUrl,
          'preferredMasqueVariant': preferredMasqueVariant,
          'forceGatewayRescan': forceGatewayRescan,
          'masqueSni': masqueSni,
          'enableQuicV2Opener': enableQuicV2Opener,
          'enableH2Fallback': enableH2Fallback,
          'enableNoize': enableNoize,
          'quickReconnect': quickReconnect,
          if (cleanWarpEndpoint != null && cleanWarpEndpoint.isNotEmpty)
            'cleanWarpEndpoint': cleanWarpEndpoint,
          'splitTunnelingEnabled': splitTunnelingEnabled,
          'splitTunnelingMode': splitTunnelingMode,
          'splitTunnelingApps': splitTunnelingApps,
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
        activeVariant: result['activeVariant'] as String?,
        clashApiPort: (result['clashApiPort'] as num?)?.toInt() ?? 0,
        loopbackProxyPort: (result['loopbackProxyPort'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException catch (e) {
      final details = e.details?.toString().trim();
      throw AndroidVpnBridgeException(
        code: e.code,
        message: e.message ?? 'Native VPN handshake error',
        diagnosticMessage:
            (details != null && details.isNotEmpty) ? details : null,
      );
    }
  }

  Future<int> invalidateAetherCache() async {
    if (!_isAndroid) return 0;
    try {
      return await _methodChannel.invokeMethod<int>('invalidateAetherCache') ?? 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }

  Future<bool> hasAetherQuickReconnectCache() async {
    if (!_isAndroid) return false;
    try {
      return await _methodChannel
              .invokeMethod<bool>('hasAetherQuickReconnectCache') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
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

  /// Fetches the authoritative live snapshot of `AzadiVpnService` (including
  /// `connectedSinceEpochMs`) for cold-start and resume UI hydration.
  Future<AndroidVpnStatusEvent?> getVpnStatus() async {
    if (!_isAndroid) return null;
    try {
      final raw =
          await _methodChannel.invokeMapMethod<String, Object?>('getVpnStatus');
      if (raw == null) return null;
      return AndroidVpnStatusEvent.fromMap(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Moves the Android Activity task to background without calling `finish()`,
  /// keeping Flutter state, timers, and `AzadiVpnService` intact.
  Future<bool> moveTaskToBack({bool nonRoot = true}) async {
    if (!_isAndroid) return false;
    try {
      return await _methodChannel.invokeMethod<bool>(
            'moveTaskToBack',
            <String, Object?>{'nonRoot': nonRoot},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Queries whether Android Quick Settings Tile is supported, whether the
  /// native Android 13+ add-tile dialog is available, and whether the user has
  /// already added the Azadi VPN tile.
  Future<AndroidQuickSettingsTileStatus> getQuickSettingsTileStatus() async {
    if (!_isAndroid) return AndroidQuickSettingsTileStatus.unsupported;
    try {
      final raw = await _methodChannel.invokeMapMethod<String, Object?>(
        'getQuickSettingsTileStatus',
      );
      if (raw == null) return AndroidQuickSettingsTileStatus.unsupported;
      return AndroidQuickSettingsTileStatus(
        supported: raw['supported'] as bool? ?? true,
        canRequestAdd: raw['canRequestAdd'] as bool? ?? false,
        isAdded: raw['isAdded'] as bool? ?? false,
      );
    } on MissingPluginException {
      return AndroidQuickSettingsTileStatus.unsupported;
    } on PlatformException {
      return AndroidQuickSettingsTileStatus.unsupported;
    }
  }

  /// Triggers Android 13+ `StatusBarManager.requestAddTileService()` to pin
  /// the Azadi VPN Quick Settings Tile. Returns [AndroidQuickSettingsTileAddResult.manualRequired]
  /// on Android 8–12 (API 26–32).
  Future<AndroidQuickSettingsTileAddResult>
      requestAddQuickSettingsTile() async {
    if (!_isAndroid) return AndroidQuickSettingsTileAddResult.manualRequired;
    try {
      final raw = await _methodChannel.invokeMethod<String>(
        'requestAddQuickSettingsTile',
      );
      return switch (raw) {
        'added' => AndroidQuickSettingsTileAddResult.added,
        'already_added' => AndroidQuickSettingsTileAddResult.alreadyAdded,
        'declined' => AndroidQuickSettingsTileAddResult.declined,
        'manual_required' => AndroidQuickSettingsTileAddResult.manualRequired,
        _ => AndroidQuickSettingsTileAddResult.error,
      };
    } on MissingPluginException {
      return AndroidQuickSettingsTileAddResult.manualRequired;
    } on PlatformException {
      return AndroidQuickSettingsTileAddResult.error;
    }
  }
}
