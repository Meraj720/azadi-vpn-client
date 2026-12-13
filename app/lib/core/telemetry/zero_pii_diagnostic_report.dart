import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../config/settings/app_settings.dart';
import '../constants/brand_constants.dart';
import '../remote_config/telemetry_service.dart';
import '../vpn/vpn_state.dart';
import 'in_memory_log_store.dart';

/// Strict user-initiated Zero-PII scrubber normalizing all sensitive markers
/// (`IPv4`, `IPv6`, `UUID`, Reality `public_key`/`short_id`, `Ed25519` signatures,
/// bearer/API tokens, `SSID`/`BSSID`/MAC, hardware IDs, user paths, emails,
/// and browsing URLs/domains) to `[REDACTED]` (`docs/08` §7).
abstract final class DiagnosticScrubber {
  static const String redacted = '[REDACTED]';

  static String scrub(String input, {int maxLength = 4096}) {
    if (input.isEmpty) return '';
    var out = TelemetryScrubber.scrubText(input, maxLength: maxLength);
    out = out
        .replaceAll(r'C:\Users\<USER>', redacted)
        .replaceAll('/<USER_HOME>', redacted)
        .replaceAll('<UUID>', redacted)
        .replaceAll('<EMAIL>', redacted)
        .replaceAll('<URL>', redacted)
        .replaceAll('<IP>', redacted)
        .replaceAll('<HOST>', redacted);
    if (out.length > maxLength) {
      out = out.substring(0, maxLength);
    }
    return out;
  }
}

/// Sanitized aggregate network interface category (never raw SSID or carrier IP).
enum DiagnosticNetworkType {
  wifi('Wi-Fi'),
  cellular('Cellular'),
  ethernet('Ethernet'),
  unknown('Unknown');

  const DiagnosticNetworkType(this.label);

  final String label;

  static Future<DiagnosticNetworkType> detect() async {
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return DiagnosticNetworkType.unknown;
    }
    try {
      final ifaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      var sawCellular = false;
      var sawEthernet = false;
      for (final iface in ifaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('tun') ||
            name.contains('wintun') ||
            name.contains('azadi')) {
          continue;
        }
        if (name.contains('wi-fi') ||
            name.contains('wifi') ||
            name.contains('wlan')) {
          return DiagnosticNetworkType.wifi;
        }
        if (name.contains('rmnet') ||
            name.contains('ccmni') ||
            name.contains('cellular') ||
            name.contains('wwan') ||
            name.contains('lte')) {
          sawCellular = true;
        } else if (name.contains('eth') || name.contains('en')) {
          sawEthernet = true;
        }
      }
      if (sawCellular) return DiagnosticNetworkType.cellular;
      if (sawEthernet) return DiagnosticNetworkType.ethernet;
    } on Object {
      // Fail quietly to unknown.
    }
    return DiagnosticNetworkType.unknown;
  }
}

/// User-initiated Zero-PII diagnostic snapshot (`docs/08` §7).
@immutable
class DiagnosticReportBundle {
  const DiagnosticReportBundle({
    required this.appVersion,
    required this.osLabel,
    required this.networkType,
    required this.selectedMode,
    required this.attemptedTransport,
    required this.warpStage,
    required this.errorCode,
    required this.coreExitStatus,
    required this.scrubbedLogs,
  });

  final String appVersion;
  final String osLabel;
  final DiagnosticNetworkType networkType;
  final String selectedMode;
  final String attemptedTransport;
  final WarpConnectionStage warpStage;
  final VpnErrorCode errorCode;
  final String coreExitStatus;
  final List<String> scrubbedLogs;

  Map<String, Object?> toJson() => <String, Object?>{
        'app_version': appVersion,
        'os': osLabel,
        'network_type': networkType.label,
        'selected_mode': selectedMode,
        'attempted_transport': attemptedTransport,
        'warp_stage': warpStage.name,
        'error_code': errorCode.name,
        'core_exit_status': coreExitStatus,
        'scrubbed_logs': scrubbedLogs,
      };

