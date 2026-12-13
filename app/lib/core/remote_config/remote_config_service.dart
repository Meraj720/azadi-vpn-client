import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../config/settings/settings_provider.dart';
import '../constants/endpoint_constants.dart';
import 'doh_txt_resolver.dart';
import 'ed25519_verifier.dart';
import 'last_valid_config_store.dart';
import 'remote_config_models.dart';

enum RemoteConfigSource {
  bundledDefault,
  verifiedCache,
  verifiedRemote,
}

/// Discovery channel that supplied the active configuration (`docs/08` §5).
enum RemoteConfigChannel {
  bundledDefault,
  primaryBroker,
  mirrorWorker,
  dohTxtDiscovery,
  localSignedCache,
  legacyV1,
}

class RemoteConfigState {
  const RemoteConfigState({
    required this.config,
    this.source = RemoteConfigSource.bundledDefault,
    this.activeChannel = RemoteConfigChannel.bundledDefault,
    this.isFetching = false,
    this.lastAttemptedFetchFailed = false,
    this.lastVerifiedAtUtc,
    this.lastMatchedKeyId,
    this.rejectedTamperCount = 0,
    this.discoveredDohMirrorUrl,
  });

  final RemoteConfigPayload config;
  final RemoteConfigSource source;
  final RemoteConfigChannel activeChannel;
  final bool isFetching;
  final bool lastAttemptedFetchFailed;
  final DateTime? lastVerifiedAtUtc;
  final String? lastMatchedKeyId;
  final int rejectedTamperCount;
  final String? discoveredDohMirrorUrl;

  RemoteConfigState copyWith({
    RemoteConfigPayload? config,
    RemoteConfigSource? source,
    RemoteConfigChannel? activeChannel,
    bool? isFetching,
    bool? lastAttemptedFetchFailed,
    DateTime? lastVerifiedAtUtc,
    String? lastMatchedKeyId,
    int? rejectedTamperCount,
    String? discoveredDohMirrorUrl,
  }) {
    return RemoteConfigState(
      config: config ?? this.config,
      source: source ?? this.source,
      activeChannel: activeChannel ?? this.activeChannel,
      isFetching: isFetching ?? this.isFetching,
      lastAttemptedFetchFailed:
          lastAttemptedFetchFailed ?? this.lastAttemptedFetchFailed,
      lastVerifiedAtUtc: lastVerifiedAtUtc ?? this.lastVerifiedAtUtc,
      lastMatchedKeyId: lastMatchedKeyId ?? this.lastMatchedKeyId,
      rejectedTamperCount: rejectedTamperCount ?? this.rejectedTamperCount,
      discoveredDohMirrorUrl:
          discoveredDohMirrorUrl ?? this.discoveredDohMirrorUrl,
    );
  }
}

/// Fetches, Ed25519-verifies (Dual-Key Rotation + canonical v2 + DoH TXT),
/// anti-rollback guards, and caches remote configurations using the 4-channel
/// fallback chain (`docs/08` §5):
///   1. Primary Broker (`api.azadivpn.me/v2/config`, max 4s)
///   2. Mirror Worker (`https://<mirror>/v2/config`, max 4s)
///   3. DoH TXT Discovery (`1.1.1.1`, `dns.google`, `9.9.9.9`, max 4s)
///   4. Local Signed Cache (`last_valid_config.json`)
class RemoteConfigController extends Notifier<RemoteConfigState> {
  Timer? _ttlTimer;
  http.Client? _ownedClient;
  late http.Client _client;
  late Ed25519ConfigVerifier _verifier;
  late LastValidConfigStore _cacheStore;
  late DateTime Function() _nowUtc;
  bool _disposed = false;

  @override
  RemoteConfigState build() {
    _disposed = false;
    _ownedClient?.close();
    _ownedClient = http.Client();
    _client = ref.read(remoteConfigHttpClientProvider) ?? _ownedClient!;
    _verifier = ref.read(ed25519ConfigVerifierProvider);
    _cacheStore = ref.read(lastValidConfigStoreProvider);
    _nowUtc = ref.read(remoteConfigClockProvider);

    ref.onDispose(() {
      _disposed = true;
      _ttlTimer?.cancel();
      _ttlTimer = null;
      _ownedClient?.close();
      _ownedClient = null;
    });

    Future<void>.microtask(_bootstrap);
    return RemoteConfigState(config: RemoteConfigPayload.defaults());
  }

