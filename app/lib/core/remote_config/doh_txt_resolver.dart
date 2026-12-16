import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../constants/endpoint_constants.dart';
import 'ed25519_verifier.dart';

enum DohProviderKind {
  cloudflare,
  google,
  quad9,
}

class DohResolverEndpoint {
  const DohResolverEndpoint({
    required this.kind,
    required this.name,
    required this.baseUrl,
    this.usesWireFormat = false,
  });

  final DohProviderKind kind;
  final String name;
  final String baseUrl;
  final bool usesWireFormat;
}

/// Discovers and Ed25519-verifies a backup Mirror Worker URL from DNS-over-HTTPS
/// (`1.1.1.1`, `dns.google`, `9.9.9.9`) TXT records (`docs/08` §5 Channel 3).
class DohTxtDiscoveryService {
  DohTxtDiscoveryService({
    required this.client,
    required this.verifier,
    this.directFallbackClient,
    this.onDiagnosticLog,
    DateTime Function()? nowUtc,
    this.channelTimeout = EndpointConstants.v2ChannelTimeout,
    this.expiryGrace = EndpointConstants.v2RemoteExpiryGrace,
    this.recordName = EndpointConstants.v2DohTxtRecordName,
    this.endpoints = defaultEndpoints,
  }) : _nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  final http.Client client;
  final http.Client? directFallbackClient;
  final void Function(String message)? onDiagnosticLog;
  final Ed25519ConfigVerifier verifier;
  final DateTime Function() _nowUtc;
  final Duration channelTimeout;
  final Duration expiryGrace;
  final String recordName;
  final List<DohResolverEndpoint> endpoints;

  static String _safeProviderLabel(DohProviderKind kind) => switch (kind) {
        DohProviderKind.cloudflare => 'cloudflare_doh',
        DohProviderKind.google => 'google_doh',
        DohProviderKind.quad9 => 'quad9_doh',
      };

  static const List<DohResolverEndpoint> defaultEndpoints = <DohResolverEndpoint>[
    DohResolverEndpoint(
      kind: DohProviderKind.cloudflare,
      name: '1.1.1.1',
      baseUrl: 'https://1.1.1.1/dns-query',
      usesWireFormat: false,
    ),
    DohResolverEndpoint(
      kind: DohProviderKind.google,
      name: 'dns.google',
      baseUrl: 'https://dns.google/resolve',
      usesWireFormat: false,
    ),
    DohResolverEndpoint(
      kind: DohProviderKind.quad9,
      name: '9.9.9.9',
      baseUrl: 'https://9.9.9.9/dns-query',
      usesWireFormat: true,
    ),
  ];

  /// Queries `1.1.1.1`, `dns.google`, and `9.9.9.9` for [recordName] TXT
  /// records within a strict 4-second channel budget, verifying the Ed25519
  /// signature and expiry on every TXT string.
  Future<VerifiedDohTxtMirror?> discoverVerifiedMirror() async {
    final deadline = _nowUtc().add(channelTimeout);
    for (final endpoint in endpoints) {
      final remaining = deadline.difference(_nowUtc());
      if (remaining <= Duration.zero) {
        return null;
      }
      final txtStrings = await _queryEndpoint(endpoint, remaining);
      for (final rawTxt in txtStrings) {
        final verified = await verifier.verifyDohTxtRecord(
          rawTxt,
          nowUtc: _nowUtc(),
          graceWindow: expiryGrace,
        );
        if (verified != null) {
          return verified;
        }
        onDiagnosticLog?.call(
          'Channel 3 (${_safeProviderLabel(endpoint.kind)}) TXT record rejected (invalid format, expired, or Ed25519 mismatch)',
        );
      }
    }
    return null;
  }

  Future<List<String>> _queryEndpoint(
    DohResolverEndpoint endpoint,
    Duration timeout,
  ) async {
    final label = _safeProviderLabel(endpoint.kind);
    final Uri uri;
    final Map<String, String> headers;
    if (endpoint.usesWireFormat) {
      final packet = buildDnsTxtQueryPacket(recordName);
      final dnsB64 = base64Url.encode(packet).replaceAll('=', '');
      uri = Uri.parse('${endpoint.baseUrl}?dns=$dnsB64');
      headers = const <String, String>{
        'Accept': 'application/dns-message',
      };
    } else {
      uri = Uri.parse(
        '${endpoint.baseUrl}?name=${Uri.encodeQueryComponent(recordName)}&type=TXT',
      );
      headers = const <String, String>{
        'Accept': 'application/dns-json',
      };
    }

    Future<http.Response?> execute(http.Client target, String mode) async {
      try {
        final resp = await target.get(uri, headers: headers).timeout(timeout);
        if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
          onDiagnosticLog?.call(
            'Channel 3 ($label, $mode) failed: HTTP ${resp.statusCode} (bytes=${resp.bodyBytes.length})',
          );
          return null;
        }
        return resp;
      } on TimeoutException {
        onDiagnosticLog?.call('Channel 3 ($label, $mode) timed out');
        return null;
      } on Object catch (err) {
        onDiagnosticLog?.call(
          'Channel 3 ($label, $mode) request failed (${err.runtimeType})',
        );
        return null;
      }
    }

