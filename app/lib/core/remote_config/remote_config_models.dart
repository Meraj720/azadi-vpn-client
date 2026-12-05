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

@immutable
class RemoteConfigPayload {
  const RemoteConfigPayload({
    this.schemaVersion = 1,
    this.configVersion = 0,
    this.updatedAt = '',
    this.ttlSeconds = 3600,
    this.mirrors = EndpointConstants.defaultRemoteConfigMirrors,
    this.officialLinks = const RemoteOfficialLinks(),
    this.featureFlags = const RemoteFeatureFlags(),
    this.vpnRouting = const RemoteVpnRouting(),
    this.appVersion = const RemoteAppVersionConfig(),
    this.announcements = const <RemoteAnnouncement>[],
    this.ads = const RemoteAdsConfig(),
  });

  final int schemaVersion;
  final int configVersion;
  final String updatedAt;
  final int ttlSeconds;
  final List<String> mirrors;
  final RemoteOfficialLinks officialLinks;
  final RemoteFeatureFlags featureFlags;
  final RemoteVpnRouting vpnRouting;
  final RemoteAppVersionConfig appVersion;
  final List<RemoteAnnouncement> announcements;
  final RemoteAdsConfig ads;

  DateTime? get updatedAtUtc => DateTime.tryParse(updatedAt)?.toUtc();

  /// Returns true if accepting `this` payload over [current] would roll back a
  /// monotonic [configVersion] or [updatedAtUtc] timestamp (anti-replay guard).
  bool isRollbackComparedTo(RemoteConfigPayload current) {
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

  static RemoteConfigPayload? tryParse(Map<String, Object?> map) {
    final schemaVersion = (map['schema_version'] as num?)?.toInt() ?? 0;
    if (schemaVersion != 1) {
      return null;
    }
    final rawConfigVersion = (map['config_version'] as num?)?.toInt() ?? 0;
    final configVersion = rawConfigVersion < 0 ? 0 : rawConfigVersion;

    final mirrors = <String>[];
    if (map['mirrors'] is List) {
      for (final item in map['mirrors'] as List<Object?>) {
        final m = item?.toString().trim() ?? '';
        if (isSafeHttpsUrl(m) && !mirrors.contains(m)) {
          mirrors.add(m);
        }
      }
    }

    final announcements = <RemoteAnnouncement>[];
    if (map['announcements'] is List) {
      for (final item in map['announcements'] as List<Object?>) {
        final ann = RemoteAnnouncement.fromJson(item);
        if (ann.id.isNotEmpty) {
          announcements.add(ann);
        }
      }
    }

    return RemoteConfigPayload(
      schemaVersion: schemaVersion,
      configVersion: configVersion,
      updatedAt: map['updated_at']?.toString() ?? '',
      ttlSeconds: ((map['ttl_seconds'] as num?)?.toInt() ?? 3600).clamp(60, 86400),
      mirrors: mirrors.isNotEmpty
          ? mirrors
          : EndpointConstants.defaultRemoteConfigMirrors,
      officialLinks: RemoteOfficialLinks.fromJson(map['official_links']),
      featureFlags: RemoteFeatureFlags.fromJson(map['feature_flags']),
      vpnRouting: RemoteVpnRouting.fromJson(map['vpn_routing']),
      appVersion: RemoteAppVersionConfig.fromJson(map['app_version']),
      announcements: announcements,
      ads: RemoteAdsConfig.fromJson(map['ads']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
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
