import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, kIsWeb, TargetPlatform;

/// Free-plan routing modes for Stage 1:
/// - `smartConnect` (`Smart Connect` — default): tries `Turbo` (`Aether MASQUE Direct`)
///   first and automatically falls back to `Global` (`VLESS + Reality`) when available.
/// - `autoDirect` (`Turbo`): direct `Aether MASQUE` only.
/// - `globalReality` (`Global`): direct `sing-box`
///   `VLESS + XTLS-Vision + Reality` from signed `global_nodes` / local override.
enum AzadiRouteMode {
  smartConnect('smart_connect'),
  autoDirect('auto_direct'),
  globalReality('global_reality');

  const AzadiRouteMode(this.storageKey);
  final String storageKey;

  static AzadiRouteMode fromStorageKey(String? raw) {
    for (final mode in values) {
      if (mode.storageKey == raw) return mode;
    }
    return AzadiRouteMode.smartConnect;
  }
}

/// Selectable Aether core protocol modes matching `aether.exe --help`.
enum AetherProtocol {
  masqueAuto('masque_auto'),
  masqueH3('masque_h3'),
  masqueH2('masque_h2'),
  gool('gool'),
  mim('mim'),
  wireguard('wireguard');

  const AetherProtocol(this.storageKey);
  final String storageKey;

  static AetherProtocol fromStorageKey(String? raw) {
    if (raw == 'gool_classic') return AetherProtocol.gool;
    for (final v in values) {
      if (v.storageKey == raw) return v;
    }
    return AetherProtocol.masqueAuto;
  }
}

/// Aether endpoint scanning mode (`--scan <mode>`).
enum AetherScanMode {
  turbo('turbo'),
  balanced('balanced'),
  thorough('thorough'),
  verified('verified'),
  ironclad('ironclad');

  const AetherScanMode(this.cliValue);
  final String cliValue;

  static AetherScanMode fromCliValue(String? raw) {
    for (final v in values) {
      if (v.cliValue == raw) return v;
    }
    return AetherScanMode.turbo;
  }
}

/// Aether DPI noise obfuscation profile (`--noize <profile>`).
enum DpiNoiseProfile {
  off('off'),
  light('light'),
  firewall('firewall'),
  balanced('balanced'),
  gfw('gfw'),
  aggressive('aggressive');

  const DpiNoiseProfile(this.cliValue);
  final String cliValue;

  static DpiNoiseProfile fromCliValue(String? raw) {
    for (final v in values) {
      if (v.cliValue == raw) return v;
    }
    return DpiNoiseProfile.firewall;
  }
}

/// IP family preference for Aether scan & dial (`-4`, `--dual`, `-6`).
enum AetherIpPreference {
  v4('v4'),
  both('both'),
  v6('v6');

  const AetherIpPreference(this.cliValue);
  final String cliValue;

  static AetherIpPreference fromCliValue(String? raw) {
    for (final v in values) {
      if (v.cliValue == raw) return v;
    }
    return AetherIpPreference.v4;
  }
}

class AzadiCountryOption {
  const AzadiCountryOption({
    required this.code,
    required this.badge,
    required this.nameEn,
    required this.nameFa,
  });

  final String code;
  final String badge;
  final String nameEn;
  final String nameFa;
}

/// Supported exit country options for `--exit-loc <CC>`.
abstract final class AzadiCountries {
  /// Excludes Iran exit colos in Global (Anti-Sanction) mode (`--exit-loc !IR`).
  static const String nonIranSpec = '!IR';

  /// Pro-tier curated locations previewed on the Servers screen (Coming Soon).
  static const List<AzadiCountryOption> proLocations = <AzadiCountryOption>[
    AzadiCountryOption(
      code: 'DE',
      badge: 'DE',
      nameEn: 'Germany',
      nameFa: 'آلمان',
    ),
    AzadiCountryOption(
      code: 'NL',
      badge: 'NL',
      nameEn: 'Netherlands',
      nameFa: 'هلند',
    ),
    AzadiCountryOption(
      code: 'US',
      badge: 'US',
      nameEn: 'United States',
      nameFa: 'آمریکا',
    ),
    AzadiCountryOption(
      code: 'GB',
      badge: 'GB',
      nameEn: 'United Kingdom',
      nameFa: 'بریتانیا',
    ),
    AzadiCountryOption(
      code: 'FR',
      badge: 'FR',
      nameEn: 'France',
      nameFa: 'فرانسه',
    ),
    AzadiCountryOption(
      code: 'FI',
      badge: 'FI',
      nameEn: 'Finland',
      nameFa: 'فنلاند',
    ),
    AzadiCountryOption(
      code: 'CA',
      badge: 'CA',
      nameEn: 'Canada',
      nameFa: 'کانادا',
    ),
    AzadiCountryOption(
      code: 'SG',
      badge: 'SG',
      nameEn: 'Singapore',
      nameFa: 'سنگاپور',
    ),
  ];

