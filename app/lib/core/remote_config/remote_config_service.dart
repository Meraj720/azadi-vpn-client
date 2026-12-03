import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../config/settings/settings_provider.dart';
import '../constants/endpoint_constants.dart';
import 'ed25519_verifier.dart';
import 'remote_config_models.dart';

enum RemoteConfigSource {
  bundledDefault,
  verifiedCache,
  verifiedRemote,
}

class RemoteConfigState {
  const RemoteConfigState({
    required this.config,
    this.source = RemoteConfigSource.bundledDefault,
    this.isFetching = false,
    this.lastAttemptedFetchFailed = false,
    this.lastVerifiedAtUtc,
    this.lastMatchedKeyId,
    this.rejectedTamperCount = 0,
  });

  final RemoteConfigPayload config;
  final RemoteConfigSource source;
  final bool isFetching;
  final bool lastAttemptedFetchFailed;
  final DateTime? lastVerifiedAtUtc;
  final String? lastMatchedKeyId;
  final int rejectedTamperCount;

  RemoteConfigState copyWith({
    RemoteConfigPayload? config,
    RemoteConfigSource? source,
    bool? isFetching,
    bool? lastAttemptedFetchFailed,
    DateTime? lastVerifiedAtUtc,
    String? lastMatchedKeyId,
    int? rejectedTamperCount,
  }) {
    return RemoteConfigState(
      config: config ?? this.config,
      source: source ?? this.source,
      isFetching: isFetching ?? this.isFetching,
      lastAttemptedFetchFailed:
          lastAttemptedFetchFailed ?? this.lastAttemptedFetchFailed,
      lastVerifiedAtUtc: lastVerifiedAtUtc ?? this.lastVerifiedAtUtc,
      lastMatchedKeyId: lastMatchedKeyId ?? this.lastMatchedKeyId,
      rejectedTamperCount: rejectedTamperCount ?? this.rejectedTamperCount,
    );
  }
}

/// Fetches, Ed25519-verifies (Dual-Key Rotation), caches, and periodically
/// refreshes `remote-config.json` + `.sig` from `azadivpn.me` and mirrors.
///
/// Offline/censorship resilient: never blocks app launch or VPN connection on
/// remote unavailability, and automatically retries once a VPN tunnel connects.
class RemoteConfigController extends Notifier<RemoteConfigState> {
  Timer? _ttlTimer;
  http.Client? _ownedClient;
  late http.Client _client;
  late Ed25519ConfigVerifier _verifier;
  bool _disposed = false;

  @override
  RemoteConfigState build() {
    _disposed = false;
    _ownedClient?.close();
    _ownedClient = http.Client();
    _client = ref.read(remoteConfigHttpClientProvider) ?? _ownedClient!;
    _verifier = ref.read(ed25519ConfigVerifierProvider);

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

  Future<void> _bootstrap() async {
    await _loadVerifiedCacheIfValid();
    if (_disposed) return;
    await refresh();
  }

  Future<void> _loadVerifiedCacheIfValid() async {
    final repo = ref.read(settingsRepositoryProvider);
    final cached = repo.loadVerifiedRemoteConfigCache();
    if (cached == null) return;

    final verify = await _verifier.verifyPayloadBytes(
      payloadBytes: utf8.encode(cached.configJson),
      signatureFileText: cached.signatureText,
    );
    if (!verify.isValid) {
      return;
    }

    final parsed = _decodeAndValidate(cached.configJson);
    if (parsed == null || _disposed) return;

    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedCache,
      lastMatchedKeyId: verify.matchedKeyId,
    );
    _scheduleNextRefresh(parsed.ttlSeconds);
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
    if (_disposed || state.isFetching) return false;
    state = state.copyWith(isFetching: true);

    final candidateUrls = <String>{
      EndpointConstants.remoteConfigPrimaryUrl,
      ...state.config.mirrors.where(isSafeHttpsUrl),
    }.toList(growable: false);

    var anyTamperDetected = false;
    for (final jsonUrl in candidateUrls) {
      if (_disposed) return false;
      final fetched = await _fetchFromMirror(jsonUrl);
      if (fetched == null) {
        continue;
      }

      final verify = await _verifier.verifyPayloadBytes(
        payloadBytes: fetched.payloadBytes,
        signatureFileText: fetched.signatureText,
      );
      if (!verify.isValid) {
        anyTamperDetected = true;
        continue;
      }

      final payloadText = utf8.decode(fetched.payloadBytes, allowMalformed: false);
      final parsed = _decodeAndValidate(payloadText);
      if (parsed == null) {
        anyTamperDetected = true;
        continue;
      }
      if (state.source != RemoteConfigSource.bundledDefault &&
          parsed.isRollbackComparedTo(state.config)) {
        anyTamperDetected = true;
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
        isFetching: false,
        lastAttemptedFetchFailed: false,
        lastVerifiedAtUtc: DateTime.now().toUtc(),
        lastMatchedKeyId: verify.matchedKeyId,
      );
      _scheduleNextRefresh(parsed.ttlSeconds);
      return true;
    }

    if (_disposed) return false;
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

  /// Directly verifies and applies an admin-exported JSON + `.sig` pair
  /// (useful both for offline local QA checks and automated verification tests).
  Future<bool> verifyAndApplyRaw({
    required String configJson,
    required String signatureText,
  }) async {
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

    await ref.read(settingsRepositoryProvider).saveVerifiedRemoteConfigCache(
          configJson: configJson,
          signatureText: signatureText,
        );
    state = state.copyWith(
      config: parsed,
      source: RemoteConfigSource.verifiedRemote,
      lastAttemptedFetchFailed: false,
      lastVerifiedAtUtc: DateTime.now().toUtc(),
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

  Future<({List<int> payloadBytes, String signatureText})?> _fetchFromMirror(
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

  static Uri _deriveSignatureUri(Uri jsonUri) {
    final path = jsonUri.path;
    final sigPath = path.endsWith('.json')
        ? '${path.substring(0, path.length - 5)}.sig'
        : '$path.sig';
    return jsonUri.replace(path: sigPath);
  }

  static RemoteConfigPayload? _decodeAndValidate(String jsonText) {
    try {
      final decoded = jsonDecode(jsonText);
      if (decoded is! Map<String, Object?>) return null;
      return RemoteConfigPayload.tryParse(decoded);
    } on Object {
      return null;
    }
  }
}

final ed25519ConfigVerifierProvider = Provider<Ed25519ConfigVerifier>((ref) {
  return Ed25519ConfigVerifier();
});

final remoteConfigHttpClientProvider = Provider<http.Client?>((ref) => null);

final remoteConfigProvider =
    NotifierProvider<RemoteConfigController, RemoteConfigState>(
  RemoteConfigController.new,
);
