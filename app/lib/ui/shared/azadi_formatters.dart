import 'package:material_ui/material_ui.dart';

import '../../config/settings/app_settings.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/vpn/vpn_state.dart';
import '../theme/azadi_colors.dart';

/// Locale formatting, Persian digit conversion, and Stage 1 status/label helpers
/// aligned with `docs/02-visual-identity.md` §6, §11.1, and §12.1.
abstract final class AzadiFormatters {
  static const Map<String, String> _persianDigitMap = <String, String>{
    '0': '۰',
    '1': '۱',
    '2': '۲',
    '3': '۳',
    '4': '۴',
    '5': '۵',
    '6': '۶',
    '7': '۷',
    '8': '۸',
    '9': '۹',
  };

  /// Converts ASCII digits `0-9` into Persian digits `۰-۹` when [isFa] is true.
  static String localizeDigits(String input, {required bool isFa}) {
    if (!isFa) return input;
    final sb = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      sb.write(_persianDigitMap[ch] ?? ch);
    }
    return sb.toString();
  }

  static String formatDurationHms(int totalSeconds, {required bool isFa}) {
    final clamped = totalSeconds < 0 ? 0 : totalSeconds;
    final h = (clamped ~/ 3600).toString().padLeft(2, '0');
    final m = ((clamped % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (clamped % 60).toString().padLeft(2, '0');
    return localizeDigits('$h:$m:$s', isFa: isFa);
  }

  /// Formats real-time download/upload throughput strictly in real bytes/sec
  /// (`KB/s`, `MB/s`, `GB/s`) so speed matches `formatTotalBytes` (`Total MB`).
  static String formatSpeedBytesPerSec(
    double bytesPerSec, {
    required bool isFa,
    required bool connected,
  }) {
    if (!connected) return '-- MB/s';
    final safeBytes = bytesPerSec < 0 ? 0.0 : bytesPerSec;
    final String str;
    if (safeBytes >= 1024.0 * 1024.0 * 1024.0) {
      str = '${(safeBytes / (1024.0 * 1024.0 * 1024.0)).toStringAsFixed(2)} GB/s';
    } else if (safeBytes >= 1024.0 * 1024.0) {
      str = '${(safeBytes / (1024.0 * 1024.0)).toStringAsFixed(2)} MB/s';
    } else if (safeBytes >= 1024.0) {
      str = '${(safeBytes / 1024.0).toStringAsFixed(0)} KB/s';
    } else if (safeBytes > 0) {
      str = '${safeBytes.toStringAsFixed(0)} B/s';
    } else {
      str = '0 KB/s';
    }
    return localizeDigits(str, isFa: isFa);
  }

  static String formatTotalBytes(
    int totalBytes, {
    required bool isFa,
    required bool connected,
  }) {
    if (!connected) {
      return isFa ? 'مجموع ۰ MB' : 'Total 0 MB';
    }
    final String sizeText;
    if (totalBytes >= 1024 * 1024 * 1024) {
      sizeText = '${(totalBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    } else if (totalBytes >= 1024 * 1024) {
      sizeText = '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } else if (totalBytes >= 1024) {
      sizeText = '${(totalBytes / 1024).toStringAsFixed(0)} KB';
    } else {
      sizeText = '0 MB';
    }
    final localized = localizeDigits(sizeText, isFa: isFa);
    return isFa ? 'مجموع $localized' : 'Total $localized';
  }

  static String formatPingMs(int? pingMs, {required bool isFa}) {
    if (pingMs == null) return '-- ms';
    return '${localizeDigits('$pingMs', isFa: isFa)} ms';
  }

  /// Never displays mocked protocol names (`VLESS Reality`); always returns real
  /// active Stage 1 engine/transport labels (`Auto`, `Aether MASQUE`, etc.).
  static String activeStage1TransportLabel(
    VpnSessionState vpn,
    AppSettings settings, {
    required bool isFa,
  }) {
    final active = vpn.activeTransport?.trim();
    if (active != null && active.isNotEmpty) {
      return active;
    }
    return switch (settings.preferredRelayId) {
      'aether_masque' => 'Aether MASQUE',
      'aether_wg' => 'Aether WireGuard',
      _ => switch (settings.routeMode) {
          AzadiRouteMode.smartConnect =>
            isFa ? 'اتصال هوشمند' : 'Smart Connect',
          AzadiRouteMode.autoDirect => 'Aether MASQUE',
          AzadiRouteMode.globalReality => 'VLESS + Reality',
        },
    };
  }

  static String windowsModeLabel(
    WindowsConnectionMode mode,
    AppLocalizations l10n,
  ) {
    return switch (mode) {
      WindowsConnectionMode.tun => 'TUN',
      WindowsConnectionMode.systemProxy => l10n.windowsModeSystemProxy,
      WindowsConnectionMode.localProxy => 'Local Proxy',
    };
  }

  static Color statusAccent(VpnConnectionStatus status, AzadiPaletteExtension p) {
    return switch (status) {
      VpnConnectionStatus.connected =>
        p.isDark ? AzadiColors.statusConnected : const Color(0xFF047857),
      VpnConnectionStatus.connecting =>
        p.isDark ? AzadiColors.statusConnecting : const Color(0xFFB45309),
      VpnConnectionStatus.error =>
        p.isDark ? AzadiColors.statusError : const Color(0xFFB91C1C),
      VpnConnectionStatus.idle => p.textMain,
    };
  }

  static Color latencyColor(int pingMs, AzadiPaletteExtension p) {
    if (pingMs <= 400) {
      return p.isDark ? AzadiColors.statusConnected : const Color(0xFF047857);
    }
    if (pingMs <= 800) {
      return p.isDark ? AzadiColors.statusConnecting : const Color(0xFFB45309);
    }
    return p.isDark ? AzadiColors.statusError : const Color(0xFFB91C1C);
  }
}