  static const List<AzadiCountryOption> all = <AzadiCountryOption>[
    AzadiCountryOption(
      code: 'auto',
      badge: 'AUTO',
      nameEn: 'Auto / Smart',
      nameFa: 'خودکار / هوشمند',
    ),
    AzadiCountryOption(
      code: 'DE',
      badge: 'DE',
      nameEn: 'Germany',
      nameFa: 'آلمان',
    ),
    AzadiCountryOption(
      code: 'NL',
      badge: 'NL',
      nameEn: 'Netherlands',
      nameFa: 'هلند',
    ),
    AzadiCountryOption(
      code: 'US',
      badge: 'US',
      nameEn: 'United States',
      nameFa: 'آمریکا',
    ),
    AzadiCountryOption(
      code: 'GB',
      badge: 'GB',
      nameEn: 'United Kingdom',
      nameFa: 'بریتانیا',
    ),
    AzadiCountryOption(
      code: 'FR',
      badge: 'FR',
      nameEn: 'France',
      nameFa: 'فرانسه',
    ),
    AzadiCountryOption(
      code: 'FI',
      badge: 'FI',
      nameEn: 'Finland',
      nameFa: 'فنلاند',
    ),
    AzadiCountryOption(
      code: 'CA',
      badge: 'CA',
      nameEn: 'Canada',
      nameFa: 'کانادا',
    ),
    AzadiCountryOption(
      code: 'CH',
      badge: 'CH',
      nameEn: 'Switzerland',
      nameFa: 'سوئیس',
    ),
    AzadiCountryOption(
      code: 'SG',
      badge: 'SG',
      nameEn: 'Singapore',
      nameFa: 'سنگاپور',
    ),
    AzadiCountryOption(
      code: 'JP',
      badge: 'JP',
      nameEn: 'Japan',
      nameFa: 'ژاپن',
    ),
    AzadiCountryOption(
      code: 'AT',
      badge: 'AT',
      nameEn: 'Austria',
      nameFa: 'اتریش',
    ),
    AzadiCountryOption(
      code: 'PL',
      badge: 'PL',
      nameEn: 'Poland',
      nameFa: 'لهستان',
    ),
  ];

  static String normalizeCode(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'auto') return 'auto';
    final upper = trimmed.toUpperCase();
    if (upper == nonIranSpec) return nonIranSpec;
    for (final c in all) {
      if (c.code == upper) return upper;
    }
    return 'auto';
  }

  static AzadiCountryOption byCode(String? code) {
    final norm = normalizeCode(code);
    return all.firstWhere(
      (c) => c.code == norm,
      orElse: () => all.first,
    );
  }
}