  bool get _isInactive => _disposed || !ref.mounted;

  Future<void> _bootstrap() async {
    await _loadChannel4LocalSignedCache();
    if (_isInactive) return;
    await refresh();
  }

  Future<bool> _loadChannel4LocalSignedCache() async {
    if (_isInactive) return false;
    final repo = ref.read(settingsRepositoryProvider);
    final storedRevision = repo.loadLastValidRevision();

    // Prefer `last_valid_config.json` for v2; fall back to SettingsRepository.
    final diskV2Json = await _cacheStore.readRawJson();
    if (_isInactive) return false;
    if (diskV2Json != null) {
      final applied = await _tryVerifyV2LocalCache(
        rawJson: diskV2Json,
        storedRevision: storedRevision,
      );
      if (applied || _isInactive) return applied;
    }

    final cached = repo.loadVerifiedRemoteConfigCache();
    if (cached == null) return false;

    final decodedMap = _decodeJsonMap(cached.configJson);
    if (decodedMap != null && (decodedMap['schema_version'] as num?)?.toInt() == 2) {
      return _tryVerifyV2LocalCache(
        rawJson: cached.configJson,
        storedRevision: storedRevision,
      );
    }

    if (storedRevision > 0) {
      // Never downgrade a client that already has a verified v2 revision.
      return false;
    }

    final verify = await _verifier.verifyPayloadBytes(
      payloadBytes: utf8.encode(cached.configJson),
      signatureFileText: cached.signatureText,
    );
    if (!verify.isValid || _isInactive) {
      return false;
    }

    final parsed = _decodeAndValidate(cached.configJson);
    if (parsed == null || _isInactive) return false;

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedCache,
      activeChannel: RemoteConfigChannel.localSignedCache,
      lastMatchedKeyId: verify.matchedKeyId,
    );
    _scheduleNextRefresh(parsed.ttlSeconds);
    return true;
  }

  Future<bool> _tryVerifyV2LocalCache({
    required String rawJson,
    required int storedRevision,
  }) async {
    final decodedMap = _decodeJsonMap(rawJson);
    if (decodedMap == null) return false;
    final verify = await _verifier.verifyV2CanonicalJson(decodedMap);
    if (!verify.isValid) return false;

    final parsed = RemoteConfigPayload.tryParse(decodedMap);
    if (parsed == null || !parsed.isV2) return false;
    if (parsed.isRollbackComparedToRevision(storedRevision)) return false;
    if (state.source != RemoteConfigSource.bundledDefault &&
        parsed.isRollbackComparedTo(state.config)) {
      return false;
    }
    if (_isInactive) return false;

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedCache,
      activeChannel: RemoteConfigChannel.localSignedCache,
      lastMatchedKeyId: verify.matchedKeyId,
    );
    _scheduleNextRefresh(parsed.ttlSeconds);
    return true;
  }

  /// Silent hook invoked when VPN enters `CONNECTED`: retries immediately if
  /// pre-VPN fetch was blocked or cache is still bundled defaults.
  Future<void> onVpnConnected() async {
    if (_disposed) return;
    if (state.lastAttemptedFetchFailed ||
        state.source != RemoteConfigSource.verifiedRemote) {
      await refresh();
    }
  }

  Future<bool> refresh() async {
    if (_isInactive || state.isFetching) return false;

    final repo = ref.read(settingsRepositoryProvider);
    final primaryUrl = ref.read(v2PrimaryBrokerUrlProvider);
    final configuredMirrors = ref.read(v2MirrorUrlsProvider);
    final channelTimeout = ref.read(v2ChannelTimeoutProvider);
    final expiryGrace = ref.read(v2ExpiryGraceProvider);

    state = state.copyWith(isFetching: true);

    final cohortId = await repo.loadOrRotateWeeklyCohortId(nowUtc: _nowUtc());
    if (_isInactive) return false;
    var anyTamperDetected = false;

    Future<bool> tryV2Endpoint(
      String baseUrl,
      RemoteConfigChannel channel, {
      String? discoveredMirror,
    }) async {
      if (!isSafeHttpsUrl(baseUrl) || _isInactive) return false;
      final requestUri = _withCohortId(Uri.parse(baseUrl), cohortId);
      final rawJson = await _fetchV2RawJson(requestUri, timeout: channelTimeout);
      if (rawJson == null || _isInactive) return false;

      final result = await _validateAndApplyV2Payload(
        rawJson: rawJson,
        channel: channel,
        expiryGrace: expiryGrace,
        discoveredMirror: discoveredMirror,
      );
      if (result.tamperDetected) {
        anyTamperDetected = true;
      }
      return result.accepted;
    }

    // Channel 1: Primary Broker (`api.azadivpn.me/v2/config`, max 4s)
    if (await tryV2Endpoint(primaryUrl, RemoteConfigChannel.primaryBroker)) {
      return true;
    }
    if (_isInactive) return false;

    // Channel 2: Mirror Worker(s) (max 4s per mirror)
    final mirrorCandidates = <String>{
      ...configuredMirrors,
      ...EndpointConstants.v2DefaultMirrorUrls,
      ...state.config.v2Mirrors,
    }.where((u) => isSafeHttpsUrl(u) && u != primaryUrl).toList(growable: false);

    for (final mirrorUrl in mirrorCandidates) {
      if (await tryV2Endpoint(mirrorUrl, RemoteConfigChannel.mirrorWorker)) {
        return true;
      }
      if (_isInactive) return false;
    }

    // Channel 3: DoH TXT Discovery (`1.1.1.1`, `dns.google`, `9.9.9.9`, max 4s)
    final dohService = DohTxtDiscoveryService(
      client: _client,
      verifier: _verifier,
      nowUtc: _nowUtc,
      channelTimeout: channelTimeout,
      expiryGrace: expiryGrace,
    );
    final discovered = await dohService.discoverVerifiedMirror();
    if (_isInactive) return false;
    if (discovered != null &&
        await tryV2Endpoint(
          discovered.mirrorUrl,
          RemoteConfigChannel.dohTxtDiscovery,
          discoveredMirror: discovered.mirrorUrl,
        )) {
      return true;
    }
    if (_isInactive) return false;

    // Channel 4: Verified Local Signed Cache (`last_valid_config.json`)
    if (state.source == RemoteConfigSource.bundledDefault) {
      await _loadChannel4LocalSignedCache();
      if (_isInactive) return false;
    }

    // Legacy v1 compatibility fallback ONLY when no v2 revision has ever been
    // pinned/verified (`lastValidRevision == 0`), preventing downgrade attacks.
    if (repo.loadLastValidRevision() == 0 && !state.config.isV2) {
      final legacyOk = await _refreshLegacyV1Fallback(
        onTamper: () => anyTamperDetected = true,
      );
      if (legacyOk) return true;
      if (_isInactive) return false;
    }

    state = state.copyWith(
      isFetching: false,
      lastAttemptedFetchFailed: true,
      rejectedTamperCount: anyTamperDetected
          ? state.rejectedTamperCount + 1
          : state.rejectedTamperCount,
    );
    _scheduleNextRefresh(state.config.ttlSeconds);
    return false;
  }

  Future<bool> _refreshLegacyV1Fallback({
    required void Function() onTamper,
  }) async {
    final candidateUrls = <String>{
      EndpointConstants.remoteConfigPrimaryUrl,
      ...state.config.mirrors.where(isSafeHttpsUrl),
    }.toList(growable: false);

    for (final jsonUrl in candidateUrls) {
      if (_disposed) return false;
      final fetched = await _fetchLegacyFromMirror(jsonUrl);
      if (fetched == null) {
        continue;
      }

      final verify = await _verifier.verifyPayloadBytes(
        payloadBytes: fetched.payloadBytes,
        signatureFileText: fetched.signatureText,
      );
      if (!verify.isValid) {
        onTamper();
        continue;
      }

      final payloadText = utf8.decode(fetched.payloadBytes, allowMalformed: false);
      final parsed = _decodeAndValidate(payloadText);
      if (parsed == null) {
        onTamper();
        continue;
      }
      if (state.source != RemoteConfigSource.bundledDefault &&
          parsed.isRollbackComparedTo(state.config)) {
        onTamper();
        continue;
      }

      await ref.read(settingsRepositoryProvider).saveVerifiedRemoteConfigCache(
            configJson: payloadText,
            signatureText: fetched.signatureText,
          );
      if (_disposed) return false;

      state = state.copyWith(
        config: parsed,
        source: RemoteConfigSource.verifiedRemote,
        activeChannel: RemoteConfigChannel.legacyV1,
        isFetching: false,
        lastAttemptedFetchFailed: false,
        lastVerifiedAtUtc: _nowUtc(),
        lastMatchedKeyId: verify.matchedKeyId,
      );
      _scheduleNextRefresh(parsed.ttlSeconds);
      return true;
    }
    return false;
  }

  Future<({bool accepted, bool tamperDetected})> _validateAndApplyV2Payload({
    required String rawJson,
    required RemoteConfigChannel channel,
    required Duration expiryGrace,
    String? discoveredMirror,
  }) async {
    if (_isInactive) return (accepted: false, tamperDetected: false);
    final decodedMap = _decodeJsonMap(rawJson);
    if (decodedMap == null) {
      return (accepted: false, tamperDetected: false);
    }

    final verify = await _verifier.verifyV2CanonicalJson(decodedMap);
    if (_isInactive) return (accepted: false, tamperDetected: false);
    if (!verify.isValid) {
      return (accepted: false, tamperDetected: true);
    }

    final parsed = RemoteConfigPayload.tryParse(decodedMap);
    if (parsed == null || !parsed.isV2) {
      return (accepted: false, tamperDetected: true);
    }

    if (parsed.isExpiredAt(_nowUtc(), grace: expiryGrace)) {
      return (accepted: false, tamperDetected: true);
    }

    final repo = ref.read(settingsRepositoryProvider);
    final storedRevision = repo.loadLastValidRevision();
    if (parsed.isRollbackComparedToRevision(storedRevision)) {
      return (accepted: false, tamperDetected: true);
    }
    if (state.source != RemoteConfigSource.bundledDefault &&
        parsed.isRollbackComparedTo(state.config)) {
      return (accepted: false, tamperDetected: true);
    }

    await _cacheStore.writeRawJson(rawJson);
    if (_isInactive) return (accepted: false, tamperDetected: false);
    await repo.saveLastValidRevision(parsed.revision);
    await repo.saveVerifiedRemoteConfigCache(
      configJson: rawJson,
      signatureText: parsed.signature,
    );
    if (_isInactive) {
      return (accepted: false, tamperDetected: false);
    }

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedRemote,
      activeChannel: channel,
      isFetching: false,
      lastAttemptedFetchFailed: false,
      lastVerifiedAtUtc: _nowUtc(),
      lastMatchedKeyId: verify.matchedKeyId,
      discoveredDohMirrorUrl: discoveredMirror,
    );
    _scheduleNextRefresh(parsed.ttlSeconds);
    return (accepted: true, tamperDetected: false);
  }

  /// Directly verifies and applies an admin-exported v2 JSON envelope
  /// (embedded canonical `signature`) or legacy v1 JSON + `.sig` pair.
  Future<bool> verifyAndApplyRaw({
    required String configJson,
    String signatureText = '',
  }) async {
    if (_isInactive) return false;
    final decodedMap = _decodeJsonMap(configJson);
    if (decodedMap != null &&
        (decodedMap['schema_version'] as num?)?.toInt() == 2) {
      final result = await _validateAndApplyV2Payload(
        rawJson: configJson,
        channel: RemoteConfigChannel.localSignedCache,
        expiryGrace: ref.read(v2ExpiryGraceProvider),
      );
      if (!result.accepted && !_isInactive) {
        state = state.copyWith(
          rejectedTamperCount: state.rejectedTamperCount + 1,
        );
      }
      return result.accepted;
    }

    final repo = ref.read(settingsRepositoryProvider);
    if (repo.loadLastValidRevision() > 0) {
      state = state.copyWith(
        rejectedTamperCount: state.rejectedTamperCount + 1,
      );
      return false;
    }

    final payloadBytes = utf8.encode(configJson);
    final verify = await _verifier.verifyPayloadBytes(
      payloadBytes: payloadBytes,
      signatureFileText: signatureText,
    );
    if (!verify.isValid) {
      state = state.copyWith(
        rejectedTamperCount: state.rejectedTamperCount + 1,
      );
      return false;
    }
    final parsed = _decodeAndValidate(configJson);
    if (parsed == null) {
      state = state.copyWith(
        rejectedTamperCount: state.rejectedTamperCount + 1,
      );
      return false;
    }
    if (state.source != RemoteConfigSource.bundledDefault &&
        parsed.isRollbackComparedTo(state.config)) {
      state = state.copyWith(
        rejectedTamperCount: state.rejectedTamperCount + 1,
      );
      return false;
    }

    await repo.saveVerifiedRemoteConfigCache(
      configJson: configJson,
      signatureText: signatureText,
    );
    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedRemote,
      activeChannel: RemoteConfigChannel.legacyV1,
      lastAttemptedFetchFailed: false,
      lastVerifiedAtUtc: _nowUtc(),
      lastMatchedKeyId: verify.matchedKeyId,
    );
    return true;
  }

  void _scheduleNextRefresh(int ttlSeconds) {
    _ttlTimer?.cancel();
    if (_disposed) return;
    _ttlTimer = Timer(Duration(seconds: ttlSeconds.clamp(60, 86400)), () {
      if (!_disposed) {
        unawaited(refresh());
      }
    });
  }

  Future<String?> _fetchV2RawJson(
    Uri uri, {
    required Duration timeout,
  }) async {
    try {
      final resp = await _client
          .get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
      if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
        return null;
      }
      if (resp.bodyBytes.length > 512 * 1024) {
        return null;
      }
      return utf8.decode(resp.bodyBytes, allowMalformed: false);
    } on Object {
      return null;
    }
  }

  Future<({List<int> payloadBytes, String signatureText})?> _fetchLegacyFromMirror(
    String jsonUrl,
  ) async {
    if (!isSafeHttpsUrl(jsonUrl)) return null;
    final jsonUri = Uri.parse(jsonUrl);
    final sigUri = _deriveSignatureUri(jsonUri);
    try {
      final jsonResp = await _client.get(jsonUri).timeout(
            const Duration(seconds: 6),
          );
      if (jsonResp.statusCode != 200 || jsonResp.bodyBytes.isEmpty) {
        return null;
      }
      if (jsonResp.bodyBytes.length > 512 * 1024) {
        return null;
      }
      final sigResp = await _client.get(sigUri).timeout(
            const Duration(seconds: 6),
          );
      if (sigResp.statusCode != 200 || sigResp.body.trim().isEmpty) {
        return null;
      }
      return (
        payloadBytes: jsonResp.bodyBytes,
        signatureText: sigResp.body,
      );
    } on Object {
      return null;
    }
  }

  static Uri _withCohortId(Uri baseUri, String cohortId) {
    final nextParams = Map<String, String>.from(baseUri.queryParameters);
    nextParams['cohort_id'] = cohortId;
    return baseUri.replace(queryParameters: nextParams);
  }

  static Uri _deriveSignatureUri(Uri jsonUri) {
    final path = jsonUri.path;
    final sigPath = path.endsWith('.json')
        ? '${path.substring(0, path.length - 5)}.sig'
        : '$path.sig';
    return jsonUri.replace(path: sigPath);
  }

  static Map<String, Object?>? _decodeJsonMap(String jsonText) {
    try {
      final decoded = jsonDecode(jsonText);
      if (decoded is! Map<String, Object?>) return null;
      return decoded;
    } on Object {
      return null;
    }
  }

  static RemoteConfigPayload? _decodeAndValidate(String jsonText) {
    final decoded = _decodeJsonMap(jsonText);
    if (decoded == null) return null;
    return RemoteConfigPayload.tryParse(decoded);
  }
}

final ed25519ConfigVerifierProvider = Provider<Ed25519ConfigVerifier>((ref) {
  return Ed25519ConfigVerifier();
});

final remoteConfigHttpClientProvider = Provider<http.Client?>((ref) => null);

final lastValidConfigStoreProvider = Provider<LastValidConfigStore>((ref) {
  return LastValidConfigStore();
});

final remoteConfigClockProvider = Provider<DateTime Function()>((ref) {
  return () => DateTime.now().toUtc();
});

final v2PrimaryBrokerUrlProvider = Provider<String>((ref) {
  return EndpointConstants.v2PrimaryBrokerUrl;
});

final v2MirrorUrlsProvider = Provider<List<String>>((ref) {
  return EndpointConstants.v2DefaultMirrorUrls;
});

final v2ChannelTimeoutProvider = Provider<Duration>((ref) {
  return EndpointConstants.v2ChannelTimeout;
});

final v2ExpiryGraceProvider = Provider<Duration>((ref) {
  return EndpointConstants.v2RemoteExpiryGrace;
});

final remoteConfigProvider =
    NotifierProvider<RemoteConfigController, RemoteConfigState>(
  RemoteConfigController.new,
);
