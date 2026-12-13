import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_provider.dart';
import '../constants/endpoint_constants.dart';
import 'announcement_service.dart';
import 'remote_config_service.dart';

/// Strips IPs, local user paths (Windows/macOS/Linux/Android), domains, URLs,
/// Reality/Ed25519 keys, tokens, SSIDs/BSSIDs/MACs, hardware IDs, and emails
/// so zero PII ever leaves the client device (`docs/05` & `docs/08` §7).
abstract final class TelemetryScrubber {
  static final RegExp _winUserPath = RegExp(
    r'[A-Za-z]:[/\\]Users[/\\][^/\\\s"\x27<>]+',
    caseSensitive: false,
  );
  static final RegExp _unixUserPath = RegExp(
    r'/(?:Users|home)/[^/\s"\x27<>]+|/data/user/\d+/[^/\s"\x27<>]+',
  );
  static final RegExp _uuid = RegExp(
    r'\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b',
  );
  static final RegExp _macOrBssid = RegExp(
    r'\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b',
  );
  static final RegExp _kvSecrets = RegExp(
    r'\b(public_key|private_key|short_id|pbk|sid|sig|signature|token|bearer|api_key|secret|auth)\s*([:=])\s*["\x27]?[A-Za-z0-9_+/=.-]{4,}["\x27]?',
    caseSensitive: false,
  );
  static final RegExp _bearerHeader = RegExp(
    r'\bBearer\s+[A-Za-z0-9_.~+/=-]{8,}',
    caseSensitive: false,
  );
  static final RegExp _ssidKv = RegExp(
    r'\b(ssid|bssid|wifi_name|ap_name|station)\s*([:=])\s*(?:"[^"\r\n]+"|\x27[^\x27\r\n]+\x27|[^\s,;]+)',
    caseSensitive: false,
  );
  static final RegExp _hardwareIdKv = RegExp(
    r'\b(android_id|imei|imsi|iccid|serial|hwid|device_id|machine_id|hardware_id|udid)\s*([:=])\s*(?:"[^"\r\n]+"|\x27[^\x27\r\n]+\x27|[^\s,;]+)',
    caseSensitive: false,
  );
  static final RegExp _longCryptoToken = RegExp(
    r'(?<![A-Za-z0-9_+/=-])(?:[A-Za-z0-9+/]{40,}={0,2}|[A-Za-z0-9_-]{42,44}={0,2}|[A-Za-z0-9+/]{84,88}={0,2})(?![A-Za-z0-9_+/=-])',
  );
  static final RegExp _ipv4 = RegExp(
    r'\b\d{1,3}(?:\.\d{1,3}){3}(?::\d{1,5})?\b',
  );
  static final RegExp _bracketedIpv6 = RegExp(
    r'\[(?:[0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}(?:%[A-Za-z0-9_.-]+)?\](?::\d{1,5})?',
  );
  static final RegExp _ipv6Compressed = RegExp(
    r'(?<![A-Za-z0-9_:])(?:[0-9a-fA-F]{1,4}:){1,7}:(?:[0-9a-fA-F]{1,4}:?){0,6}(?:%[A-Za-z0-9_.-]+)?(?![A-Za-z0-9_])',
  );
  static final RegExp _ipv6Full = RegExp(
    r'(?<![A-Za-z0-9_:])(?:[0-9a-fA-F]{1,4}:){3,7}[0-9a-fA-F]{1,4}(?:%[A-Za-z0-9_.-]+)?(?![A-Za-z0-9_])',
  );
  static final RegExp _email = RegExp(
    r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
  );
  static final RegExp _url =
      RegExp(r'(?:https?|wss?|socks5?)://[^\s"\x27<>]+', caseSensitive: false);
  static final RegExp _domain = RegExp(
    r'\b(?!(?:dart|package|flutter|azadi_vpn)\b)[a-zA-Z0-9-]{1,63}(?:\.[a-zA-Z0-9-]{1,63})*\.[a-zA-Z]{2,}\b',
  );

  static String scrubText(String input, {int maxLength = 2048}) {
    if (input.isEmpty) return '';
    var sanitized = input
        .replaceAll(_winUserPath, r'C:\Users\<USER>')
        .replaceAll(_unixUserPath, '/<USER_HOME>')
        .replaceAll(_uuid, '<UUID>')
        .replaceAll(_macOrBssid, '[REDACTED]')
        .replaceAllMapped(_kvSecrets, (m) => '${m.group(1)}${m.group(2)}[REDACTED]')
        .replaceAll(_bearerHeader, 'Bearer [REDACTED]')
        .replaceAllMapped(_ssidKv, (m) => '${m.group(1)}${m.group(2)}[REDACTED]')
        .replaceAllMapped(_hardwareIdKv, (m) => '${m.group(1)}${m.group(2)}[REDACTED]')
        .replaceAll(_email, '<EMAIL>')
        .replaceAll(_url, '<URL>')
        .replaceAll(_bracketedIpv6, '<IP>')
        .replaceAll(_ipv6Compressed, '<IP>')
        .replaceAll(_ipv6Full, '<IP>')
        .replaceAll(_ipv4, '<IP>')
        .replaceAll(_longCryptoToken, '[REDACTED]')
        .replaceAllMapped(_domain, (match) {
          final v = match.group(0) ?? '';
          // Preserve Dart/Kotlin/C++ source filenames while scrubbing hostnames.
          if (v.endsWith('.dart') || v.endsWith('.kt') || v.endsWith('.cpp')) {
            return v;
          }
          return '<HOST>';
        });
    if (sanitized.length > maxLength) {
      sanitized = sanitized.substring(0, maxLength);
    }
    return sanitized;
  }

