import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../constants/endpoint_constants.dart';
import '../vpn/singbox_config_builder.dart';

/// Strict URL sanitizer: rejects non-HTTPS schemes, empty hosts, or embedded
/// credentials so remote admin links/media can never inject scripts or local URIs.
bool isSafeHttpsUrl(String? raw) {
  if (raw == null) return false;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.scheme.toLowerCase() != 'https') {
    return false;
  }
  return uri.host.isNotEmpty && uri.userInfo.isEmpty;
}

/// Validates clean IP:port pairs distributed dynamically via `vpn_routing.clean_warp_endpoints`.
bool isValidEndpointHostPort(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.length > 128) return false;
  if (RegExp(r'\s').hasMatch(trimmed)) return false;
  final match = RegExp(r'^(\[([0-9a-fA-F:]+)\]|([0-9a-zA-Z.-]+)):(\d{1,5})$')
      .firstMatch(trimmed);
  if (match == null) return false;
  final port = int.tryParse(match.group(4) ?? '') ?? 0;
  if (port < 1 || port > 65535) return false;
  final ipv4 = match.group(3);
  if (ipv4 != null && RegExp(r'^\d+(\.\d+){3}$').hasMatch(ipv4)) {
    final parts = ipv4.split('.');
    return parts.every((p) {
      final n = int.tryParse(p) ?? -1;
      return n >= 0 && n <= 255;
    });
  }
  return true;
}

