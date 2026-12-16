import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../constants/endpoint_constants.dart';
import 'remote_config_models.dart';

class Ed25519VerifyResult {
  const Ed25519VerifyResult({
    required this.isValid,
    this.matchedKeyId,
    this.failureReason,
  });

  final bool isValid;
  final String? matchedKeyId;
  final String? failureReason;
}

class VerifiedDohTxtMirror {
  const VerifiedDohTxtMirror({
    required this.mirrorUrl,
    required this.expiresAtUtc,
    required this.matchedKeyId,
  });

  final String mirrorUrl;
  final DateTime expiresAtUtc;
  final String? matchedKeyId;
}

/// Canonical JSON encoder matching `admin-tool` byte-for-byte for v2 signing.
abstract final class CanonicalJson {
  static Object? canonicalizeValue(Object? value) {
    if (value is Map) {
      final sorted = <String, Object?>{};
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      for (final key in keys) {
        sorted[key] = canonicalizeValue(value[key]);
      }
      return sorted;
    }
    if (value is List) {
      return value.map(canonicalizeValue).toList(growable: false);
    }
    return value;
  }

  static String encodeWithoutSignature(Map<String, Object?> payload) {
    final copy = Map<String, Object?>.from(payload);
    copy.remove('signature');
    return jsonEncode(canonicalizeValue(copy));
  }
}

/// Cryptographic Ed25519 verifier supporting Dual-Key Rotation (`primary` +
/// `backup`) per `docs/05` §3 and canonical v2 envelope + DoH TXT verification
/// per `docs/08` §5. Only public keys are embedded in the client.
class Ed25519ConfigVerifier {
  Ed25519ConfigVerifier({
    this.primaryPublicKeyBase64 = RemoteConfigPublicKeys.primaryPublicKeyBase64,
    this.backupPublicKeyBase64 = RemoteConfigPublicKeys.backupPublicKeyBase64,
    this.primaryKeyId = RemoteConfigPublicKeys.primaryKeyId,
    this.backupKeyId = RemoteConfigPublicKeys.backupKeyId,
  });

  final String primaryPublicKeyBase64;
  final String backupPublicKeyBase64;
  final String primaryKeyId;
  final String backupKeyId;

  static final Ed25519 _algorithm = Ed25519();

  /// Accepts either raw 64-byte Base64 text in `remote-config.sig` OR a JSON
  /// envelope containing `signature_base64` / `signature`.
  static Uint8List? extractSignatureBytes(String signatureFileText) {
    final trimmed = signatureFileText.trim();
    if (trimmed.isEmpty) return null;

    var b64 = trimmed;
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, Object?>) {
          b64 = (decoded['signature_base64'] ?? decoded['signature'] ?? '')
              .toString()
              .trim();
        }
      } on Object {
        return null;
      }
    }
    if (b64.isEmpty) return null;
    try {
      final bytes = base64Decode(b64);
      return bytes.length == 64 ? Uint8List.fromList(bytes) : null;
    } on Object {
      return null;
    }
  }

  Future<Ed25519VerifyResult> verifyPayloadBytes({
    required List<int> payloadBytes,
    required String signatureFileText,
  }) async {
    final sigBytes = extractSignatureBytes(signatureFileText);
    if (sigBytes == null) {
      return const Ed25519VerifyResult(
        isValid: false,
        failureReason: 'malformed_signature_base64_or_length',
      );
    }

    final candidates = <({String keyId, String keyB64})>[
      (keyId: primaryKeyId, keyB64: primaryPublicKeyBase64),
      if (backupPublicKeyBase64.trim().isNotEmpty)
        (keyId: backupKeyId, keyB64: backupPublicKeyBase64),
    ];

    for (final candidate in candidates) {
      final pubBytes = _decodePublicKey(candidate.keyB64);
      if (pubBytes == null) continue;
      final publicKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      final signature = Signature(sigBytes, publicKey: publicKey);
      try {
        final ok = await _algorithm.verify(payloadBytes, signature: signature);
        if (ok) {
          return Ed25519VerifyResult(isValid: true, matchedKeyId: candidate.keyId);
        }
      } on Object {
        // Malformed public key or signature format — fall through safely.
      }
    }

    return const Ed25519VerifyResult(
      isValid: false,
      failureReason: 'ed25519_signature_mismatch',
    );
  }

  /// Verifies a v2 JSON envelope whose `signature` field signs the canonical
  /// JSON representation of all remaining fields.
  Future<Ed25519VerifyResult> verifyV2CanonicalJson(
    Map<String, Object?> payloadMap,
  ) async {
    final sigText = payloadMap['signature']?.toString().trim() ?? '';
    if (sigText.isEmpty) {
      return const Ed25519VerifyResult(
        isValid: false,
        failureReason: 'missing_signature_field',
      );
    }
    final canonical = CanonicalJson.encodeWithoutSignature(payloadMap);
    return verifyPayloadBytes(
      payloadBytes: utf8.encode(canonical),
      signatureFileText: sigText,
    );
  }

  /// Verifies a signed DoH TXT mirror discovery record:
  /// `v=azadi2;url=https://<mirror>/v2/config;exp=<ISO8601>;sig=<base64>`
  Future<VerifiedDohTxtMirror?> verifyDohTxtRecord(
    String rawTxtRecord, {
    DateTime? nowUtc,
    Duration graceWindow = EndpointConstants.v2RemoteExpiryGrace,
  }) async {
    final trimmed = rawTxtRecord.trim();
    if (trimmed.isEmpty) return null;

    final fields = <String, String>{};
    for (final segment in trimmed.split(';')) {
      final idx = segment.indexOf('=');
      if (idx <= 0 || idx >= segment.length - 1) continue;
      final key = segment.substring(0, idx).trim();
      final val = segment.substring(idx + 1).trim();
      fields[key] = val;
    }

    if (fields['v'] != 'azadi2') return null;
    final url = fields['url'] ?? '';
    final expRaw = fields['exp'] ?? '';
    final sig = fields['sig'] ?? '';
    if (!isSafeHttpsUrl(url) || expRaw.isEmpty || sig.isEmpty) {
      return null;
    }

    final expUtc = DateTime.tryParse(expRaw)?.toUtc();
    if (expUtc == null) return null;
    final now = (nowUtc ?? DateTime.now()).toUtc();
    if (now.isAfter(expUtc.add(graceWindow))) {
      return null;
    }

    final canonicalMessage = 'azadi-doh-v2|$url|$expRaw';
    final verify = await verifyPayloadBytes(
      payloadBytes: utf8.encode(canonicalMessage),
      signatureFileText: sig,
    );
    if (!verify.isValid) return null;

    return VerifiedDohTxtMirror(
      mirrorUrl: url,
      expiresAtUtc: expUtc,
      matchedKeyId: verify.matchedKeyId,
    );
  }

  static List<int>? _decodePublicKey(String keyB64) {
    try {
      final bytes = base64Decode(keyB64.trim());
      return bytes.length == 32 ? bytes : null;
    } on Object {
      return null;
    }
  }
}
