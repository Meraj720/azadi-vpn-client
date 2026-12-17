import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../config/settings/settings_provider.dart';
import '../constants/endpoint_constants.dart';
import '../telemetry/in_memory_log_store.dart';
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
    this.lastFetchDiagnostic,
    this.lastUpdatedRevision,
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
  final String? lastFetchDiagnostic;

  /// Non-null only when a verified v2 config strictly advances from an existing
  /// prior verified revision (`newRevision > previousRevision`, never on fresh
  /// install and at most once per revision).
  final int? lastUpdatedRevision;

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
    String? lastFetchDiagnostic,
    bool clearLastFetchDiagnostic = false,
    int? lastUpdatedRevision,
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
      lastFetchDiagnostic: clearLastFetchDiagnostic
          ? null
          : (lastFetchDiagnostic ?? this.lastFetchDiagnostic),
      lastUpdatedRevision: lastUpdatedRevision ?? this.lastUpdatedRevision,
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
  http.Client? _ownedDirectClient;
  late http.Client _client;
  http.Client? _directClient;
  late Ed25519ConfigVerifier _verifier;
  late LastValidConfigStore _cacheStore;
  late DateTime Function() _nowUtc;
  Completer<void>? _cacheLoadCompleter;
  Completer<void>? _bootstrapCompleter;
  Future<bool>? _inFlightRefresh;
  int _lastNotifiedRevision = 0;
  bool _disposed = false;

  /// Creates an `http.Client` that explicitly bypasses any OS/environment
  /// system proxy (`HttpClient.findProxy = (_) => 'DIRECT'`) so a stale or
  /// broken Windows system proxy can never lock out remote config fetching.
  static http.Client createDirectHttpClient() {
    final ioHttp = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = EndpointConstants.v2ChannelTimeout;
    return IOClient(ioHttp);
  }

  @override
  RemoteConfigState build() {
    _disposed = false;
    _ownedClient?.close();
    _ownedDirectClient?.close();
    final injectedClient = ref.read(remoteConfigHttpClientProvider);
    final injectedDirect = ref.read(remoteConfigDirectHttpClientProvider);
    _ownedClient = injectedClient == null ? http.Client() : null;
    _client = injectedClient ?? _ownedClient!;
    if (injectedDirect != null) {
      _ownedDirectClient = null;
      _directClient = injectedDirect;
    } else if (injectedClient == null && !kIsWeb) {
      _ownedDirectClient = createDirectHttpClient();
      _directClient = _ownedDirectClient;
    } else {
      _ownedDirectClient = null;
      _directClient = null;
    }
    _verifier = ref.read(ed25519ConfigVerifierProvider);
    _cacheStore = ref.read(lastValidConfigStoreProvider);
    _nowUtc = ref.read(remoteConfigClockProvider);
    _cacheLoadCompleter = Completer<void>();
    _bootstrapCompleter = Completer<void>();
    _inFlightRefresh = null;
    _lastNotifiedRevision = 0;

    ref.onDispose(() {
      _disposed = true;
      _ttlTimer?.cancel();
      _ttlTimer = null;
      _ownedClient?.close();
      _ownedClient = null;
      _ownedDirectClient?.close();
      _ownedDirectClient = null;
      _directClient = null;
      if (_cacheLoadCompleter != null && !_cacheLoadCompleter!.isCompleted) {
        _cacheLoadCompleter!.complete();
      }
      if (_bootstrapCompleter != null && !_bootstrapCompleter!.isCompleted) {
        _bootstrapCompleter!.complete();
      }
    });

    Future<void>.microtask(_bootstrap);
    return RemoteConfigState(config: RemoteConfigPayload.defaults());
  }

  bool get _isInactive => _disposed || !ref.mounted;

  void _log(AzadiLogLevel level, String message) {
    if (_isInactive) return;
    try {
      ref.read(inMemoryLogStoreProvider.notifier).add(
            level: level,
            module: 'config',
            message: message,
          );
    } on Object {
      // Never let diagnostic logging disrupt config verification or disposal.
    }
  }

  Future<void> _bootstrap() async {
    try {
      await _loadChannel4LocalSignedCache();
    } finally {
      if (_cacheLoadCompleter != null && !_cacheLoadCompleter!.isCompleted) {
        _cacheLoadCompleter!.complete();
      }
    }
    try {
      if (_isInactive) return;
      await refresh();
    } finally {
      if (_bootstrapCompleter != null && !_bootstrapCompleter!.isCompleted) {
        _bootstrapCompleter!.complete();
      }
    }
  }

  /// Ensures startup cache loading and any in-flight remote config fetch have
  /// completed before starting a VPN connect sequence. When [requireGlobalNodes]
  /// is `true` and active Global candidates are still empty (for example on a
  /// fresh install or after a transient startup fetch failure), triggers an
  /// immediate on-demand 4-channel fetch (`Primary -> Mirror -> DoH TXT -> Local Cache`)
  /// before allowing `globalNodeUnavailable` to be raised.
  Future<RemoteConfigPayload> ensureConfigReadyForConnect({
    required bool requireGlobalNodes,
    bool Function()? isCancelled,
  }) async {
    if (_isInactive || (isCancelled?.call() ?? false)) {
      return state.config;
    }

    final cacheCompleter = _cacheLoadCompleter;
    if (cacheCompleter != null && !cacheCompleter.isCompleted) {
      await _awaitOrCancel(cacheCompleter.future, isCancelled);
    }
    if (_isInactive || (isCancelled?.call() ?? false)) {
      return state.config;
    }

    final inFlight = _inFlightRefresh;
    final bootCompleter = _bootstrapCompleter;
    if (inFlight != null) {
      _log(
        AzadiLogLevel.info,
        'Waiting for in-flight remote config fetch before VPN connect',
      );
      await _awaitOrCancel(inFlight, isCancelled);
    } else if (bootCompleter != null && !bootCompleter.isCompleted) {
      _log(
        AzadiLogLevel.info,
        'Waiting for initial remote config bootstrap before VPN connect',
      );
      await _awaitOrCancel(bootCompleter.future, isCancelled);
    }
    if (_isInactive || (isCancelled?.call() ?? false)) {
      return state.config;
    }

    if (requireGlobalNodes && !state.config.hasActiveGlobalNodes) {
      _log(
        AzadiLogLevel.info,
        'Active Global nodes empty before connect (source=${state.source.name}, rev=${state.config.revision}); triggering on-demand 4-channel fetch',
      );
      await _awaitOrCancel(refresh(), isCancelled);
      if (_isInactive || (isCancelled?.call() ?? false)) {
        return state.config;
      }
      if (!state.config.hasActiveGlobalNodes) {
        _log(
          AzadiLogLevel.error,
          'On-demand remote config fetch still has 0 active Global nodes (source=${state.source.name}, rev=${state.config.revision}, detail=${state.lastFetchDiagnostic ?? 'none'})',
        );
      }
    }

    return state.config;
  }

  Future<void> _awaitOrCancel(
    Future<Object?> target,
    bool Function()? isCancelled,
  ) async {
    if (isCancelled == null) {
      await target;
      return;
    }
    if (isCancelled()) return;
    final completer = Completer<void>();
    Timer? pollTimer;
    pollTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (_isInactive || isCancelled()) {
        pollTimer?.cancel();
        if (!completer.isCompleted) completer.complete();
      }
    });
    unawaited(
      target.then(
        (_) {
          pollTimer?.cancel();
          if (!completer.isCompleted) completer.complete();
        },
        onError: (Object _) {
          pollTimer?.cancel();
          if (!completer.isCompleted) completer.complete();
        },
      ),
    );
    await completer.future;
  }

  Future<bool> _loadChannel4LocalSignedCache() async {
    if (_isInactive) return false;
    final repo = ref.read(settingsRepositoryProvider);
    final storedRevision = repo.loadLastValidRevision();

    // Prefer `last_valid_config.json` for v2; fall back to SettingsRepository.
    final diskV2Json = await _cacheStore.readRawJson(
      onDiagnosticLog: (msg) => _log(AzadiLogLevel.warn, msg),
    );
    if (_isInactive) return false;
    if (diskV2Json != null) {
      final applied = await _tryVerifyV2LocalCache(
        rawJson: diskV2Json,
        storedRevision: storedRevision,
        cacheOrigin: 'disk',
      );
      if (applied || _isInactive) return applied;
    }

    final cached = repo.loadVerifiedRemoteConfigCache();
    if (cached == null) return false;

    final decodedMap = _decodeJsonMap(cached.configJson);
    if (decodedMap != null &&
        (decodedMap['schema_version'] as num?)?.toInt() == 2) {
      final applied = await _tryVerifyV2LocalCache(
        rawJson: cached.configJson,
        storedRevision: storedRevision,
        cacheOrigin: 'prefs',
      );
      if (applied && !_isInactive) {
        // Self-heal disk cache if `last_valid_config.json` was missing/corrupt.
        await _cacheStore.writeRawJson(
          cached.configJson,
          onDiagnosticLog: (msg) => _log(AzadiLogLevel.warn, msg),
        );
      }
      return applied;
    }

    if (storedRevision > 0) {
      // Never downgrade a client that already has a verified v2 revision.
      _log(
        AzadiLogLevel.warn,
        'Rejected cached v1 config: anti-downgrade guard active (stored_rev=$storedRevision)',
      );
      return false;
    }

    final verify = await _verifier.verifyPayloadBytes(
      payloadBytes: utf8.encode(cached.configJson),
      signatureFileText: cached.signatureText,
    );
    if (!verify.isValid || _isInactive) {
      _log(
        AzadiLogLevel.warn,
        'Rejected cached v1 config: Ed25519 verification failed (${verify.failureReason ?? 'invalid'})',
      );
      return false;
    }

    final parseRes = _decodeAndValidateWithReason(cached.configJson);
    final parsed = parseRes.payload;
    if (parsed == null || _isInactive) {
      _log(
        AzadiLogLevel.warn,
        'Rejected cached v1 config: schema parse failed (${parseRes.failureReason ?? 'invalid'})',
      );
      return false;
    }

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedCache,
      activeChannel: RemoteConfigChannel.localSignedCache,
      lastMatchedKeyId: verify.matchedKeyId,
    );
    _log(
      AzadiLogLevel.info,
      'Loaded verified local v1 cache (version=${parsed.configVersion}, global_nodes=${parsed.vpnRouting.globalNodes.length})',
    );
    _scheduleNextRefresh(parsed.ttlSeconds);
    return true;
  }

  Future<bool> _tryVerifyV2LocalCache({
    required String rawJson,
    required int storedRevision,
    required String cacheOrigin,
  }) async {
    final decodedMap = _decodeJsonMap(rawJson);
    if (decodedMap == null) {
      _log(
        AzadiLogLevel.warn,
        'Rejected local v2 cache ($cacheOrigin): malformed JSON envelope',
      );
      return false;
    }
    final verify = await _verifier.verifyV2CanonicalJson(decodedMap);
    if (!verify.isValid) {
      _log(
        AzadiLogLevel.warn,
        'Rejected local v2 cache ($cacheOrigin): Ed25519 check failed (${verify.failureReason ?? 'invalid'})',
      );
      return false;
    }

    final parseRes = RemoteConfigPayload.tryParseWithReason(decodedMap);
    final parsed = parseRes.payload;
    if (parsed == null || !parsed.isV2) {
      _log(
        AzadiLogLevel.warn,
        'Rejected local v2 cache ($cacheOrigin): schema invalid (${parseRes.failureReason ?? 'not_v2'})',
      );
      return false;
    }
    if (parsed.isRollbackComparedToRevision(storedRevision)) {
      _log(
        AzadiLogLevel.warn,
        'Rejected local v2 cache ($cacheOrigin): anti-rollback (cache_rev=${parsed.revision} < stored_rev=$storedRevision)',
      );
      return false;
    }
    if (state.source != RemoteConfigSource.bundledDefault &&
        parsed.isRollbackComparedTo(state.config)) {
      _log(
        AzadiLogLevel.warn,
        'Rejected local v2 cache ($cacheOrigin): anti-rollback against active rev=${state.config.revision}',
      );
      return false;
    }
    if (_isInactive) return false;

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedCache,
      activeChannel: RemoteConfigChannel.localSignedCache,
      lastMatchedKeyId: verify.matchedKeyId,
    );
    _log(
      AzadiLogLevel.info,
      'Loaded verified local v2 cache ($cacheOrigin): rev=${parsed.revision}, global_subset=${parsed.globalSubset.length}, active_global=${parsed.activeGlobalSubsetCount}',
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
    if (_isInactive) return false;
    final existing = _inFlightRefresh;
    if (existing != null) {
      return existing;
    }

    final future = _executeRefresh();
    _inFlightRefresh = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightRefresh, future)) {
        _inFlightRefresh = null;
      }
    }
  }

  Future<bool> _executeRefresh() async {
    if (_isInactive) return false;

    final repo = ref.read(settingsRepositoryProvider);
    final primaryUrl = ref.read(v2PrimaryBrokerUrlProvider);
    final configuredMirrors = ref.read(v2MirrorUrlsProvider);
    final channelTimeout = ref.read(v2ChannelTimeoutProvider);
    final expiryGrace = ref.read(v2ExpiryGraceProvider);

    state = state.copyWith(isFetching: true);

    final cohortId = await repo.loadOrRotateWeeklyCohortId(nowUtc: _nowUtc());
    if (_isInactive) return false;
    var anyTamperDetected = false;
    final failureDiagnostics = <String>[];

    void recordFailure(String summary, {bool securityRejection = false}) {
      failureDiagnostics.add(summary);
      if (securityRejection) {
        _log(AzadiLogLevel.warn, summary);
      }
    }

    Future<bool> tryV2Endpoint(
      String baseUrl,
      RemoteConfigChannel channel, {
      String? discoveredMirror,
    }) async {
      if (!isSafeHttpsUrl(baseUrl) || _isInactive) return false;
      final requestUri = _withCohortId(Uri.parse(baseUrl), cohortId);
      final fetchRes = await _fetchV2RawJson(
        requestUri,
        channel: channel,
        timeout: channelTimeout,
      );
      if (_isInactive) return false;
      if (fetchRes.rawJson == null) {
        recordFailure(
          '${channel.name}=${fetchRes.failureReason ?? 'unknown_error'}',
        );
        return false;
      }

      final result = await _validateAndApplyV2Payload(
        rawJson: fetchRes.rawJson!,
        channel: channel,
        expiryGrace: expiryGrace,
        discoveredMirror: discoveredMirror,
        usedDirectFallback: fetchRes.usedDirectFallback,
      );
      if (result.tamperDetected) {
        anyTamperDetected = true;
      }
      if (!result.accepted && result.failureReason != null) {
        recordFailure(
          'Channel ${channel.name} rejected payload: ${result.failureReason}',
          securityRejection: true,
        );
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
    final dohDiagnostics = <String>[];
    final dohService = DohTxtDiscoveryService(
      client: _client,
      directFallbackClient: _directClient,
      verifier: _verifier,
      nowUtc: _nowUtc,
      channelTimeout: channelTimeout,
      expiryGrace: expiryGrace,
      onDiagnosticLog: dohDiagnostics.add,
    );
    final discovered = await dohService.discoverVerifiedMirror();
    if (_isInactive) return false;
    if (discovered != null) {
      if (await tryV2Endpoint(
        discovered.mirrorUrl,
        RemoteConfigChannel.dohTxtDiscovery,
        discoveredMirror: discovered.mirrorUrl,
      )) {
        return true;
      }
    } else {
      final dohDetail = dohDiagnostics.isEmpty
          ? 'no_verified_mirror'
          : dohDiagnostics.take(3).join(',');
      recordFailure('dohTxtDiscovery=$dohDetail');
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

    final diagnosticSummary = failureDiagnostics.isEmpty
        ? 'all_channels_unavailable'
        : failureDiagnostics.take(4).join(' ; ');
    state = state.copyWith(
      isFetching: false,
      lastAttemptedFetchFailed: true,
      lastFetchDiagnostic: diagnosticSummary,
      rejectedTamperCount: anyTamperDetected
          ? state.rejectedTamperCount + 1
          : state.rejectedTamperCount,
    );
    _log(
      anyTamperDetected ? AzadiLogLevel.warn : AzadiLogLevel.debug,
      'Remote config refresh failed (active_source=${state.source.name}, rev=${state.config.revision}): $diagnosticSummary',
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
        _log(
          AzadiLogLevel.warn,
          'Legacy v1 config rejected: Ed25519 verification failed (${verify.failureReason ?? 'invalid'})',
        );
        onTamper();
        continue;
      }

      final payloadText = utf8.decode(fetched.payloadBytes, allowMalformed: false);
      final parseRes = _decodeAndValidateWithReason(payloadText);
      final parsed = parseRes.payload;
      if (parsed == null) {
        _log(
          AzadiLogLevel.warn,
          'Legacy v1 config rejected: schema invalid (${parseRes.failureReason ?? 'invalid'})',
        );
        onTamper();
        continue;
      }
      if (state.source != RemoteConfigSource.bundledDefault &&
          parsed.isRollbackComparedTo(state.config)) {
        _log(
          AzadiLogLevel.warn,
          'Legacy v1 config rejected: anti-rollback guard triggered',
        );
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
        clearLastFetchDiagnostic: true,
        lastVerifiedAtUtc: _nowUtc(),
        lastMatchedKeyId: verify.matchedKeyId,
      );
      _log(
        AzadiLogLevel.ok,
        'Verified legacy v1 remote config (version=${parsed.configVersion}, key=${verify.matchedKeyId ?? 'unknown'})',
      );
      _scheduleNextRefresh(parsed.ttlSeconds);
      return true;
    }
    return false;
  }

  Future<({bool accepted, bool tamperDetected, String? failureReason})>
      _validateAndApplyV2Payload({
    required String rawJson,
    required RemoteConfigChannel channel,
    required Duration expiryGrace,
    String? discoveredMirror,
    bool usedDirectFallback = false,
  }) async {
    if (_isInactive) {
      return (accepted: false, tamperDetected: false, failureReason: 'disposed');
    }
    final decodedMap = _decodeJsonMap(rawJson);
    if (decodedMap == null) {
      return (
        accepted: false,
        tamperDetected: false,
        failureReason: 'invalid_json_envelope',
      );
    }

    final verify = await _verifier.verifyV2CanonicalJson(decodedMap);
    if (_isInactive) {
      return (accepted: false, tamperDetected: false, failureReason: 'disposed');
    }
    if (!verify.isValid) {
      return (
        accepted: false,
        tamperDetected: true,
        failureReason: verify.failureReason ?? 'ed25519_signature_invalid',
      );
    }

    final parseRes = RemoteConfigPayload.tryParseWithReason(decodedMap);
    final parsed = parseRes.payload;
    if (parsed == null || !parsed.isV2) {
      return (
        accepted: false,
        tamperDetected: true,
        failureReason:
            'v2_schema_invalid(${parseRes.failureReason ?? 'not_v2'})',
      );
    }

    if (parsed.isExpiredAt(_nowUtc(), grace: expiryGrace)) {
      return (
        accepted: false,
        tamperDetected: true,
        failureReason:
            'payload_expired(rev=${parsed.revision},expires_at=${parsed.expiresAt})',
      );
    }

    final repo = ref.read(settingsRepositoryProvider);
    final storedRevision = repo.loadLastValidRevision();
    final activeV2Revision =
        state.source != RemoteConfigSource.bundledDefault && state.config.isV2
            ? state.config.revision
            : 0;
    final previousRevision =
        storedRevision > activeV2Revision ? storedRevision : activeV2Revision;
    if (parsed.isRollbackComparedToRevision(storedRevision)) {
      return (
        accepted: false,
        tamperDetected: true,
        failureReason:
            'anti_rollback_rejected(incoming=${parsed.revision},stored=$storedRevision)',
      );
    }
    if (state.source != RemoteConfigSource.bundledDefault &&
        parsed.isRollbackComparedTo(state.config)) {
      return (
        accepted: false,
        tamperDetected: true,
        failureReason:
            'anti_rollback_rejected(incoming=${parsed.revision},active=${state.config.revision})',
      );
    }

    await _cacheStore.writeRawJson(
      rawJson,
      onDiagnosticLog: (msg) => _log(AzadiLogLevel.warn, msg),
    );
    if (_isInactive) {
      return (accepted: false, tamperDetected: false, failureReason: 'disposed');
    }
    await repo.saveLastValidRevision(parsed.revision);
    await repo.saveVerifiedRemoteConfigCache(
      configJson: rawJson,
      signatureText: parsed.signature,
    );
    if (_isInactive) {
      return (accepted: false, tamperDetected: false, failureReason: 'disposed');
    }

    final persistedNotified = repo.loadLastNotifiedRevision();
    final highestNotified = _lastNotifiedRevision > persistedNotified
        ? _lastNotifiedRevision
        : persistedNotified;
    final shouldNotifyServerUpdate = previousRevision > 0 &&
        parsed.revision > previousRevision &&
        parsed.revision > highestNotified;
    if (shouldNotifyServerUpdate) {
      _lastNotifiedRevision = parsed.revision;
      await repo.saveLastNotifiedRevision(parsed.revision);
      if (_isInactive) {
        return (
          accepted: false,
          tamperDetected: false,
          failureReason: 'disposed',
        );
      }
    }

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedRemote,
      activeChannel: channel,
      isFetching: false,
      lastAttemptedFetchFailed: false,
      clearLastFetchDiagnostic: true,
      lastVerifiedAtUtc: _nowUtc(),
      lastMatchedKeyId: verify.matchedKeyId,
      discoveredDohMirrorUrl: discoveredMirror,
      lastUpdatedRevision: shouldNotifyServerUpdate
          ? parsed.revision
          : state.lastUpdatedRevision,
    );
    final directTag = usedDirectFallback ? ', via DIRECT proxy-bypass' : '';
    _log(
      AzadiLogLevel.ok,
      'Verified remote config v2 rev=${parsed.revision} via ${channel.name} (key=${verify.matchedKeyId ?? 'unknown'}, global_subset=${parsed.globalSubset.length}, active_global=${parsed.activeGlobalSubsetCount}$directTag)',
    );
    _scheduleNextRefresh(parsed.ttlSeconds);
    return (accepted: true, tamperDetected: false, failureReason: null);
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
        if (result.failureReason != null) {
          _log(
            AzadiLogLevel.warn,
            'Manual v2 config rejected: ${result.failureReason}',
          );
        }
        state = state.copyWith(
          rejectedTamperCount: state.rejectedTamperCount + 1,
          lastFetchDiagnostic: result.failureReason,
        );
      }
      return result.accepted;
    }

    final repo = ref.read(settingsRepositoryProvider);
    if (repo.loadLastValidRevision() > 0) {
      _log(
        AzadiLogLevel.warn,
        'Manual v1 config rejected: anti-downgrade guard active',
      );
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
      _log(
        AzadiLogLevel.warn,
        'Manual v1 config rejected: Ed25519 invalid (${verify.failureReason ?? 'invalid'})',
      );
      state = state.copyWith(
        rejectedTamperCount: state.rejectedTamperCount + 1,
      );
      return false;
    }
    final parseRes = _decodeAndValidateWithReason(configJson);
    final parsed = parseRes.payload;
    if (parsed == null) {
      _log(
        AzadiLogLevel.warn,
        'Manual v1 config rejected: schema invalid (${parseRes.failureReason ?? 'invalid'})',
      );
      state = state.copyWith(
        rejectedTamperCount: state.rejectedTamperCount + 1,
      );
      return false;
    }
    if (state.source != RemoteConfigSource.bundledDefault &&
        parsed.isRollbackComparedTo(state.config)) {
      _log(
        AzadiLogLevel.warn,
        'Manual v1 config rejected: anti-rollback guard triggered',
      );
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
      clearLastFetchDiagnostic: true,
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

  Future<({String? rawJson, String? failureReason, bool usedDirectFallback})>
      _fetchV2RawJson(
    Uri uri, {
    required RemoteConfigChannel channel,
    required Duration timeout,
  }) async {
    Future<({String? rawJson, String? failureReason, bool usedDirectFallback})>
        runWithClient(
      http.Client target,
      String transportMode, {
      required bool isDirect,
    }) async {
      try {
        final resp = await target
            .get(
              uri,
              headers: const <String, String>{
                'Accept': 'application/json',
              },
            )
            .timeout(timeout);
        if (resp.statusCode != 200) {
          return (
            rawJson: null,
            failureReason: 'http_${resp.statusCode}($transportMode)',
            usedDirectFallback: isDirect,
          );
        }
        if (resp.bodyBytes.isEmpty) {
          return (
            rawJson: null,
            failureReason: 'empty_body($transportMode)',
            usedDirectFallback: isDirect,
          );
        }
        if (resp.bodyBytes.length > 512 * 1024) {
          return (
            rawJson: null,
            failureReason: 'payload_too_large($transportMode)',
            usedDirectFallback: isDirect,
          );
        }
        return (
          rawJson: utf8.decode(resp.bodyBytes, allowMalformed: false),
          failureReason: null,
          usedDirectFallback: isDirect,
        );
      } on TimeoutException {
        return (
          rawJson: null,
          failureReason: 'timeout_${timeout.inMilliseconds}ms($transportMode)',
          usedDirectFallback: isDirect,
        );
      } on FormatException {
        return (
          rawJson: null,
          failureReason: 'utf8_decode_error($transportMode)',
          usedDirectFallback: isDirect,
        );
      } on HandshakeException {
        return (
          rawJson: null,
          failureReason: 'tls_handshake_error($transportMode)',
          usedDirectFallback: isDirect,
        );
      } on SocketException {
        return (
          rawJson: null,
          failureReason: 'socket_error($transportMode)',
          usedDirectFallback: isDirect,
        );
      } on http.ClientException {
        return (
          rawJson: null,
          failureReason: 'http_client_error($transportMode)',
          usedDirectFallback: isDirect,
        );
      } on Object catch (err) {
        return (
          rawJson: null,
          failureReason: '${err.runtimeType}($transportMode)',
          usedDirectFallback: isDirect,
        );
      }
    }

    final primary = await runWithClient(_client, 'default', isDirect: false);
    if (primary.rawJson != null || _isInactive) {
      return primary;
    }

    final direct = _directClient;
    if (direct != null && !identical(direct, _client)) {
      final fallback = await runWithClient(direct, 'direct', isDirect: true);
      if (fallback.rawJson != null) {
        return fallback;
      }
      return (
        rawJson: null,
        failureReason:
            '${primary.failureReason}|direct_retry=${fallback.failureReason}',
        usedDirectFallback: true,
      );
    }

    return primary;
  }

  Future<({List<int> payloadBytes, String signatureText})?> _fetchLegacyFromMirror(
    String jsonUrl,
  ) async {
    if (!isSafeHttpsUrl(jsonUrl)) return null;
    final jsonUri = Uri.parse(jsonUrl);
    final sigUri = _deriveSignatureUri(jsonUri);

    Future<({List<int> payloadBytes, String signatureText})?> runWithClient(
      http.Client target,
    ) async {
      try {
        final jsonResp = await target.get(jsonUri).timeout(
              const Duration(seconds: 6),
            );
        if (jsonResp.statusCode != 200 || jsonResp.bodyBytes.isEmpty) {
          return null;
        }
        if (jsonResp.bodyBytes.length > 512 * 1024) {
          return null;
        }
        final sigResp = await target.get(sigUri).timeout(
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

    final primary = await runWithClient(_client);
    if (primary != null || _isInactive) return primary;
    final direct = _directClient;
    if (direct != null && !identical(direct, _client)) {
      return runWithClient(direct);
    }
    return null;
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

  static ({RemoteConfigPayload? payload, String? failureReason})
      _decodeAndValidateWithReason(String jsonText) {
    final decoded = _decodeJsonMap(jsonText);
    if (decoded == null) {
      return (payload: null, failureReason: 'invalid_json_envelope');
    }
    return RemoteConfigPayload.tryParseWithReason(decoded);
  }
}

final ed25519ConfigVerifierProvider = Provider<Ed25519ConfigVerifier>((ref) {
  return Ed25519ConfigVerifier();
});

final remoteConfigHttpClientProvider = Provider<http.Client?>((ref) => null);

final remoteConfigDirectHttpClientProvider =
    Provider<http.Client?>((ref) => null);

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