/// Compares dotted semantic version strings (e.g., `1.0.2` vs `1.1.0`).
/// Returns `< 0` if `a < b`, `0` if equal, `> 0` if `a > b`.
int compareSemanticVersions(String a, String b) {
  List<int> parse(String v) {
    final clean = v.trim().split('+').first.split('-').first;
    final parts = clean.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }

  final pa = parse(a);
  final pb = parse(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

@immutable
class BilingualText {
  const BilingualText({
    this.en = '',
    this.fa = '',
  });

  final String en;
  final String fa;

  bool get isEmpty => en.trim().isEmpty && fa.trim().isEmpty;

  String resolve(Locale locale) {
    if (locale.languageCode == 'fa') {
      return fa.trim().isNotEmpty ? fa.trim() : en.trim();
    }
    return en.trim().isNotEmpty ? en.trim() : fa.trim();
  }

  factory BilingualText.fromJson(Object? raw) {
    if (raw is! Map) return const BilingualText();
    return BilingualText(
      en: raw['en']?.toString() ?? '',
      fa: raw['fa']?.toString() ?? '',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{'en': en, 'fa': fa};
}

@immutable
class RemoteOfficialLinks {
  const RemoteOfficialLinks({
    this.website = EndpointConstants.baseUrl,
    this.privacyPolicy = EndpointConstants.privacyPolicyUrl,
    this.support = EndpointConstants.supportUrl,
    this.donate = EndpointConstants.donateUrl,
    this.telegram = '',
  });

  final String website;
  final String privacyPolicy;
  final String support;
  final String donate;
  final String telegram;

  factory RemoteOfficialLinks.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteOfficialLinks();
    String pickSafe(Object? candidate, String fallback) {
      final str = candidate?.toString().trim() ?? '';
      return isSafeHttpsUrl(str) ? str : fallback;
    }

    return RemoteOfficialLinks(
      website: pickSafe(raw['website'], EndpointConstants.baseUrl),
      privacyPolicy:
          pickSafe(raw['privacy_policy'], EndpointConstants.privacyPolicyUrl),
      support: pickSafe(raw['support'], EndpointConstants.supportUrl),
      donate: pickSafe(raw['donate'], EndpointConstants.donateUrl),
      telegram: pickSafe(raw['telegram'], ''),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'website': website,
        'privacy_policy': privacyPolicy,
        'support': support,
        'donate': donate,
        'telegram': telegram,
      };
}

@immutable
class RemoteFeatureFlags {
  const RemoteFeatureFlags({
    this.smartRouteEnabled = true,
    this.emergencyRescueEnabled = false,
    this.customConfigsEnabled = false,
  });

  final bool smartRouteEnabled;
  final bool emergencyRescueEnabled;
  final bool customConfigsEnabled;

  factory RemoteFeatureFlags.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteFeatureFlags();
    return RemoteFeatureFlags(
      smartRouteEnabled: raw['smart_route_enabled'] != false,
      emergencyRescueEnabled: raw['emergency_rescue_enabled'] == true,
      customConfigsEnabled: raw['custom_configs_enabled'] == true,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'smart_route_enabled': smartRouteEnabled,
        'emergency_rescue_enabled': emergencyRescueEnabled,
        'custom_configs_enabled': customConfigsEnabled,
      };
}

@immutable
class RemoteVpnRouting {
  const RemoteVpnRouting({
    this.enginePriority = EndpointConstants.defaultEnginePriority,
    this.cleanWarpEndpoints = const <String>[],
    this.globalNodes = const <EmergencyRescueNode>[],
    this.emergencyNodes = const <EmergencyRescueNode>[],
  });

  final List<String> enginePriority;
  final List<String> cleanWarpEndpoints;

  /// Dedicated Free Global (Anti-Sanction & AI) `VLESS + XTLS-Vision + Reality`
  /// nodes signed by the offline Ed25519 key (zero hardcoded servers/secrets).
  final List<EmergencyRescueNode> globalNodes;
  final List<EmergencyRescueNode> emergencyNodes;

  static const Set<String> _allowedEmergencyTypes = <String>{
    'vless',
    'trojan',
    'vmess',
    'shadowsocks',
    'hysteria2',
    'tuic',
    'socks',
    'http',
  };

  static List<EmergencyRescueNode> parseNodeList(
    Object? rawList, {
    Set<String> allowedTypes = _allowedEmergencyTypes,
    String idPrefix = 'node',
  }) {
    if (rawList is! List) return const <EmergencyRescueNode>[];
    final nodes = <EmergencyRescueNode>[];
    var idx = 0;
    for (final item in rawList) {
      if (item is! Map) continue;
      final map = Map<String, Object?>.from(item.cast<Object, Object?>());
      final parsed = EmergencyRescueNode.tryParse(
        map,
        fallbackId: '$idPrefix-${++idx}',
        allowedTypes: allowedTypes,
      );
      if (parsed != null) {
        nodes.add(parsed);
      }
    }
    return List<EmergencyRescueNode>.unmodifiable(nodes);
  }

  factory RemoteVpnRouting.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteVpnRouting();

    final parsedPriority = <String>[];
    if (raw['engine_priority'] is List) {
      for (final item in raw['engine_priority'] as List<Object?>) {
        final key = item?.toString().trim() ?? '';
        if (VpnCoreEngine.fromRemoteKey(key) != null &&
            !parsedPriority.contains(key)) {
          parsedPriority.add(key);
        }
      }
    }

    final cleanEndpoints = <String>[];
    if (raw['clean_warp_endpoints'] is List) {
      for (final item in raw['clean_warp_endpoints'] as List<Object?>) {
        final ep = item?.toString().trim() ?? '';
        if (isValidEndpointHostPort(ep) && !cleanEndpoints.contains(ep)) {
          cleanEndpoints.add(ep);
        }
      }
    }

    final globalNodes = parseNodeList(
      raw['global_nodes'],
      allowedTypes: const <String>{'vless'},
      idPrefix: 'global',
    );
    final emergencyNodes = parseNodeList(
      raw['emergency_nodes'],
      allowedTypes: _allowedEmergencyTypes,
      idPrefix: 'rescue',
    );

    return RemoteVpnRouting(
      enginePriority: parsedPriority.isNotEmpty
          ? parsedPriority
          : EndpointConstants.defaultEnginePriority,
      cleanWarpEndpoints: cleanEndpoints,
      globalNodes: globalNodes,
      emergencyNodes: emergencyNodes,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'engine_priority': enginePriority,
        'clean_warp_endpoints': cleanWarpEndpoints,
        'global_nodes': globalNodes
            .map(
              (e) => <String, Object?>{
                'id': e.id,
                if (e.countryCode != null) 'country': e.countryCode,
                ...e.outboundConfig,
              },
            )
            .toList(growable: false),
        'emergency_nodes': emergencyNodes
            .map((e) => <String, Object?>{'id': e.id, ...e.outboundConfig})
            .toList(growable: false),
      };
}

@immutable
class RemotePlatformVersionInfo {
  const RemotePlatformVersionInfo({
    this.latestVersion = '1.0.0',
    this.minRequiredVersion = '1.0.0',
    this.playStoreUrl = EndpointConstants.playStoreUrl,
    this.directDownloadUrl = EndpointConstants.androidDirectDownloadUrl,
    this.windowsDownloadUrl = EndpointConstants.windowsDownloadUrl,
    this.sha256 = '',
    this.requireAuthenticode = false,
    this.releaseNotes = const BilingualText(),
  });

  final String latestVersion;
  final String minRequiredVersion;
  final String playStoreUrl;
  final String directDownloadUrl;
  final String windowsDownloadUrl;
  final String sha256;
  final bool requireAuthenticode;
  final BilingualText releaseNotes;

  bool get hasValidSha256 => RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256);

  factory RemotePlatformVersionInfo.fromAndroidJson(Object? raw) {
    if (raw is! Map) return const RemotePlatformVersionInfo();
    final play = raw['play_store_url']?.toString().trim() ?? '';
    final direct = raw['direct_download_url']?.toString().trim() ?? '';
    return RemotePlatformVersionInfo(
      latestVersion: raw['latest_version']?.toString().trim() ?? '1.0.0',
      minRequiredVersion:
          raw['min_required_version']?.toString().trim() ?? '1.0.0',
      playStoreUrl:
          isSafeHttpsUrl(play) ? play : EndpointConstants.playStoreUrl,
      directDownloadUrl: isSafeHttpsUrl(direct)
          ? direct
          : EndpointConstants.androidDirectDownloadUrl,
      releaseNotes: BilingualText.fromJson(raw['release_notes']),
    );
  }

  factory RemotePlatformVersionInfo.fromWindowsJson(Object? raw) {
    if (raw is! Map) return const RemotePlatformVersionInfo();
    final dl = raw['download_url']?.toString().trim() ?? '';
    return RemotePlatformVersionInfo(
      latestVersion: raw['latest_version']?.toString().trim() ?? '1.0.0',
      minRequiredVersion:
          raw['min_required_version']?.toString().trim() ?? '1.0.0',
      windowsDownloadUrl:
          isSafeHttpsUrl(dl) ? dl : EndpointConstants.windowsDownloadUrl,
      sha256: (raw['sha256']?.toString().trim() ?? '').toLowerCase(),
      requireAuthenticode: raw['require_authenticode'] == true,
      releaseNotes: BilingualText.fromJson(raw['release_notes']),
    );
  }
}

@immutable
class RemoteAppVersionConfig {
  const RemoteAppVersionConfig({
    this.android = const RemotePlatformVersionInfo(),
    this.windows = const RemotePlatformVersionInfo(),
  });

  final RemotePlatformVersionInfo android;
  final RemotePlatformVersionInfo windows;

  factory RemoteAppVersionConfig.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteAppVersionConfig();
    return RemoteAppVersionConfig(
      android: RemotePlatformVersionInfo.fromAndroidJson(raw['android']),
      windows: RemotePlatformVersionInfo.fromWindowsJson(raw['windows']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'android': <String, Object?>{
          'latest_version': android.latestVersion,
          'min_required_version': android.minRequiredVersion,
          'play_store_url': android.playStoreUrl,
          'direct_download_url': android.directDownloadUrl,
          'release_notes': android.releaseNotes.toJson(),
        },
        'windows': <String, Object?>{
          'latest_version': windows.latestVersion,
          'min_required_version': windows.minRequiredVersion,
          'download_url': windows.windowsDownloadUrl,
          'sha256': windows.sha256,
          if (windows.requireAuthenticode) 'require_authenticode': true,
          'release_notes': windows.releaseNotes.toJson(),
        },
      };
}

enum AnnouncementSeverity { info, warning, critical }

enum AnnouncementDisplayMode { banner, modal }

@immutable
class RemoteAnnouncement {
  const RemoteAnnouncement({
    required this.id,
    this.enabled = false,
    this.platforms = const <String>['windows', 'android'],
    this.severity = AnnouncementSeverity.info,
    this.displayMode = AnnouncementDisplayMode.banner,
    this.persistent = false,
    this.minVersion = '',
    this.maxVersion = '',
    this.title = const BilingualText(),
    this.body = const BilingualText(),
    this.ctaLabel = const BilingualText(),
    this.ctaUrl = '',
  });

  final String id;
  final bool enabled;
  final List<String> platforms;
  final AnnouncementSeverity severity;
  final AnnouncementDisplayMode displayMode;
  final bool persistent;
  final String minVersion;
  final String maxVersion;
  final BilingualText title;
  final BilingualText body;
  final BilingualText ctaLabel;
  final String ctaUrl;

  bool appliesTo({required String platformKey, required String appVersion}) {
    if (!enabled || id.isEmpty || (title.isEmpty && body.isEmpty)) {
      return false;
    }
    if (platforms.isNotEmpty && !platforms.contains(platformKey)) {
      return false;
    }
    if (minVersion.isNotEmpty &&
        compareSemanticVersions(appVersion, minVersion) < 0) {
      return false;
    }
    if (maxVersion.isNotEmpty &&
        compareSemanticVersions(appVersion, maxVersion) > 0) {
      return false;
    }
    return true;
  }

  factory RemoteAnnouncement.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteAnnouncement(id: '');
    final rawSev = raw['severity']?.toString().toLowerCase() ?? 'info';
    final severity = switch (rawSev) {
      'warning' => AnnouncementSeverity.warning,
      'critical' => AnnouncementSeverity.critical,
      _ => AnnouncementSeverity.info,
    };
    final rawMode = raw['display_mode']?.toString().toLowerCase() ?? 'banner';
    final mode = rawMode == 'modal'
        ? AnnouncementDisplayMode.modal
        : AnnouncementDisplayMode.banner;
    final cta = raw['cta_url']?.toString().trim() ?? '';
    final platforms = raw['platforms'] is List
        ? (raw['platforms'] as List<Object?>)
            .map((e) => e?.toString().trim().toLowerCase() ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>['windows', 'android'];

    return RemoteAnnouncement(
      id: raw['id']?.toString().trim() ?? '',
      enabled: raw['enabled'] == true,
      platforms: platforms,
      severity: severity,
      displayMode: mode,
      persistent: raw['persistent'] == true,
      minVersion: raw['min_version']?.toString().trim() ?? '',
      maxVersion: raw['max_version']?.toString().trim() ?? '',
      title: BilingualText.fromJson(raw['title']),
      body: BilingualText.fromJson(raw['body']),
      ctaLabel: BilingualText.fromJson(raw['cta_label']),
      ctaUrl: isSafeHttpsUrl(cta) ? cta : '',
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'enabled': enabled,
        'platforms': platforms,
        'severity': severity.name,
        'display_mode': displayMode.name,
        'persistent': persistent,
        if (minVersion.isNotEmpty) 'min_version': minVersion,
        if (maxVersion.isNotEmpty) 'max_version': maxVersion,
        'title': title.toJson(),
        'body': body.toJson(),
        'cta_label': ctaLabel.toJson(),
        'cta_url': ctaUrl,
      };
}

/// Admin-controlled Image Popup slot (`ads.popup`). Disabled by default.
@immutable
class RemotePopupAd {
  const RemotePopupAd({
    this.enabled = false,
    this.campaignId = '',
    this.platforms = const <String>['windows', 'android'],
    this.imageUrl = '',
    this.title = const BilingualText(),
    this.body = const BilingualText(),
    this.ctaLabel = const BilingualText(),
    this.clickUrl = '',
    this.cooldownHours = 24,
    this.maxPerDay = 1,
  });

  final bool enabled;
  final String campaignId;
  final List<String> platforms;
  final String imageUrl;
  final BilingualText title;
  final BilingualText body;
  final BilingualText ctaLabel;
  final String clickUrl;
  final int cooldownHours;
  final int maxPerDay;

  bool isEligibleFor(String platformKey) {
    if (!enabled || campaignId.isEmpty || !isSafeHttpsUrl(imageUrl)) {
      return false;
    }
    if (platforms.isNotEmpty && !platforms.contains(platformKey)) {
      return false;
    }
    return true;
  }

  factory RemotePopupAd.fromJson(Object? raw) {
    if (raw is! Map) return const RemotePopupAd();
    final image = raw['image_url']?.toString().trim() ?? '';
    final click = raw['click_url']?.toString().trim() ?? '';
    final platforms = raw['platforms'] is List
        ? (raw['platforms'] as List<Object?>)
            .map((e) => e?.toString().trim().toLowerCase() ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>['windows', 'android'];
    return RemotePopupAd(
      enabled: raw['enabled'] == true,
      campaignId: raw['campaign_id']?.toString().trim() ?? '',
      platforms: platforms,
      imageUrl: isSafeHttpsUrl(image) ? image : '',
      title: BilingualText.fromJson(raw['title']),
      body: BilingualText.fromJson(raw['body']),
      ctaLabel: BilingualText.fromJson(raw['cta_label']),
      clickUrl: isSafeHttpsUrl(click) ? click : '',
      cooldownHours: ((raw['cooldown_hours'] as num?)?.toInt() ?? 24).clamp(1, 720),
      maxPerDay: ((raw['max_per_day'] as num?)?.toInt() ?? 1).clamp(1, 20),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'campaign_id': campaignId,
        'platforms': platforms,
        'image_url': imageUrl,
        'title': title.toJson(),
        'body': body.toJson(),
        'cta_label': ctaLabel.toJson(),
        'click_url': clickUrl,
        'cooldown_hours': cooldownHours,
        'max_per_day': maxPerDay,
      };
}

/// Admin-controlled Video Popup slot (`ads.video`). Disabled by default.
@immutable
class RemoteVideoAd {
  const RemoteVideoAd({
    this.enabled = false,
    this.campaignId = '',
    this.platforms = const <String>['windows', 'android'],
    this.videoUrl = '',
    this.posterUrl = '',
    this.skipAfterSeconds = 5,
    this.clickUrl = '',
    this.cooldownHours = 24,
    this.maxPerDay = 1,
  });

  final bool enabled;
  final String campaignId;
  final List<String> platforms;
  final String videoUrl;
  final String posterUrl;
  final int skipAfterSeconds;
  final String clickUrl;
  final int cooldownHours;
  final int maxPerDay;

  bool isEligibleFor(String platformKey) {
    if (!enabled || campaignId.isEmpty || !isSafeHttpsUrl(videoUrl)) {
      return false;
    }
    if (platforms.isNotEmpty && !platforms.contains(platformKey)) {
      return false;
    }
    return true;
  }

  factory RemoteVideoAd.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteVideoAd();
    final video = raw['video_url']?.toString().trim() ?? '';
    final poster = raw['poster_url']?.toString().trim() ?? '';
    final click = raw['click_url']?.toString().trim() ?? '';
    final platforms = raw['platforms'] is List
        ? (raw['platforms'] as List<Object?>)
            .map((e) => e?.toString().trim().toLowerCase() ?? '')
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : const <String>['windows', 'android'];
    return RemoteVideoAd(
      enabled: raw['enabled'] == true,
      campaignId: raw['campaign_id']?.toString().trim() ?? '',
      platforms: platforms,
      videoUrl: isSafeHttpsUrl(video) ? video : '',
      posterUrl: isSafeHttpsUrl(poster) ? poster : '',
      skipAfterSeconds:
          ((raw['skip_after_seconds'] as num?)?.toInt() ?? 5).clamp(3, 30),
      clickUrl: isSafeHttpsUrl(click) ? click : '',
      cooldownHours: ((raw['cooldown_hours'] as num?)?.toInt() ?? 24).clamp(1, 720),
      maxPerDay: ((raw['max_per_day'] as num?)?.toInt() ?? 1).clamp(1, 20),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'campaign_id': campaignId,
        'platforms': platforms,
        'video_url': videoUrl,
        'poster_url': posterUrl,
        'skip_after_seconds': skipAfterSeconds,
        'click_url': clickUrl,
        'cooldown_hours': cooldownHours,
        'max_per_day': maxPerDay,
      };
}

/// Strictly two popup ad formats ONLY (`popup` Image Modal & `video` Video Modal).
/// No fixed/inline banner slot exists per Stage 1 UI/UX rules (`AGENTS.md` §3).
@immutable
class RemoteAdsConfig {
  const RemoteAdsConfig({
    this.popup = const RemotePopupAd(),
    this.video = const RemoteVideoAd(),
  });

  final RemotePopupAd popup;
  final RemoteVideoAd video;

  factory RemoteAdsConfig.fromJson(Object? raw) {
    if (raw is! Map) return const RemoteAdsConfig();
    return RemoteAdsConfig(
      popup: RemotePopupAd.fromJson(raw['popup']),
      video: RemoteVideoAd.fromJson(raw['video']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'popup': popup.toJson(),
        'video': video.toJson(),
      };
}

/// Strict TLS fragmentation configuration used by `warp_profile` and
/// `vless_xhttp_cdn` fallback transport (`docs/08` §3–§5).
@immutable
class TlsFragmentSpec {
  const TlsFragmentSpec({
    this.enabled = true,
    this.length = '10-30',
    this.intervalMs = '10-20',
  });

  final bool enabled;
  final String length;
  final String intervalMs;

  static final RegExp _rangePattern = RegExp(r'^\d{1,4}-\d{1,4}$');

  factory TlsFragmentSpec.fromJson(
    Object? raw, {
    String defaultLength = '10-30',
    String defaultIntervalMs = '10-20',
  }) {
    if (raw is! Map) {
      return TlsFragmentSpec(
        enabled: true,
        length: defaultLength,
        intervalMs: defaultIntervalMs,
      );
    }
    final rawLen = raw['length']?.toString().trim() ?? '';
    final rawInt = raw['interval_ms']?.toString().trim() ?? '';
    return TlsFragmentSpec(
      enabled: raw['enabled'] != false,
      length: _rangePattern.hasMatch(rawLen) ? rawLen : defaultLength,
      intervalMs: _rangePattern.hasMatch(rawInt) ? rawInt : defaultIntervalMs,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'length': length,
        'interval_ms': intervalMs,
      };
}

/// Remote-tunable `Aether v2.4.0+` WARP parameters (`docs/08` §3).
@immutable
class WarpProfileConfig {
  static const String defaultMasqueSniList =
      'android.chat.openai.com,openai.com,chatgpt.com,grok.com,nodejs.org,hubspot.com';
  static const String defaultPreferredTransport = 'quic';

  /// Normalizes remote `preferred_transport` (`"quic"` | `"h2"`), defaulting
  /// missing/unknown values to `"quic"` for backward compatibility with v2
  /// configs that omit the field (such as `rev=2026121604`).
  static String normalizePreferredTransport(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return normalized == 'h2' ? 'h2' : defaultPreferredTransport;
  }

  static final RegExp _sniHostPattern = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9_-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9_-]{0,61}[A-Za-z0-9])?)*$',
  );

  /// Normalizes a single hostname or comma-separated hostname list into a
  /// deduplicated CSV string, returning `null` if empty or invalid.
  static String? normalizeMasqueSniList(String? raw, {int maxLength = 512}) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.length > maxLength ||
        RegExp(r'[\r\n\x00-\x1f]').hasMatch(trimmed)) {
      return null;
    }
    final cleaned = <String>[];
    for (final segment in trimmed.split(',')) {
      final token = segment.trim();
      if (token.isEmpty ||
          token.length > 253 ||
          RegExp(r'\s').hasMatch(token) ||
          !_sniHostPattern.hasMatch(token)) {
        return null;
      }
      if (!cleaned.contains(token)) {
        cleaned.add(token);
      }
    }
    if (cleaned.isEmpty) return null;
    final joined = cleaned.join(',');
    return joined.length <= maxLength ? joined : null;
  }

  const WarpProfileConfig({
    this.engine = 'aether',
    this.minVersion = '2.4.0',
    this.masqueSni = defaultMasqueSniList,
    this.preferredTransport = defaultPreferredTransport,
    this.enableQuicV2Opener = true,
    this.enableH2Fallback = true,
    this.enableNoize = true,
    this.fragment = const TlsFragmentSpec(),
    this.mtu = 1280,
    this.quickReconnect = true,
    this.gool = false,
  });

  final String engine;
  final String minVersion;
  final String masqueSni;
  final String preferredTransport;
  final bool enableQuicV2Opener;
  final bool enableH2Fallback;
  final bool enableNoize;
  final TlsFragmentSpec fragment;
  final int mtu;
  final bool quickReconnect;
  final bool gool;

  static WarpProfileConfig? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final engine = (raw['engine']?.toString().trim() ?? '').toLowerCase();
    if (engine != 'aether') return null;
    if (raw['gool'] == true) return null; // --gool is explicitly prohibited.

    final minVersion = raw['min_version']?.toString().trim() ?? '2.4.0';
    final masqueSni = normalizeMasqueSniList(raw['masque_sni']?.toString());
    if (masqueSni == null) {
      return null;
    }

    final rawMtu = (raw['mtu'] as num?)?.toInt() ?? 1280;
    if (rawMtu < 1200 || rawMtu > 1500) return null;

    return WarpProfileConfig(
      engine: 'aether',
      minVersion: minVersion.isEmpty ? '2.4.0' : minVersion,
      masqueSni: masqueSni,
      preferredTransport: normalizePreferredTransport(
        raw['preferred_transport']?.toString(),
      ),
      enableQuicV2Opener: raw['enable_quic_v2_opener'] != false,
      enableH2Fallback: raw['enable_h2_fallback'] != false,
      enableNoize: raw['enable_noize'] != false,
      fragment: TlsFragmentSpec.fromJson(raw['fragment']),
      mtu: rawMtu,
      quickReconnect: raw['quick_reconnect'] != false,
      gool: false,
    );
  }

  WarpProfileConfig copyWith({
    String? masqueSni,
    String? preferredTransport,
  }) =>
      WarpProfileConfig(
        engine: engine,
        minVersion: minVersion,
        masqueSni: masqueSni ?? this.masqueSni,
        preferredTransport: preferredTransport != null
            ? normalizePreferredTransport(preferredTransport)
            : this.preferredTransport,
        enableQuicV2Opener: enableQuicV2Opener,
        enableH2Fallback: enableH2Fallback,
        enableNoize: enableNoize,
        fragment: fragment,
        mtu: mtu,
        quickReconnect: quickReconnect,
        gool: gool,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'engine': engine,
        'min_version': minVersion,
        'masque_sni': masqueSni,
        'preferred_transport': preferredTransport,
        'enable_quic_v2_opener': enableQuicV2Opener,
        'enable_h2_fallback': enableH2Fallback,
        'enable_noize': enableNoize,
        'fragment': fragment.toJson(),
        'mtu': mtu,
        'quick_reconnect': quickReconnect,
        'gool': false,
      };
}

/// Partitioned Global transport node inside v2 `global_subset` (`docs/08` §4–§5).
@immutable
class GlobalSubsetNode {
  const GlobalSubsetNode({
    required this.id,
    required this.tier,
    required this.transport,
    required this.weight,
    required this.host,
    required this.port,
    required this.uuid,
    this.flow = 'xtls-rprx-vision',
    this.sni = '',
    this.publicKey = '',
    this.shortId = '',
    this.utls = 'chrome',
    this.path = '',
    this.ech = true,
    this.fragment,
    this.countryCode,
  });

  final String id;
  final String tier;
  final String transport;
  final int weight;
  final String host;
  final int port;
  final String uuid;
  final String flow;
  final String sni;
  final String publicKey;
  final String shortId;
  final String utls;
  final String path;
  final bool ech;
  final TlsFragmentSpec? fragment;
  final String? countryCode;

  bool get isReality => transport == 'vless_reality';
  bool get isCdnFallback => transport == 'vless_xhttp_cdn';
  bool get isActive => weight > 0;

  EmergencyRescueNode? toEmergencyRescueNode() {
    if (isReality) {
      final outbound = EmergencyRescueNode.buildVlessRealityOutbound(
        server: host,
        serverPort: port,
        uuid: uuid,
        sni: sni,
        publicKey: publicKey,
        shortId: shortId,
        flow: flow,
        fingerprint: utls,
      );
      return EmergencyRescueNode(
        id: id,
        outboundConfig: outbound,
        countryCode: countryCode,
        weight: weight,
      );
    }
    if (isCdnFallback) {
      final frag = fragment;
      final outbound = EmergencyRescueNode.buildVlessCdnOutbound(
        server: host,
        serverPort: port,
        uuid: uuid,
        path: path,
        sni: sni.isNotEmpty ? sni : host,
        hostHeader: sni.isNotEmpty ? sni : host,
        echEnabled: ech,
        fragmentEnabled: frag?.enabled ?? true,
        fragmentIntervalMs: frag?.intervalMs ?? '10-25',
        fingerprint: utls,
      );
      return EmergencyRescueNode(
        id: id,
        outboundConfig: outbound,
        countryCode: countryCode,
        weight: weight,
      );
    }
    return null;
  }

  static GlobalSubsetNode? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final tier = (raw['tier']?.toString().trim() ?? 'free').toLowerCase();
    final transport = (raw['transport']?.toString().trim() ?? '').toLowerCase();
    final weight = (raw['weight'] as num?)?.toInt() ?? -1;
    final host = raw['host']?.toString().trim() ?? '';
    final port = (raw['port'] as num?)?.toInt() ?? 0;
    final uuid = raw['uuid']?.toString().trim() ?? '';

    if (id.isEmpty ||
        (tier != 'free' && tier != 'pro') ||
        (transport != 'vless_reality' && transport != 'vless_xhttp_cdn') ||
        weight < 0 ||
        weight > 100 ||
        host.isEmpty ||
        host.length > 255 ||
        RegExp(r'[\s\x00-\x1f]').hasMatch(host) ||
        port < 1 ||
        port > 65535 ||
        uuid.isEmpty ||
        uuid.length > 128 ||
        RegExp(r'[\s\x00-\x1f]').hasMatch(uuid)) {
      return null;
    }

    final rawCountry =
        (raw['country'] ?? raw['country_code'])?.toString().trim().toUpperCase();
    final countryCode =
        (rawCountry != null && RegExp(r'^[A-Z]{2}$').hasMatch(rawCountry))
            ? rawCountry
            : null;

    if (transport == 'vless_reality') {
      final sni = raw['sni']?.toString().trim() ?? '';
      final publicKey = raw['public_key']?.toString().trim() ?? '';
      final shortId = raw['short_id']?.toString().trim() ?? '';
      final rawFlow = raw['flow']?.toString().trim() ?? 'xtls-rprx-vision';
      final flow =
          (rawFlow == 'xtls-rprx-vision' || rawFlow.isEmpty)
              ? rawFlow
              : 'xtls-rprx-vision';
      final rawUtls =
          (raw['utls']?.toString().trim().toLowerCase() ?? 'chrome');
      final utls = EmergencyRescueNode.allowedFingerprints.contains(rawUtls)
          ? rawUtls
          : 'chrome';

      if (sni.isEmpty ||
          sni.length > 255 ||
          RegExp(r'[\s\x00-\x1f]').hasMatch(sni) ||
          !RegExp(r'^[A-Za-z0-9_-]{32,64}=*$').hasMatch(publicKey) ||
          (shortId.isNotEmpty &&
              !RegExp(r'^[0-9a-fA-F]{1,16}$').hasMatch(shortId))) {
        return null;
      }

      return GlobalSubsetNode(
        id: id,
        tier: tier,
        transport: transport,
        weight: weight,
        host: host,
        port: port,
        uuid: uuid,
        flow: flow,
        sni: sni,
        publicKey: publicKey,
        shortId: shortId,
        utls: utls,
        countryCode: countryCode,
      );
    }

    // vless_xhttp_cdn
    final path = raw['path']?.toString().trim() ?? '';
    if (path.isEmpty ||
        !path.startsWith('/') ||
        RegExp(r'[\s\x00-\x1f]').hasMatch(path)) {
      return null;
    }
    final ech = raw['ech'] != false;
    final fragment = TlsFragmentSpec.fromJson(
      raw['fragment'],
      defaultLength: '15-40',
      defaultIntervalMs: '10-25',
    );

    final rawSni = (raw['sni'] ?? raw['server_name'])?.toString().trim() ?? '';
    final rawUtls =
        (raw['utls']?.toString().trim().toLowerCase() ?? 'chrome');
    final utls = EmergencyRescueNode.allowedFingerprints.contains(rawUtls)
        ? rawUtls
        : 'chrome';
    return GlobalSubsetNode(
      id: id,
      tier: tier,
      transport: transport,
      weight: weight,
      host: host,
      port: port,
      uuid: uuid,
      sni: rawSni,
      utls: utls,
      path: path,
      ech: ech,
      fragment: fragment,
      countryCode: countryCode,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'tier': tier,
        'transport': transport,
        'weight': weight,
        'host': host,
        'port': port,
        'uuid': uuid,
        if (countryCode != null) 'country': countryCode,
        if (isReality) ...<String, Object?>{
          'flow': flow,
          'sni': sni,
          'public_key': publicKey,
          'short_id': shortId,
          'utls': utls,
        },
        if (isCdnFallback) ...<String, Object?>{
          'path': path,
          'ech': ech,
          if (fragment != null) 'fragment': fragment!.toJson(),
        },
      };
}

@immutable
class RemoteConfigPayload {
  const RemoteConfigPayload({
    this.schemaVersion = 1,
    this.configVersion = 0,
    this.revision = 0,
    this.updatedAt = '',
    this.issuedAt = '',
    this.expiresAt = '',
    this.ttlSeconds = 3600,
    this.mirrors = EndpointConstants.defaultRemoteConfigMirrors,
    this.v2Mirrors = EndpointConstants.v2DefaultMirrorUrls,
    this.smartConnectPriority = const <String>[
      'warp',
      'global_reality',
      'global_cdn',
    ],
    this.warpProfile = const WarpProfileConfig(),
    this.globalSubset = const <GlobalSubsetNode>[],
    this.signature = '',
    this.officialLinks = const RemoteOfficialLinks(),
    this.featureFlags = const RemoteFeatureFlags(),
    this.vpnRouting = const RemoteVpnRouting(),
    this.appVersion = const RemoteAppVersionConfig(),
    this.announcements = const <RemoteAnnouncement>[],
    this.ads = const RemoteAdsConfig(),
  });

  final int schemaVersion;
  final int configVersion;
  final int revision;
  final String updatedAt;
  final String issuedAt;
  final String expiresAt;
  final int ttlSeconds;
  final List<String> mirrors;
  final List<String> v2Mirrors;
  final List<String> smartConnectPriority;
  final WarpProfileConfig warpProfile;
  final List<GlobalSubsetNode> globalSubset;
  final String signature;
  final RemoteOfficialLinks officialLinks;
  final RemoteFeatureFlags featureFlags;
  final RemoteVpnRouting vpnRouting;
  final RemoteAppVersionConfig appVersion;
  final List<RemoteAnnouncement> announcements;
  final RemoteAdsConfig ads;

  bool get isV2 => schemaVersion == 2;

  /// Returns `true` when at least one active (`weight > 0`) Global Reality or
  /// CDN candidate exists in v2 `global_subset`, legacy `global_nodes`, or
  /// signed VLESS `emergency_nodes`.
  bool get hasActiveGlobalNodes =>
      globalSubset.any((n) => n.isActive) ||
      vpnRouting.globalNodes.any((n) => n.weight > 0) ||
      vpnRouting.emergencyNodes
          .any((n) => (n.isVlessReality || n.isVlessCdn) && n.weight > 0);

  /// Returns `true` when at least one active (`weight > 0`) `vless_reality`
  /// node exists in v2 `global_subset`, legacy `global_nodes`, or VLESS
  /// `emergency_nodes`.
  bool get hasActiveGlobalRealityNodes =>
      globalSubset.any((n) => n.isActive && n.isReality) ||
      vpnRouting.globalNodes.any((n) => n.isVlessReality && n.weight > 0) ||
      vpnRouting.emergencyNodes.any((n) => n.isVlessReality && n.weight > 0);

  /// Returns `true` when at least one active (`weight > 0`) `vless_xhttp_cdn`
  /// node exists in v2 `global_subset`, legacy `global_nodes`, or VLESS
  /// `emergency_nodes`.
  bool get hasActiveGlobalCdnNodes =>
      globalSubset.any((n) => n.isActive && n.isCdnFallback) ||
      vpnRouting.globalNodes.any((n) => n.isVlessCdn && n.weight > 0) ||
      vpnRouting.emergencyNodes.any((n) => n.isVlessCdn && n.weight > 0);

  /// Returns `true` when active Global candidates consist solely of CDN nodes
  /// (`vless_xhttp_cdn`) with no active Reality nodes.
  bool get isGlobalCdnOnly =>
      !hasActiveGlobalRealityNodes && hasActiveGlobalCdnNodes;

  int get activeGlobalSubsetCount =>
      globalSubset.where((n) => n.isActive).length;

  DateTime? get updatedAtUtc => DateTime.tryParse(updatedAt)?.toUtc();
  DateTime? get issuedAtUtc => DateTime.tryParse(issuedAt)?.toUtc();
  DateTime? get expiresAtUtc => DateTime.tryParse(expiresAt)?.toUtc();

  bool isExpiredAt(
    DateTime nowUtc, {
    Duration grace = EndpointConstants.v2RemoteExpiryGrace,
  }) {
    if (!isV2) return false;
    final exp = expiresAtUtc;
    if (exp == null) return true;
    return nowUtc.toUtc().isAfter(exp.add(grace));
  }

  bool isRollbackComparedToRevision(int storedRevision) {
    if (storedRevision <= 0) return false;
    if (!isV2) return true; // Never allow v1 downgrade once v2 revision exists.
    return revision < storedRevision;
  }

  /// Returns true if accepting `this` payload over [current] would roll back a
  /// monotonic [revision] (v2), [configVersion] (v1), or timestamp.
  bool isRollbackComparedTo(RemoteConfigPayload current) {
    if (current.isV2 || current.revision > 0) {
      if (!isV2) return true; // Block v2 -> v1 downgrade attacks.
      return revision < current.revision;
    }

    if (isV2 && !current.isV2) {
      return false; // Upgrading from v1 -> v2 is forward progress.
    }

    if (current.configVersion > 0) {
      if (configVersion < current.configVersion) {
        return true;
      }
      if (configVersion > current.configVersion) {
        return false;
      }
    } else if (configVersion > 0) {
      return false;
    }

    final incomingTs = updatedAtUtc;
    final currentTs = current.updatedAtUtc;
    if (incomingTs != null &&
        currentTs != null &&
        incomingTs.isBefore(currentTs)) {
      return true;
    }
    return false;
  }

  factory RemoteConfigPayload.defaults() => const RemoteConfigPayload();

  static const Set<String> _allowedSmartConnectKeys = <String>{
    'warp',
    'global_reality',
    'global_cdn',
  };

  static RemoteConfigPayload? tryParse(Map<String, Object?> map) {
    return tryParseWithReason(map).payload;
  }

  /// Parses v1/v2 payload and returns a Zero-PII diagnostic [failureReason]
  /// whenever schema validation rejects the envelope.
  static ({RemoteConfigPayload? payload, String? failureReason})
      tryParseWithReason(Map<String, Object?> map) {
    final schemaVersion = (map['schema_version'] as num?)?.toInt() ?? 0;
    if (schemaVersion == 2) {
      return _tryParseV2WithReason(map);
    }
    if (schemaVersion != 1) {
      return (
        payload: null,
        failureReason: 'unsupported_schema_version($schemaVersion)',
      );
    }
    final rawConfigVersion = (map['config_version'] as num?)?.toInt() ?? 0;
    final configVersion = rawConfigVersion < 0 ? 0 : rawConfigVersion;

    final mirrors = _parseHttpsList(map['mirrors']);
    final announcements = _parseAnnouncements(map['announcements']);

    return (
      payload: RemoteConfigPayload(
        schemaVersion: schemaVersion,
        configVersion: configVersion,
        updatedAt: map['updated_at']?.toString() ?? '',
        ttlSeconds:
            ((map['ttl_seconds'] as num?)?.toInt() ?? 3600).clamp(60, 86400),
        mirrors: mirrors.isNotEmpty
            ? mirrors
            : EndpointConstants.defaultRemoteConfigMirrors,
        officialLinks: RemoteOfficialLinks.fromJson(map['official_links']),
        featureFlags: RemoteFeatureFlags.fromJson(map['feature_flags']),
        vpnRouting: RemoteVpnRouting.fromJson(map['vpn_routing']),
        appVersion: RemoteAppVersionConfig.fromJson(map['app_version']),
        announcements: announcements,
        ads: RemoteAdsConfig.fromJson(map['ads']),
      ),
      failureReason: null,
    );
  }

  static ({RemoteConfigPayload? payload, String? failureReason})
      _tryParseV2WithReason(Map<String, Object?> map) {
    final revision = (map['revision'] as num?)?.toInt() ?? 0;
    if (revision <= 0) {
      return (payload: null, failureReason: 'invalid_revision($revision)');
    }

    final issuedAtRaw = map['issued_at']?.toString().trim() ?? '';
    final expiresAtRaw = map['expires_at']?.toString().trim() ?? '';
    final issuedAtUtc = DateTime.tryParse(issuedAtRaw)?.toUtc();
    final expiresAtUtc = DateTime.tryParse(expiresAtRaw)?.toUtc();
    if (issuedAtUtc == null ||
        expiresAtUtc == null ||
        !expiresAtUtc.isAfter(issuedAtUtc)) {
      return (payload: null, failureReason: 'invalid_issued_or_expires_at');
    }

    final rawPriority = map['smart_connect_priority'];
    if (rawPriority is! List || rawPriority.isEmpty) {
      return (payload: null, failureReason: 'missing_smart_connect_priority');
    }
    final smartPriority = <String>[];
    for (final item in rawPriority) {
      final key = item?.toString().trim() ?? '';
      if (!_allowedSmartConnectKeys.contains(key) ||
          smartPriority.contains(key)) {
        return (
          payload: null,
          failureReason: 'invalid_smart_connect_priority_entry',
        );
      }
      smartPriority.add(key);
    }

    final warpProfile = WarpProfileConfig.tryParse(map['warp_profile']);
    if (warpProfile == null) {
      return (payload: null, failureReason: 'invalid_warp_profile');
    }

    final rawSubset = map['global_subset'];
    if (rawSubset is! List) {
      return (payload: null, failureReason: 'missing_global_subset_list');
    }
    final subset = <GlobalSubsetNode>[];
    var realityCount = 0;
    var cdnCount = 0;
    for (var i = 0; i < rawSubset.length; i++) {
      final parsed = GlobalSubsetNode.tryParse(rawSubset[i]);
      if (parsed == null) {
        return (
          payload: null,
          failureReason: 'invalid_global_subset_node(index=$i)',
        );
      }
      if (parsed.isReality) {
        realityCount++;
      } else if (parsed.isCdnFallback) {
        cdnCount++;
      }
      subset.add(parsed);
    }
    if (realityCount > 3 || cdnCount > 1) {
      return (
        payload: null,
        failureReason:
            'global_subset_cap_exceeded(reality=$realityCount,cdn=$cdnCount)',
      );
    }

    final signature = map['signature']?.toString().trim() ?? '';
    if (signature.isEmpty) {
      return (payload: null, failureReason: 'missing_signature');
    }
    try {
      final sigBytes = base64Decode(signature);
      if (sigBytes.length != 64) {
        return (
          payload: null,
          failureReason: 'invalid_signature_length(${sigBytes.length})',
        );
      }
    } on Object {
      return (payload: null, failureReason: 'invalid_signature_base64');
    }

    final v2Mirrors = _parseHttpsList(map['v2_mirrors']);
    final v1Mirrors = _parseHttpsList(map['mirrors']);
    final announcements = _parseAnnouncements(map['announcements']);
    final baseRouting = RemoteVpnRouting.fromJson(map['vpn_routing']);

    final derivedRealityNodes = subset
        .where((n) => n.isActive && n.isReality)
        .map((n) => n.toEmergencyRescueNode())
        .whereType<EmergencyRescueNode>()
        .toList(growable: false);
    final derivedCdnNodes = subset
        .where((n) => n.isActive && n.isCdnFallback)
        .map((n) => n.toEmergencyRescueNode())
        .whereType<EmergencyRescueNode>()
        .toList(growable: false);
    final derivedGlobalNodes = baseRouting.globalNodes.isNotEmpty
        ? baseRouting.globalNodes
        : (derivedRealityNodes.isNotEmpty
            ? derivedRealityNodes
            : derivedCdnNodes);

    final effectiveRouting = RemoteVpnRouting(
      enginePriority: baseRouting.enginePriority,
      cleanWarpEndpoints: baseRouting.cleanWarpEndpoints,
      globalNodes: derivedGlobalNodes,
      emergencyNodes: baseRouting.emergencyNodes,
    );

    return (
      payload: RemoteConfigPayload(
        schemaVersion: 2,
        configVersion: revision,
        revision: revision,
        updatedAt: issuedAtRaw,
        issuedAt: issuedAtRaw,
        expiresAt: expiresAtRaw,
        ttlSeconds:
            ((map['ttl_seconds'] as num?)?.toInt() ?? 3600).clamp(60, 86400),
        mirrors: v1Mirrors.isNotEmpty
            ? v1Mirrors
            : EndpointConstants.defaultRemoteConfigMirrors,
        v2Mirrors: v2Mirrors,
        smartConnectPriority: List<String>.unmodifiable(smartPriority),
        warpProfile: warpProfile,
        globalSubset: List<GlobalSubsetNode>.unmodifiable(subset),
        signature: signature,
        officialLinks: RemoteOfficialLinks.fromJson(map['official_links']),
        featureFlags: RemoteFeatureFlags.fromJson(map['feature_flags']),
        vpnRouting: effectiveRouting,
        appVersion: RemoteAppVersionConfig.fromJson(map['app_version']),
        announcements: announcements,
        ads: RemoteAdsConfig.fromJson(map['ads']),
      ),
      failureReason: null,
    );
  }

  static List<String> _parseHttpsList(Object? rawList) {
    final result = <String>[];
    if (rawList is List) {
      for (final item in rawList) {
        final m = item?.toString().trim() ?? '';
        if (isSafeHttpsUrl(m) && !result.contains(m)) {
          result.add(m);
        }
      }
    }
    return result;
  }

  static List<RemoteAnnouncement> _parseAnnouncements(Object? rawList) {
    final result = <RemoteAnnouncement>[];
    if (rawList is List) {
      for (final item in rawList) {
        final ann = RemoteAnnouncement.fromJson(item);
        if (ann.id.isNotEmpty) {
          result.add(ann);
        }
      }
    }
    return result;
  }

  Map<String, Object?> toJson() {
    if (isV2) {
      return <String, Object?>{
        'schema_version': 2,
        'revision': revision,
        'issued_at': issuedAt,
        'expires_at': expiresAt,
        'smart_connect_priority': smartConnectPriority,
        'warp_profile': warpProfile.toJson(),
        'global_subset':
            globalSubset.map((n) => n.toJson()).toList(growable: false),
        if (v2Mirrors.isNotEmpty) 'v2_mirrors': v2Mirrors,
        'ttl_seconds': ttlSeconds,
        'official_links': officialLinks.toJson(),
        'feature_flags': featureFlags.toJson(),
        'app_version': appVersion.toJson(),
        'announcements':
            announcements.map((a) => a.toJson()).toList(growable: false),
        'ads': ads.toJson(),
        'signature': signature,
      };
    }

    return <String, Object?>{
      'schema_version': schemaVersion,
      if (configVersion > 0) 'config_version': configVersion,
      'updated_at': updatedAt,
      'ttl_seconds': ttlSeconds,
      'mirrors': mirrors,
      'official_links': officialLinks.toJson(),
      'feature_flags': featureFlags.toJson(),
      'vpn_routing': vpnRouting.toJson(),
      'app_version': appVersion.toJson(),
      'announcements':
          announcements.map((a) => a.toJson()).toList(growable: false),
      'ads': ads.toJson(),
    };
  }
}
