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

/// Strict validation helpers for user-supplied anti-censorship CLI values.
abstract final class VpnOptionValidators {
  static final RegExp _fragmentRangeRe = RegExp(r'^\d{1,4}(-\d{1,4})?$');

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
}
