import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../constants/endpoint_constants.dart';

class Ed25519VerifyResult {
  const Ed25519VerifyResult({
    required this.isValid,
    this.matchedKeyId,
  });

  final bool isValid;
  final String? matchedKeyId;
}

/// Cryptographic Ed25519 verifier supporting Dual-Key Rotation (`primary` +
/// `backup`) per `docs/05` §3 so MITM / mirror tampering is rejected offline.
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
      return const Ed25519VerifyResult(isValid: false);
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

    return const Ed25519VerifyResult(isValid: false);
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