  static String extractAppStackSummary(
    StackTrace? stackTrace, {
    int maxLines = 6,
  }) {
    if (stackTrace == null || maxLines <= 0) return '';
    final nonEmpty = stackTrace
        .toString()
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (nonEmpty.isEmpty) return '';
    final appFrames = nonEmpty
        .where((line) => line.contains('package:azadi_vpn/'))
        .take(maxLines)
        .toList(growable: false);
    final selected = appFrames.isNotEmpty
        ? appFrames
        : nonEmpty.take(maxLines).toList(growable: false);
    return selected.join('\n');
  }

  static String bucketDurationMs(int durationMs) {
    if (durationMs < 100) return '<100ms';
    if (durationMs < 500) return '100-500ms';
    if (durationMs < 2000) return '500-2000ms';
    return '2000ms+';
  }

  static String extractOsMajorVersion() {
    final full = defaultTargetPlatform == TargetPlatform.android
        ? 'android'
        : 'windows';
    return full;
  }
}

/// Strictly IP-free, PII-scrubbed operational telemetry & crash intake client
/// gated behind `settings.anonymousDiagnosticsEnabled`.
class TelemetryService {
  TelemetryService({
    required http.Client? client,
    required this._readSettings,
    required this._readLocaleCode,
  }) : _injectedClient = client;

  final http.Client? _injectedClient;
  final AppSettings Function() _readSettings;
  final String Function() _readLocaleCode;
  http.Client? _ownedClient;
  bool _appActiveSent = false;
  bool _crashSendInFlight = false;

  http.Client get _client => _injectedClient ?? (_ownedClient ??= http.Client());

  void dispose() {
    _ownedClient?.close();
    _ownedClient = null;
  }

  Future<bool> sendAppActiveOnce() async {
    if (_appActiveSent) return false;
    final appVersion = await resolveCurrentAppVersion();
    final ok = await _sendEvent(<String, Object?>{
      'event_type': 'app_active',
      'platform': currentTargetPlatformKey(),
      'app_version': appVersion,
      'os_major': TelemetryScrubber.extractOsMajorVersion(),
      'locale': _readLocaleCode() == 'en' ? 'en' : 'fa',
    });
    if (ok) _appActiveSent = true;
    return ok;
  }

  Future<bool> sendVpnConnectResult({
    required String engineKey,
    required bool success,
    String? errorCode,
    int durationMs = 0,
  }) async {
    return _sendEvent(<String, Object?>{
      'event_type': 'vpn_connect_result',
      'platform': currentTargetPlatformKey(),
      'engine': engineKey,
      'success': success,
      if (errorCode != null && errorCode.isNotEmpty) 'error_code': errorCode,
      'duration_ms_bucket': TelemetryScrubber.bucketDurationMs(durationMs),
    });
  }

  Future<bool> sendAdEvent({
    required String campaignId,
    required String slotType,
    required String action,
  }) async {
    return _sendEvent(<String, Object?>{
      'event_type': 'ad_event',
      'platform': currentTargetPlatformKey(),
      'campaign_id': TelemetryScrubber.scrubText(campaignId, maxLength: 64),
      'slot_type': slotType == 'video' ? 'video' : 'popup',
      'action': action == 'click' ? 'click' : 'impression',
    });
  }

  Future<bool> sendCrashReport({
    required Object error,
    StackTrace? stackTrace,
  }) async {
    if (_crashSendInFlight || !_readSettings().anonymousDiagnosticsEnabled) {
      return false;
    }
    _crashSendInFlight = true;
    try {
      final typeName = TelemetryScrubber.scrubText(
        error.runtimeType.toString(),
        maxLength: 80,
      );
      final scrubbedMessage = TelemetryScrubber.scrubText(
        error.toString(),
        maxLength: 240,
      );
      final appSummary = TelemetryScrubber.extractAppStackSummary(stackTrace);
      final scrubbedTrace = TelemetryScrubber.scrubText(
        appSummary.isEmpty ? scrubbedMessage : '$scrubbedMessage\n$appSummary',
        maxLength: 1800,
      );
      return await _sendEvent(<String, Object?>{
        'event_type': 'crash_report',
        'platform': currentTargetPlatformKey(),
        'error_type': typeName,
        'stack_trace': scrubbedTrace,
      });
    } on Object {
      return false;
    } finally {
      _crashSendInFlight = false;
    }
  }

  Future<bool> _sendEvent(Map<String, Object?> payload) async {
    if (!_readSettings().anonymousDiagnosticsEnabled) {
      return false;
    }

    final uri = Uri.parse(EndpointConstants.metricsApiUrl);
    try {
      final encoded = jsonEncode(payload);
      if (utf8.encode(encoded).length > 16384) {
        return false;
      }
      final resp = await _client
          .post(
            uri,
            headers: const <String, String>{
              'Content-Type': 'application/json',
            },
            body: encoded,
          )
          .timeout(const Duration(seconds: 4));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } on Object {
      // Zero-IP telemetry must never throw or disrupt UX when offline/blocked.
      return false;
    }
  }
}

final telemetryServiceProvider = Provider<TelemetryService>((ref) {
  final service = TelemetryService(
    client: ref.read(remoteConfigHttpClientProvider),
    readSettings: () => ref.read(settingsProvider),
    readLocaleCode: () => ref.read(settingsProvider).effectiveLocaleCode,
  );
  ref.onDispose(service.dispose);
  return service;
});
