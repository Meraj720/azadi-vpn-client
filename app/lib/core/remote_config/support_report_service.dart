import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../config/settings/app_settings.dart';
import '../constants/endpoint_constants.dart';
import '../telemetry/in_memory_log_store.dart';
import 'announcement_service.dart';
import 'remote_config_models.dart';
import 'remote_config_service.dart';
import 'telemetry_service.dart';

enum SupportIssueCategory {
  connection('connection'),
  speed('speed'),
  smartRoute('smart_route'),
  uiBug('ui_bug'),
  other('other');

  const SupportIssueCategory(this.apiKey);

  final String apiKey;

  String label({required bool isFa}) {
    return switch (this) {
      SupportIssueCategory.connection => isFa ? 'مشکل اتصال' : 'Connection',
      SupportIssueCategory.speed => isFa ? 'سرعت و قطعی' : 'Speed',
      SupportIssueCategory.smartRoute =>
        isFa ? 'مسیر هوشمند (.ir)' : 'Smart Route',
      SupportIssueCategory.uiBug => isFa ? 'رابط کاربری / باگ' : 'UI / Bug',
      SupportIssueCategory.other => isFa ? 'سایر موارد' : 'Other',
    };
  }
}

class SupportReportResult {
  const SupportReportResult({
    required this.ok,
    this.errorReason,
  });

  final bool ok;
  final String? errorReason;
}

/// Zero-IP manual user issue reporter sending minimal scrubbed context to
/// `https://azadivpn.me/api/v1/support`.
class SupportReportService {
  SupportReportService({
    http.Client? httpClient,
  }) : _injectedClient = httpClient;

  static const int minMessageLength = 10;
  static const int maxMessageLength = 1000;
  static const int maxContactLength = 120;
  static const int maxLogLines = 30;
  static const int maxLogsChars = 7500;

  final http.Client? _injectedClient;
  http.Client? _ownedClient;

  http.Client get _client => _injectedClient ?? (_ownedClient ??= http.Client());

  void dispose() {
    _ownedClient?.close();
    _ownedClient = null;
  }

  static String resolveActivePlanKey(AppSettings settings) {
    if (settings.preferredRelayId.startsWith('emergency:')) {
      return 'emergency';
    }
    return switch (settings.routeMode) {
      AzadiRouteMode.smartConnect => 'smart',
      AzadiRouteMode.autoDirect => 'turbo',
      AzadiRouteMode.globalReality => 'global',
    };
  }

  static String? validateMessage(String rawMessage, {required bool isFa}) {
    final trimmed = rawMessage.trim();
    if (trimmed.length < minMessageLength) {
      return isFa
          ? 'لطفاً شرح مشکل را حداقل در ۱۰ کاراکتر بنویسید.'
          : 'Please describe the issue in at least 10 characters.';
    }
    if (trimmed.length > maxMessageLength) {
      return isFa
          ? 'شرح مشکل نباید بیش از ۱۰۰۰ کاراکتر باشد.'
          : 'Issue description must be 1000 characters or fewer.';
    }
    return null;
  }

  /// Extracts and scrubs up to the last [maxLogLines] entries using
  /// [TelemetryScrubber] so no IPs, UUIDs, usernames, or domains leave device.
  static String buildScrubbedLogsExcerpt(List<AzadiLogEntry> entries) {
    if (entries.isEmpty) return '';
    final slice = entries.length > maxLogLines
        ? entries.sublist(entries.length - maxLogLines)
        : entries;
    final scrubbedLines = slice
        .map((e) => TelemetryScrubber.scrubText(e.formatLine(), maxLength: 320))
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    final joined = scrubbedLines.join('\n');
    if (joined.length <= maxLogsChars) {
      return joined;
    }
    return joined.substring(joined.length - maxLogsChars);
  }

  static String sanitizeContact(String? rawContact) {
    final clean = (rawContact ?? '')
        .replaceAll(RegExp(r'[\r\n\t\x00-\x1f\x7f]'), ' ')
        .trim();
    if (clean.length <= maxContactLength) return clean;
    return clean.substring(0, maxContactLength);
  }

  static Map<String, Object?> buildPayload({
    required String appVersion,
    required String platform,
    required String activePlan,
    required SupportIssueCategory category,
    required String message,
    String? contact,
    String? scrubbedLogs,
  }) {
    final cleanContact = sanitizeContact(contact);
    final cleanLogs = (scrubbedLogs ?? '').trim();
    return <String, Object?>{
      'app_version': TelemetryScrubber.scrubText(appVersion, maxLength: 24),
      'platform': platform == 'android' ? 'android' : 'windows',
      'active_plan': activePlan,
      'category': category.apiKey,
      'message': message.trim(),
      if (cleanContact.isNotEmpty) 'contact': cleanContact,
      if (cleanLogs.isNotEmpty) 'scrubbed_logs': cleanLogs,
    };
  }

  Future<SupportReportResult> submitReport({
    required SupportIssueCategory category,
    required String message,
    required AppSettings settings,
    required bool attachScrubbedLogs,
    required List<AzadiLogEntry> logEntries,
    String? contact,
    String? appVersionOverride,
  }) async {
    final validationError = validateMessage(
      message,
      isFa: settings.effectiveLocaleCode == 'fa',
    );
    if (validationError != null) {
      return SupportReportResult(ok: false, errorReason: validationError);
    }

    if (!isSafeHttpsUrl(EndpointConstants.supportReportUrl)) {
      return const SupportReportResult(
        ok: false,
        errorReason: 'Unsafe support endpoint URL.',
      );
    }

    final appVersion = appVersionOverride ?? await resolveCurrentAppVersion();
    final scrubbedLogs =
        attachScrubbedLogs ? buildScrubbedLogsExcerpt(logEntries) : '';

    final payload = buildPayload(
      appVersion: appVersion,
      platform: currentTargetPlatformKey(),
      activePlan: resolveActivePlanKey(settings),
      category: category,
      message: message,
      contact: contact,
      scrubbedLogs: scrubbedLogs,
    );

    try {
      final encoded = jsonEncode(payload);
      if (utf8.encode(encoded).length > 16384) {
        return const SupportReportResult(
          ok: false,
          errorReason: 'Report payload exceeds maximum allowed size.',
        );
      }
      final resp = await _client
          .post(
            Uri.parse(EndpointConstants.supportReportUrl),
            headers: const <String, String>{
              'Content-Type': 'application/json',
            },
            body: encoded,
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return const SupportReportResult(ok: true);
      }
      return SupportReportResult(
        ok: false,
        errorReason: 'Server returned HTTP ${resp.statusCode}.',
      );
    } on TimeoutException {
      return const SupportReportResult(
        ok: false,
        errorReason: 'Request timed out while contacting support.',
      );
    } on Object {
      return const SupportReportResult(
        ok: false,
        errorReason: 'Network unavailable while sending report.',
      );
    }
  }
}

final supportReportServiceProvider = Provider<SupportReportService>((ref) {
  final service = SupportReportService(
    httpClient: ref.read(remoteConfigHttpClientProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});