    var resp = await execute(client, 'default');
    if (resp == null &&
        directFallbackClient != null &&
        !identical(directFallbackClient, client)) {
      onDiagnosticLog?.call(
        'Channel 3 ($label) retrying via DIRECT (bypassing system proxy)',
      );
      resp = await execute(directFallbackClient!, 'direct');
    }
    if (resp == null) {
      return const <String>[];
    }

    final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
    final bodyTrimmed =
        utf8.decode(resp.bodyBytes, allowMalformed: true).trimLeft();
    if (contentType.contains('json') || bodyTrimmed.startsWith('{')) {
      return extractTxtStringsFromDnsJson(bodyTrimmed);
    }
    return extractTxtStringsFromDnsPacket(resp.bodyBytes);
  }

  /// Parses `application/dns-json` TXT answers (Cloudflare `1.1.1.1` & Google `dns.google`).
  static List<String> extractTxtStringsFromDnsJson(String jsonText) {
    try {
      final decoded = jsonDecode(jsonText);
      if (decoded is! Map) return const <String>[];
      if ((decoded['Status'] as num?)?.toInt() != 0) {
        return const <String>[];
      }
      final answers = decoded['Answer'];
      if (answers is! List) return const <String>[];
      final results = <String>[];
      for (final item in answers) {
        if (item is! Map) continue;
        final type = (item['type'] as num?)?.toInt();
        if (type != null && type != 16) continue;
        final rawData = item['data']?.toString().trim() ?? '';
        if (rawData.isEmpty) continue;
        final unquoted = _unquoteDnsJsonTxt(rawData);
        if (unquoted.isNotEmpty) {
          results.add(unquoted);
        }
      }
      return results;
    } on Object {
      return const <String>[];
    }
  }

  static String _unquoteDnsJsonTxt(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('"')) return trimmed;
    final buffer = StringBuffer();
    var inQuotes = false;
    var escaped = false;
    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (escaped) {
        buffer.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == '"') {
        inQuotes = !inQuotes;
        continue;
      }
      if (inQuotes) {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  /// Builds a minimal RFC 1035 / RFC 8484 DNS TXT (type 16, class IN) query packet.
  static Uint8List buildDnsTxtQueryPacket(String domainName) {
    final clean = domainName.trim().replaceAll(RegExp(r'\.+$'), '');
    final builder = BytesBuilder(copy: false);
    // Header: ID=0x0000 (RFC 8484 recommended), Flags=0x0100 (RD=1), QDCOUNT=1
    builder.add(const <int>[
      0x00, 0x00, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]);
    for (final label in clean.split('.')) {
      final bytes = utf8.encode(label);
      if (bytes.isEmpty || bytes.length > 63) continue;
      builder.addByte(bytes.length);
      builder.add(bytes);
    }
    builder.addByte(0x00); // Root label
    builder.add(const <int>[0x00, 0x10, 0x00, 0x01]); // QTYPE=TXT (16), QCLASS=IN (1)
    return builder.toBytes();
  }

  /// Extracts TXT (type 16) strings from a binary RFC 1035 / RFC 8484 DNS response.
  static List<String> extractTxtStringsFromDnsPacket(Uint8List packet) {
    if (packet.length < 12) return const <String>[];
    final qdCount = (packet[4] << 8) | packet[5];
    final anCount = (packet[6] << 8) | packet[7];
    var offset = 12;

    int? skipDnsName(int pos) {
      var cursor = pos;
      var hops = 0;
      while (cursor < packet.length && hops < 64) {
        final len = packet[cursor];
        if (len == 0) {
          return cursor + 1;
        }
        if ((len & 0xC0) == 0xC0) {
          return cursor + 2 <= packet.length ? cursor + 2 : null;
        }
        cursor += 1 + len;
        hops++;
      }
      return null;
    }

    for (var q = 0; q < qdCount; q++) {
      final afterName = skipDnsName(offset);
      if (afterName == null || afterName + 4 > packet.length) {
        return const <String>[];
      }
      offset = afterName + 4;
    }

    final results = <String>[];
    for (var a = 0; a < anCount; a++) {
      final afterName = skipDnsName(offset);
      if (afterName == null || afterName + 10 > packet.length) {
        break;
      }
      final rrType = (packet[afterName] << 8) | packet[afterName + 1];
      final rdLength = (packet[afterName + 8] << 8) | packet[afterName + 9];
      final rdataStart = afterName + 10;
      final rdataEnd = rdataStart + rdLength;
      if (rdataEnd > packet.length) break;

      if (rrType == 16) {
        final txtBuffer = StringBuffer();
        var cursor = rdataStart;
        while (cursor < rdataEnd) {
          final chunkLen = packet[cursor];
          cursor += 1;
          if (cursor + chunkLen > rdataEnd) break;
          txtBuffer.write(
            utf8.decode(packet.sublist(cursor, cursor + chunkLen), allowMalformed: true),
          );
          cursor += chunkLen;
        }
        final str = txtBuffer.toString();
        if (str.isNotEmpty) {
          results.add(str);
        }
      }
      offset = rdataEnd;
    }

    return results;
  }
}