/// Strict validation helpers for user-supplied anti-censorship CLI values and
/// Split Tunneling rules (`sing-box 1.14.5` safe process, domain & IP/CIDR rules).
abstract final class VpnOptionValidators {
  static final RegExp _fragmentRangeRe = RegExp(r'^\d{1,4}(-\d{1,4})?$');
  static final RegExp _processNameRe = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9._-]{0,122}\.exe$',
    caseSensitive: false,
  );
  static final RegExp _androidPackageRe = RegExp(
    r'^[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)+$',
  );
  static final RegExp _dnsLabelRe = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$',
  );
  static final RegExp _digitsOnlyRe = RegExp(r'^\d+$');

  static const Set<String> protectedCoreProcessNames = <String>{
    'aether.exe',
    'azadivpnservice.exe',
    'sing-box.exe',
  };

  static const Set<String> protectedAndroidPackageNames = <String>{
    'me.azadivpn.app',
  };

  static const int maxSplitTunnelingApps = 128;
  static const int maxSplitTunnelingRules = 256;

  static String sanitizeFragmentSpec(String? raw, {required String fallback}) {
    final trimmed = raw?.trim() ?? '';
    if (_fragmentRangeRe.hasMatch(trimmed)) {
      return trimmed;
    }
    return fallback;
  }

  static String sanitizeUpstreamProxyUrl(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || RegExp(r'[\s\x00-\x1F\x7F"]').hasMatch(trimmed)) {
      return '';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) {
      return '';
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'socks5' && scheme != 'http' && scheme != 'https') {
      return '';
    }
    return trimmed;
  }

  static String normalizeSplitTunnelingMode(String? raw) {
    return raw?.trim().toLowerCase() == 'only' ? 'only' : 'bypass';
  }

  /// Validates a strict `.exe` process name (without path, quotes, or
  /// protected internal VPN service executables).
  static String? normalizeProcessName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty ||
        trimmed.length > 128 ||
        trimmed.contains('..') ||
        trimmed.contains('\\') ||
        trimmed.contains('/') ||
        !_processNameRe.hasMatch(trimmed)) {
      return null;
    }
    final normalized = '${trimmed.substring(0, trimmed.length - 4)}.exe';
    if (protectedCoreProcessNames.contains(normalized.toLowerCase())) {
      return null;
    }
    return normalized;
  }

  static List<String> sanitizeProcessNames(Iterable<String> rawList) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in rawList) {
      final clean = normalizeProcessName(raw);
      if (clean == null) continue;
      final key = clean.toLowerCase();
      if (seen.add(key)) {
        out.add(clean);
        if (out.length >= maxSplitTunnelingApps) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  /// Validates an Android application package name (e.g. `com.whatsapp`),
  /// excluding Azadi VPN's own package (`me.azadivpn.app`).
  static String? normalizeAndroidPackageName(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty ||
        trimmed.length > 128 ||
        !_androidPackageRe.hasMatch(trimmed)) {
      return null;
    }
    if (protectedAndroidPackageNames.contains(trimmed.toLowerCase())) {
      return null;
    }
    return trimmed;
  }

  static List<String> sanitizeAndroidPackageNames(Iterable<String> rawList) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in rawList) {
      final clean = normalizeAndroidPackageName(raw);
      if (clean == null) continue;
      final key = clean.toLowerCase();
      if (seen.add(key)) {
        out.add(clean);
        if (out.length >= maxSplitTunnelingApps) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  static bool get isAndroidPlatform {
    if (kIsWeb) return false;
    final override = debugDefaultTargetPlatformOverride;
    if (override != null) {
      return override == TargetPlatform.android;
    }
    return Platform.isAndroid;
  }

  static List<String> sanitizeSplitTunnelingAppsForPlatform(
    Iterable<String> rawList, {
    bool? isAndroid,
  }) {
    final targetAndroid = isAndroid ?? isAndroidPlatform;
    return targetAndroid
        ? sanitizeAndroidPackageNames(rawList)
        : sanitizeProcessNames(rawList);
  }

  /// Validates and normalizes domain suffix rules such as `example.com` or `.ir`.
  static String? normalizeDomainRule(String? raw) {
    var s = raw?.trim().toLowerCase() ?? '';
    if (s.isEmpty) return null;
    if (s.startsWith('http://')) {
      s = s.substring(7);
    } else if (s.startsWith('https://')) {
      s = s.substring(8);
    }
    final slashIdx = s.indexOf('/');
    if (slashIdx >= 0) {
      s = s.substring(0, slashIdx);
    }
    final colonIdx = s.indexOf(':');
    if (colonIdx >= 0) {
      s = s.substring(0, colonIdx);
    }
    if (s.startsWith('*.')) {
      s = s.substring(1); // Convert *.example.com -> .example.com
    }
    if (s.isEmpty || s.length > 253 || RegExp(r'[\s\x00-\x1F\x7F"]').hasMatch(s)) {
      return null;
    }

    final hasLeadingDot = s.startsWith('.');
    final body = hasLeadingDot ? s.substring(1) : s;
    if (body.isEmpty || body.startsWith('.') || body.endsWith('.')) {
      return null;
    }
    final labels = body.split('.');
    if (!hasLeadingDot && labels.length < 2) {
      return null;
    }
    for (final label in labels) {
      if (!_dnsLabelRe.hasMatch(label)) {
        return null;
      }
    }
    // Reject IPv4 strings entered as domain names (e.g., 192.168.1.50).
    if (!RegExp(r'[a-z]').hasMatch(labels.last)) {
      return null;
    }
    return s;
  }

  static List<String> sanitizeDomainRules(Iterable<String> rawList) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in rawList) {
      final clean = normalizeDomainRule(raw);
      if (clean != null && seen.add(clean)) {
        out.add(clean);
        if (out.length >= maxSplitTunnelingRules) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  /// Validates IPv4 addresses or IPv4 CIDRs (e.g. `192.168.1.50`, `10.0.0.0/8`).
  static String? normalizeIpCidrRule(String? raw) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || trimmed.length > 22) return null;
    final parts = trimmed.split('/');
    if (parts.length > 2) return null;

    final ipParts = parts[0].split('.');
    if (ipParts.length != 4) return null;
    final octets = <int>[];
    for (final seg in ipParts) {
      if (seg.isEmpty || seg.length > 3 || !_digitsOnlyRe.hasMatch(seg)) {
        return null;
      }
      if (seg.length > 1 && seg.startsWith('0')) {
        return null;
      }
      final v = int.tryParse(seg);
      if (v == null || v < 0 || v > 255) return null;
      octets.add(v);
    }
    final cleanIp = octets.join('.');
    if (parts.length == 1) {
      return cleanIp;
    }

    final prefixStr = parts[1];
    if (prefixStr.isEmpty ||
        prefixStr.length > 2 ||
        !_digitsOnlyRe.hasMatch(prefixStr)) {
      return null;
    }
    final prefix = int.tryParse(prefixStr);
    if (prefix == null || prefix < 0 || prefix > 32) {
      return null;
    }
    return '$cleanIp/$prefix';
  }

  /// Formats validated IPv4/CIDR into `sing-box` CIDR form (`x.x.x.x` -> `x.x.x.x/32`).
  static String toSingBoxCidr(String validIpOrCidr) =>
      validIpOrCidr.contains('/') ? validIpOrCidr : '$validIpOrCidr/32';

  static List<String> sanitizeIpCidrRules(Iterable<String> rawList) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in rawList) {
      final clean = normalizeIpCidrRule(raw);
      if (clean != null && seen.add(clean)) {
        out.add(clean);
        if (out.length >= maxSplitTunnelingRules) break;
      }
    }
    return List<String>.unmodifiable(out);
  }
}