  String formatPlainText() {
    final buf = StringBuffer()
      ..writeln('Azadi VPN — Zero-PII Diagnostic Bundle')
      ..writeln('Destination (manual send): ${DiagnosticReportBuilder.supportEmail}')
      ..writeln('App Version: $appVersion')
      ..writeln('OS: $osLabel')
      ..writeln('Network Type: ${networkType.label}')
      ..writeln('Selected Mode: $selectedMode')
      ..writeln('Attempted Transport: $attemptedTransport')
      ..writeln('WARP Stage: ${warpStage.name}')
      ..writeln('Error Code: ${errorCode.name}')
      ..writeln('Core Exit Status: $coreExitStatus');
    if (scrubbedLogs.isNotEmpty) {
      buf.writeln('Scrubbed Logs (last ${scrubbedLogs.length}):');
      for (final line in scrubbedLogs) {
        buf.writeln('  $line');
      }
    }
    return buf.toString().trimRight();
  }
}

/// Builds strict user-initiated diagnostic bundles (Copy / Preview / `mailto:`).
/// Never transmits automatically in the background.
abstract final class DiagnosticReportBuilder {
  static const String supportEmail = 'support@azadivpn.me';

  static String resolveSelectedModeLabel(AppSettings settings) {
    if (settings.preferredRelayId.startsWith('emergency:')) {
      return 'Emergency';
    }
    return switch (settings.routeMode) {
      AzadiRouteMode.smartConnect => 'Smart Connect',
      AzadiRouteMode.autoDirect => 'WARP',
      AzadiRouteMode.globalReality => 'Global',
    };
  }

  static String resolveSanitizedOsLabel() {
    if (kIsWeb) return 'Web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.windows => 'Windows x64',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.macOS => 'macOS',
      _ => 'Unknown',
    };
  }

  static String extractSanitizedCoreExitStatus(List<AzadiLogEntry> entries) {
    final exitPattern = RegExp(r'\b(?:exit(?:Code|\s*code)?\s*[:=]?\s*-?\d+)\b',
        caseSensitive: false);
    for (final entry in entries.reversed) {
      final match = exitPattern.firstMatch(entry.message);
      if (match != null) {
        return DiagnosticScrubber.scrub(match.group(0) ?? '');
      }
    }
    return 'none';
  }

  static DiagnosticReportBundle build({
    required AppSettings settings,
    required VpnSessionState vpnState,
    required List<AzadiLogEntry> logEntries,
    DiagnosticNetworkType networkType = DiagnosticNetworkType.unknown,
    String? appVersionOverride,
    String? osOverride,
    String? coreExitStatusOverride,
    int maxLogLines = 20,
  }) {
    final rawTransport =
        vpnState.activeTransport ?? vpnState.connectingStage ?? 'none';
    final rawExit = coreExitStatusOverride ??
        extractSanitizedCoreExitStatus(logEntries);

    final tail = logEntries.length > maxLogLines
        ? logEntries.sublist(logEntries.length - maxLogLines)
        : logEntries;

    final scrubbedLogs = tail
        .map((e) => DiagnosticScrubber.scrub(e.formatLine(), maxLength: 320))
        .where((l) => l.isNotEmpty)
        .toList(growable: false);

    return DiagnosticReportBundle(
      appVersion: DiagnosticScrubber.scrub(
        appVersionOverride ?? BrandConstants.appVersion,
        maxLength: 32,
      ),
      osLabel: DiagnosticScrubber.scrub(
        osOverride ?? resolveSanitizedOsLabel(),
        maxLength: 32,
      ),
      networkType: networkType,
      selectedMode: resolveSelectedModeLabel(settings),
      attemptedTransport: DiagnosticScrubber.scrub(rawTransport, maxLength: 96),
      warpStage: vpnState.warpStage,
      errorCode: vpnState.errorCode,
      coreExitStatus: DiagnosticScrubber.scrub(rawExit, maxLength: 64),
      scrubbedLogs: List<String>.unmodifiable(scrubbedLogs),
    );
  }

  /// Creates a manual `mailto:support@azadivpn.me` URI for user-triggered send.
  static Uri buildSupportMailtoUri(
    DiagnosticReportBundle bundle, {
    String? userNote,
  }) {
    final note = userNote == null ? '' : DiagnosticScrubber.scrub(userNote.trim());
    final body = note.isEmpty
        ? bundle.formatPlainText()
        : '$note\n\n---\n${bundle.formatPlainText()}';
    return Uri(
      scheme: 'mailto',
      path: supportEmail,
      queryParameters: <String, String>{
        'subject':
            'Azadi VPN Diagnostic Bundle (v${bundle.appVersion}, ${bundle.osLabel})',
        'body': body,
      },
    );
  }

  static String encodePrettyJson(DiagnosticReportBundle bundle) {
    return const JsonEncoder.withIndent('  ').convert(bundle.toJson());
  }
}
