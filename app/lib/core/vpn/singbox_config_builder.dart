import 'dart:convert';

import 'vpn_routing_options.dart';

/// Stage 1 automatic engines in priority order (`docs/04` §2).
enum VpnCoreEngine {
  aetherMasque(
    remoteKey: 'aether_masque',
    displayName: 'Aether MASQUE',
    requiresApi29: true,
    defaultMtu: 1280,
  ),
  aetherWireGuard(
    remoteKey: 'aether_wg',
    displayName: 'Aether WireGuard',
    requiresApi29: true,
    defaultMtu: 1380,
  ),
  globalReality(
    remoteKey: 'global_reality',
    displayName: 'VLESS + Reality',
    requiresApi29: false,
    defaultMtu: 1400,
  ),
  emergencyNodes(
    remoteKey: 'emergency_nodes',
    displayName: 'Emergency Rescue',
    requiresApi29: false,
    defaultMtu: 1400,
  );

  const VpnCoreEngine({
    required this.remoteKey,
    required this.displayName,
    required this.requiresApi29,
    required this.defaultMtu,
  });

  final String remoteKey;
  final String displayName;
  final bool requiresApi29;
  final int defaultMtu;

  static VpnCoreEngine? fromRemoteKey(String key) {
    for (final value in VpnCoreEngine.values) {
      if (value.remoteKey == key) {
        return value;
      }
    }
    return null;
  }
}

/// Sanitized `sing-box` direct outbound node (`VLESS + XTLS-Vision + Reality`
/// for Global mode, or signed Emergency Rescue node), delivered via signed
/// Remote Config or local git-ignored test override (never hardcoded secrets).
class EmergencyRescueNode {
  const EmergencyRescueNode({
    required this.id,
    required this.outboundConfig,
    this.countryCode,
    this.weight = 100,
  });

  final String id;
  final Map<String, Object?> outboundConfig;
  final String? countryCode;
  final int weight;

  bool get isVlessReality {
    if ((outboundConfig['type']?.toString() ?? '').toLowerCase() != 'vless') {
      return false;
    }
    final tls = outboundConfig['tls'];
    if (tls is! Map) return false;
    final reality = tls['reality'];
    return reality is Map &&
        reality['enabled'] == true &&
        (reality['public_key']?.toString().trim().isNotEmpty ?? false);
  }

  bool get isVlessCdn {
    if ((outboundConfig['type']?.toString() ?? '').toLowerCase() != 'vless') {
      return false;
    }
    final tls = outboundConfig['tls'];
    final transport = outboundConfig['transport'];
    if (tls is! Map || tls['enabled'] != true || transport is! Map) {
      return false;
    }
    final tType = (transport['type']?.toString() ?? '').toLowerCase();
    return tType == 'ws' || tType == 'httpupgrade';
  }

  /// Returns `true` for TCP-based proxy protocols (`vless`, `vmess`, `trojan`,
  /// `shadowsocks`, `http`) where rejecting QUIC / UDP-443 forces apps like
  /// Instagram and YouTube onto fast HTTP/2-over-TCP instead of TCP-over-TCP
  /// QUIC stalls.
  bool get isTcpBasedTunnel {
    final type = (outboundConfig['type']?.toString() ?? '').trim().toLowerCase();
    return type == 'vless' ||
        type == 'vmess' ||
        type == 'trojan' ||
        type == 'shadowsocks' ||
        type == 'http';
  }

  String get serverHost => outboundConfig['server']?.toString().trim() ?? '';
  int get serverPort => (outboundConfig['server_port'] as num?)?.toInt() ?? 443;
  String get tlsServerName {
    final tls = outboundConfig['tls'];
    if (tls is Map) {
      final sni = tls['server_name']?.toString().trim();
      if (sni != null && sni.isNotEmpty) return sni;
    }
    return serverHost;
  }

  String get transportLabel => isVlessCdn
      ? 'VLESS + CDN'
      : (isVlessReality ? 'VLESS + Reality' : 'Emergency Rescue');

  Map<String, Object?> toSingBoxOutbound({String tag = 'proxy'}) {
    final copy = Map<String, Object?>.from(outboundConfig);
    copy['tag'] = tag;
    return copy;
  }

  static const Set<String> allowedFingerprints = <String>{
    'chrome',
    'firefox',
    'safari',
    'ios',
    'android',
    'edge',
    'random',
    'randomized',
  };

  /// Parses either:
  /// 1) Structured Global `VLESS + Reality` JSON:
  ///    `{ "server": ..., "server_port": 443, "uuid": ..., "flow": "xtls-rprx-vision", "sni": ..., "public_key": ..., "short_id": ..., "fingerprint": "chrome" }`
  /// 2) Full `sing-box` outbound map (`type`, `server`, `server_port`, nested `tls`, etc.).
  static EmergencyRescueNode? tryParse(
    Map<String, Object?> raw, {
    required String fallbackId,
    required Set<String> allowedTypes,
  }) {
    final rawType = (raw['type']?.toString().trim() ?? 'vless').toLowerCase();
    final server = raw['server']?.toString().trim() ?? '';
    final port = (raw['server_port'] as num?)?.toInt() ?? 0;
    if (!allowedTypes.contains(rawType) ||
        server.isEmpty ||
        server.length > 255 ||
        RegExp(r'[\s\x00-\x1f]').hasMatch(server) ||
        port < 1 ||
        port > 65535) {
      return null;
    }

    final rawId = raw['id']?.toString().trim();
    final id = (rawId != null && rawId.isNotEmpty) ? rawId : fallbackId;
    final rawWeight = (raw['weight'] as num?)?.toInt() ?? 100;
    final weight = rawWeight.clamp(0, 100);
    final rawCountry =
        (raw['country'] ?? raw['country_code'])?.toString().trim().toUpperCase();
    final countryCode =
        (rawCountry != null && RegExp(r'^[A-Z]{2}$').hasMatch(rawCountry))
            ? rawCountry
            : null;
    final rawTransportHint =
        (raw['transport'] is String) ? raw['transport'].toString().trim().toLowerCase() : '';

    // Normalize flat VLESS + CDN (WebSocket/HTTPUpgrade + ECH + TLS Fragment) JSON.
    if (rawType == 'vless' &&
        (raw['tls'] is! Map) &&
        (rawTransportHint == 'vless_xhttp_cdn' ||
            (raw['public_key']?.toString().trim().isEmpty ?? true) &&
                (raw['path']?.toString().trim().isNotEmpty ?? false))) {
      final uuid = raw['uuid']?.toString().trim() ?? '';
      final path = raw['path']?.toString().trim() ?? '';
      final sni = (raw['sni'] ?? raw['server_name'])?.toString().trim() ?? server;
      final hostHeader = (raw['host_header'] ?? sni).toString().trim();
      final ech = raw['ech'] != false;
      final rawFrag = raw['fragment'];
      var fragEnabled = true;
      var fragInterval = '10-25';
      if (rawFrag is Map) {
        fragEnabled = rawFrag['enabled'] != false;
        fragInterval = rawFrag['interval_ms']?.toString().trim() ?? '10-25';
      } else if (rawFrag is bool) {
        fragEnabled = rawFrag;
      }
      final rawFp =
          (raw['utls'] ?? raw['fingerprint'])?.toString().trim().toLowerCase() ?? 'chrome';
      final fingerprint =
          allowedFingerprints.contains(rawFp) ? rawFp : 'chrome';

      if (uuid.isEmpty ||
          uuid.length > 128 ||
          RegExp(r'[\s\x00-\x1f]').hasMatch(uuid) ||
          path.isEmpty ||
          !path.startsWith('/') ||
          RegExp(r'[\s\x00-\x1f]').hasMatch(path)) {
        return null;
      }

      final normalized = buildVlessCdnOutbound(
        server: server,
        serverPort: port,
        uuid: uuid,
        path: path,
        sni: sni,
        hostHeader: hostHeader,
        echEnabled: ech,
        fragmentEnabled: fragEnabled,
        fragmentIntervalMs: fragInterval,
        fingerprint: fingerprint,
      );
      return EmergencyRescueNode(
        id: id,
        outboundConfig: normalized,
        countryCode: countryCode,
        weight: weight,
      );
    }

    // Normalize flat VLESS + Reality fields into canonical sing-box 1.14+ schema.
    if (rawType == 'vless' &&
        (raw['tls'] is! Map) &&
        ((raw['public_key']?.toString().trim().isNotEmpty ?? false) ||
            (raw['sni']?.toString().trim().isNotEmpty ?? false) ||
            (raw['server_name']?.toString().trim().isNotEmpty ?? false))) {
      final uuid = raw['uuid']?.toString().trim() ?? '';
      final sni =
          (raw['sni'] ?? raw['server_name'])?.toString().trim() ?? '';
      final publicKey = raw['public_key']?.toString().trim() ?? '';
      final shortId = raw['short_id']?.toString().trim() ?? '';
      final rawFlow = raw['flow']?.toString().trim() ?? 'xtls-rprx-vision';
      final flow =
          (rawFlow == 'xtls-rprx-vision' || rawFlow.isEmpty)
              ? rawFlow
              : 'xtls-rprx-vision';
      final rawFp =
          (raw['fingerprint']?.toString().trim().toLowerCase() ?? 'chrome');
      final fingerprint =
          allowedFingerprints.contains(rawFp) ? rawFp : 'chrome';

      if (uuid.isEmpty ||
          uuid.length > 128 ||
          RegExp(r'[\s\x00-\x1f]').hasMatch(uuid) ||
          sni.isEmpty ||
          sni.length > 255 ||
          RegExp(r'[\s\x00-\x1f]').hasMatch(sni) ||
          !RegExp(r'^[A-Za-z0-9_-]{32,64}=*$').hasMatch(publicKey) ||
          (shortId.isNotEmpty && !RegExp(r'^[0-9a-fA-F]{1,16}$').hasMatch(shortId))) {
        return null;
      }

      final normalized = buildVlessRealityOutbound(
        server: server,
        serverPort: port,
        uuid: uuid,
        sni: sni,
        publicKey: publicKey,
        shortId: shortId,
        flow: flow,
        fingerprint: fingerprint,
      );
      return EmergencyRescueNode(
        id: id,
        outboundConfig: normalized,
        countryCode: countryCode,
        weight: weight,
      );
    }

    final map = Map<String, Object?>.from(raw);
    map.remove('id');
    map.remove('country');
    map.remove('country_code');
    map.remove('label');
    map.remove('weight');
    return EmergencyRescueNode(
      id: id,
      outboundConfig: map,
      countryCode: countryCode,
      weight: weight,
    );
  }

  /// Parses an interval spec like `"10-25"` into a clamped `sing-box`
  /// `fragment_fallback_delay` string such as `"25ms"`.
  static String parseFragmentFallbackDelay(String intervalMs) {
    final matches = RegExp(r'\d+').allMatches(intervalMs).toList();
    if (matches.isEmpty) return '25ms';
    final upper = int.tryParse(matches.last.group(0) ?? '') ?? 25;
    return '${upper.clamp(10, 500)}ms';
  }

  /// Builds a validated `sing-box` 1.14.5+ `VLESS + WebSocket/HTTPUpgrade + TLS`
  /// Cloudflare CDN fallback outbound with optional **ECH** and **TLS Fragmentation**.
  static Map<String, Object?> buildVlessCdnOutbound({
    required String server,
    int serverPort = 443,
    required String uuid,
    required String path,
    String sni = '',
    String hostHeader = '',
    bool echEnabled = true,
    String echConfig = '',
    bool fragmentEnabled = true,
    String fragmentIntervalMs = '10-25',
    String fingerprint = 'chrome',
    String transportType = 'ws',
    String tag = 'proxy',
  }) {
    final safeFp = allowedFingerprints.contains(fingerprint.toLowerCase())
        ? fingerprint.toLowerCase()
        : 'chrome';
    final effectiveSni = sni.trim().isNotEmpty ? sni.trim() : server;
    final effectiveHostHeader =
        hostHeader.trim().isNotEmpty ? hostHeader.trim() : effectiveSni;
    final effectivePath = path.trim().startsWith('/') ? path.trim() : '/$path';
    final normalizedTransport =
        transportType.trim().toLowerCase() == 'httpupgrade'
            ? 'httpupgrade'
            : 'ws';

    return <String, Object?>{
      'type': 'vless',
      'tag': tag,
      'server': server,
      'server_port': serverPort,
      'uuid': uuid,
      'tls': <String, Object?>{
        'enabled': true,
        'server_name': effectiveSni,
        if (echEnabled)
          'ech': <String, Object?>{
            'enabled': true,
            if (echConfig.trim().isNotEmpty)
              'config': <String>[echConfig.trim()],
          },
        'utls': <String, Object?>{
          'enabled': true,
          'fingerprint': safeFp,
        },
        if (fragmentEnabled) ...<String, Object?>{
          'fragment': true,
          'fragment_fallback_delay':
              parseFragmentFallbackDelay(fragmentIntervalMs),
          'record_fragment': true,
        },
      },
      'transport': normalizedTransport == 'httpupgrade'
          ? <String, Object?>{
              'type': 'httpupgrade',
              'path': effectivePath,
              'host': effectiveHostHeader,
            }
          : <String, Object?>{
              'type': 'ws',
              'path': effectivePath,
              'headers': <String, Object?>{
                'Host': effectiveHostHeader,
              },
              'max_early_data': 2048,
              'early_data_header_name': 'Sec-WebSocket-Protocol',
            },
    };
  }

  /// Builds a validated `sing-box` 1.14+ `VLESS + XTLS-Vision + Reality` outbound map.
  static Map<String, Object?> buildVlessRealityOutbound({
    required String server,
    required int serverPort,
    required String uuid,
    required String sni,
    required String publicKey,
    String shortId = '',
    String flow = 'xtls-rprx-vision',
    String fingerprint = 'chrome',
    String tag = 'proxy',
  }) {
    final safeFp = allowedFingerprints.contains(fingerprint.toLowerCase())
        ? fingerprint.toLowerCase()
        : 'chrome';
    return <String, Object?>{
      'type': 'vless',
      'tag': tag,
      'server': server,
      'server_port': serverPort,
      'uuid': uuid,
      if (flow.isNotEmpty) 'flow': flow,
      'tls': <String, Object?>{
        'enabled': true,
        'server_name': sni,
        'utls': <String, Object?>{
          'enabled': true,
          'fingerprint': safeFp,
        },
        'reality': <String, Object?>{
          'enabled': true,
          'public_key': publicKey,
          if (shortId.isNotEmpty) 'short_id': shortId,
        },
      },
    };
  }
}

/// Capture mode used by `sing-box` inbound on Windows / Android.
enum SingBoxInboundMode {
  tun,
  systemProxy,
  localProxy,
}

/// Parameters required to build a leak-free `sing-box` 1.14+ configuration.
class SingBoxConfigInput {
  const SingBoxConfigInput({
    this.socksHost = '127.0.0.1',
    this.socksPort,
    this.emergencyNode,
    required this.smartRouteEnabled,
    required this.geoipIrRulePath,
    required this.geositeIrRulePath,
    this.allowIpv6 = false,
    this.captureIpv6InTun = false,
    this.mtu = 1280,
    this.debugLogging = false,
    this.inboundMode = SingBoxInboundMode.tun,
    this.localProxyPort = 10808,
    this.loopbackMixedPort,
    this.tunInterfaceName,
    this.strictRoute = false,
    this.processNamesBypass = const <String>[],
    this.dnsServer = '1.1.1.1',
    this.clashApiPort = 18290,
    this.tunStack = 'gvisor',
    this.manageSystemProxyInSingBox = true,
    this.splitTunnelingEnabled = false,
    this.splitTunnelingMode = 'bypass',
    this.splitTunnelingApps = const <String>[],
    this.splitTunnelingDomains = const <String>[],
    this.splitTunnelingIps = const <String>[],
    this.splitTunnelingExcludeLan = true,
    this.handleAppsInPlatformVpn = false,
    this.blockQuic,
  });

  final String socksHost;
  final int? socksPort;
  final EmergencyRescueNode? emergencyNode;
  final bool smartRouteEnabled;
  final String geoipIrRulePath;
  final String geositeIrRulePath;
  final bool allowIpv6;
  final bool captureIpv6InTun;
  final int mtu;
  final bool debugLogging;
  final SingBoxInboundMode inboundMode;
  final int localProxyPort;
  final int? loopbackMixedPort;
  final String? tunInterfaceName;
  final bool strictRoute;
  final List<String> processNamesBypass;
  final String dnsServer;
  final int? clashApiPort;
  final String tunStack;
  final bool manageSystemProxyInSingBox;
  final bool splitTunnelingEnabled;
  final String splitTunnelingMode;
  final List<String> splitTunnelingApps;
  final List<String> splitTunnelingDomains;
  final List<String> splitTunnelingIps;
  final bool splitTunnelingExcludeLan;
  final bool handleAppsInPlatformVpn;

  /// When `true`, rejects QUIC (`protocol: quic` & `network: udp, port: 443`)
  /// for proxied traffic so TCP-based tunnels (`VLESS + Reality` / CDN) avoid
  /// UDP-over-TCP stalls on Instagram/YouTube. Defaults to auto-enabling for
  /// TCP-based direct `emergencyNode` tunnels (`vless`, `vmess`, `trojan`, etc.).
  final bool? blockQuic;
}

/// Builds strict `sing-box` v1.14+ JSON configs enforcing DNS leak guard,
/// IPv6 leak blocking, Smart Route (`geoip-ir` / `geosite-ir` + LAN direct),
/// and SOCKS5 / Emergency Rescue outbound chaining.
abstract final class SingBoxConfigBuilder {
  /// Returns `true` when [outbound] represents a `VLESS + CDN` transport
  /// (`type: vless`, `tls.enabled: true`, `transport.type` in `ws`/`httpupgrade`).
  static bool isVlessCdnOutbound(Map<String, Object?>? outbound) {
    if (outbound == null) return false;
    if ((outbound['type']?.toString() ?? '').trim().toLowerCase() != 'vless') {
      return false;
    }
    final tls = outbound['tls'];
    final transport = outbound['transport'];
    if (tls is! Map || tls['enabled'] != true || transport is! Map) {
      return false;
    }
    final tType = (transport['type']?.toString() ?? '').trim().toLowerCase();
    return tType == 'ws' || tType == 'httpupgrade';
  }

  /// Inspects a generated `sing-box` JSON config string and returns `true`
  /// when its `proxy` outbound uses a `VLESS + CDN` transport.
  static bool isVlessCdnConfigJson(String singboxConfigJson) {
    final trimmed = singboxConfigJson.trim();
    if (trimmed.isEmpty) return false;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return false;
      final outbounds = decoded['outbounds'];
      if (outbounds is! List) return false;
      for (final item in outbounds) {
        if (item is Map && item['tag'] == 'proxy') {
          return isVlessCdnOutbound(
            Map<String, Object?>.from(item.cast<Object, Object?>()),
          );
        }
      }
    } on Object {
      return false;
    }
    return false;
  }

  static Map<String, Object?> buildMap(SingBoxConfigInput input) {
    if (input.socksPort == null && input.emergencyNode == null) {
      throw ArgumentError(
        'Either socksPort or emergencyNode must be provided.',
      );
    }

    final safeMtu = input.mtu.clamp(1280, 1400);
    final shouldBlockQuic =
        input.blockQuic ?? (input.emergencyNode?.isTcpBasedTunnel ?? false);
    final isSplitEnabled = input.splitTunnelingEnabled;
    final splitMode = VpnOptionValidators.normalizeSplitTunnelingMode(
      input.splitTunnelingMode,
    );
    final isSplitOnly = isSplitEnabled && splitMode == 'only';
    final isSplitBypass = isSplitEnabled && !isSplitOnly;

    final safeSplitApps = (isSplitEnabled && !input.handleAppsInPlatformVpn)
        ? VpnOptionValidators.sanitizeProcessNames(input.splitTunnelingApps)
        : const <String>[];
    final hasPlatformSelectedApps = isSplitOnly &&
        input.handleAppsInPlatformVpn &&
        VpnOptionValidators.sanitizeAndroidPackageNames(
          input.splitTunnelingApps,
        ).isNotEmpty;
    final routeFinalDirect = isSplitOnly && !hasPlatformSelectedApps;
    final hasLoopbackInbound = input.inboundMode == SingBoxInboundMode.tun &&
        input.loopbackMixedPort != null &&
        input.loopbackMixedPort! > 0;
    final safeSplitDomains = isSplitEnabled
        ? VpnOptionValidators.sanitizeDomainRules(input.splitTunnelingDomains)
        : const <String>[];
    final safeSplitIps = isSplitEnabled
        ? VpnOptionValidators.sanitizeIpCidrRules(input.splitTunnelingIps)
            .map(VpnOptionValidators.toSingBoxCidr)
            .toList(growable: false)
        : const <String>[];

    final srsReady = !routeFinalDirect &&
        input.smartRouteEnabled &&
        input.geoipIrRulePath.isNotEmpty &&
        input.geositeIrRulePath.isNotEmpty;

    final primaryOutbound = input.emergencyNode != null
        ? input.emergencyNode!.toSingBoxOutbound(tag: 'proxy')
        : <String, Object?>{
            'type': 'socks',
            'tag': 'proxy',
            'server': input.socksHost,
            'server_port': input.socksPort,
            'version': '5',
          };

    final normalizedDns = switch (input.dnsServer.trim()) {
      '8.8.8.8' => '8.8.8.8',
      '9.9.9.9' => '9.9.9.9',
      _ => '1.1.1.1',
    };

    final needDirectDns =
        input.smartRouteEnabled || input.emergencyNode != null || isSplitEnabled;
    final dnsServers = <Map<String, Object?>>[
      if (normalizedDns == '9.9.9.9')
        <String, Object?>{
          'type': 'tls',
          'tag': 'dns-remote',
          'server': '9.9.9.9',
          'server_port': 853,
          'detour': 'proxy',
        }
      else
        <String, Object?>{
          'type': 'https',
          'tag': 'dns-remote',
          'server': normalizedDns,
          'detour': 'proxy',
        },
      if (needDirectDns)
        <String, Object?>{
          'type': 'udp',
          'tag': 'dns-direct',
          'server': '185.51.200.2',
        },
    ];

    final dnsRules = <Map<String, Object?>>[
      if (hasLoopbackInbound && routeFinalDirect)
        <String, Object?>{
          'inbound': <String>['loopback-in'],
          'server': 'dns-remote',
        },
      if (routeFinalDirect) ...<Map<String, Object?>>[
        if (safeSplitDomains.isNotEmpty)
          <String, Object?>{
            'domain_suffix': safeSplitDomains,
            'server': 'dns-remote',
          },
      ] else ...<Map<String, Object?>>[
        if (input.smartRouteEnabled) ...<Map<String, Object?>>[
          <String, Object?>{
            'domain_suffix': <String>['.ir'],
            'server': 'dns-direct',
          },
          if (srsReady)
            <String, Object?>{
              'rule_set': <String>['geosite-ir'],
              'server': 'dns-direct',
            },
        ],
        if (isSplitBypass && safeSplitDomains.isNotEmpty)
          <String, Object?>{
            'domain_suffix': safeSplitDomains,
            'server': 'dns-direct',
          },
      ],
    ];

    final tunAddresses = <String>[
      '172.19.0.1/30',
      if (input.allowIpv6 || input.captureIpv6InTun) 'fdfe:dcba:9876::1/126',
    ];

    final routeRules = <Map<String, Object?>>[
      <String, Object?>{'action': 'sniff'},
      <String, Object?>{'protocol': 'dns', 'action': 'hijack-dns'},
      if (input.processNamesBypass.isNotEmpty)
        <String, Object?>{
          'process_name': input.processNamesBypass,
          'outbound': 'direct',
        },
      if (!input.allowIpv6)
        <String, Object?>{
          'ip_version': 6,
          'action': 'reject',
        },
      if (!isSplitEnabled || input.splitTunnelingExcludeLan)
        <String, Object?>{
          'ip_is_private': true,
          'outbound': 'direct',
        },
      if (hasLoopbackInbound && routeFinalDirect)
        <String, Object?>{
          'inbound': <String>['loopback-in'],
          'outbound': 'proxy',
        },
      if (routeFinalDirect) ...<Map<String, Object?>>[
        if (safeSplitApps.isNotEmpty)
          <String, Object?>{
            'process_name': safeSplitApps,
            'outbound': 'proxy',
          },
        if (safeSplitDomains.isNotEmpty)
          <String, Object?>{
            'domain_suffix': safeSplitDomains,
            'outbound': 'proxy',
          },
        if (safeSplitIps.isNotEmpty)
          <String, Object?>{
            'ip_cidr': safeSplitIps,
            'outbound': 'proxy',
          },
      ] else ...<Map<String, Object?>>[
        if (input.smartRouteEnabled) ...<Map<String, Object?>>[
          <String, Object?>{
            'domain_suffix': <String>['.ir'],
            'outbound': 'direct',
          },
          if (srsReady)
            <String, Object?>{
              'rule_set': <String>['geosite-ir', 'geoip-ir'],
              'outbound': 'direct',
            },
        ],
        if (isSplitBypass) ...<Map<String, Object?>>[
          if (safeSplitApps.isNotEmpty)
            <String, Object?>{
              'process_name': safeSplitApps,
              'outbound': 'direct',
            },
          if (safeSplitDomains.isNotEmpty)
            <String, Object?>{
              'domain_suffix': safeSplitDomains,
              'outbound': 'direct',
            },
          if (safeSplitIps.isNotEmpty)
            <String, Object?>{
              'ip_cidr': safeSplitIps,
              'outbound': 'direct',
            },
        ],
        if (shouldBlockQuic) ...<Map<String, Object?>>[
          <String, Object?>{
            'protocol': 'quic',
            'action': 'reject',
          },
          <String, Object?>{
            'network': 'udp',
            'port': 443,
            'action': 'reject',
          },
        ],
      ],
    ];

    final safeTunStack = input.tunStack == 'mixed' ? 'mixed' : 'gvisor';
    final Map<String, Object?> inboundConfig = switch (input.inboundMode) {
      SingBoxInboundMode.tun => <String, Object?>{
          'type': 'tun',
          'tag': 'tun-in',
          if (input.tunInterfaceName != null &&
              input.tunInterfaceName!.isNotEmpty)
            'interface_name': input.tunInterfaceName,
          'address': tunAddresses,
          'mtu': safeMtu,
          'auto_route': true,
          'strict_route': input.strictRoute,
          'stack': safeTunStack,
        },
      SingBoxInboundMode.systemProxy => <String, Object?>{
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': input.localProxyPort.clamp(1024, 65535),
          'set_system_proxy': input.manageSystemProxyInSingBox,
        },
      SingBoxInboundMode.localProxy => <String, Object?>{
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': input.localProxyPort.clamp(1024, 65535),
          'set_system_proxy': false,
        },
    };

    final routeConfig = <String, Object?>{
      'auto_detect_interface': true,
      if (needDirectDns) 'default_domain_resolver': 'dns-direct',
      if (srsReady)
        'rule_set': <Map<String, Object?>>[
          <String, Object?>{
            'type': 'local',
            'tag': 'geoip-ir',
            'format': 'binary',
            'path': input.geoipIrRulePath,
          },
          <String, Object?>{
            'type': 'local',
            'tag': 'geosite-ir',
            'format': 'binary',
            'path': input.geositeIrRulePath,
          },
        ],
      'rules': routeRules,
      'final': routeFinalDirect ? 'direct' : 'proxy',
    };

    return <String, Object?>{
      'log': <String, Object?>{
        // Strict no-logs privacy guardrail: never enable packet/query debug tracing.
        'level': input.debugLogging ? 'warn' : 'error',
        'timestamp': true,
      },
      if (input.clashApiPort != null && input.clashApiPort! > 0)
        'experimental': <String, Object?>{
          'clash_api': <String, Object?>{
            'external_controller':
                '127.0.0.1:${input.clashApiPort!.clamp(1024, 65535)}',
          },
        },
      'dns': <String, Object?>{
        'servers': dnsServers,
        if (dnsRules.isNotEmpty) 'rules': dnsRules,
        'final': routeFinalDirect ? 'dns-direct' : 'dns-remote',
        'strategy': input.allowIpv6 ? 'prefer_ipv4' : 'ipv4_only',
      },
      'inbounds': <Map<String, Object?>>[
        inboundConfig,
        if (hasLoopbackInbound)
          <String, Object?>{
            'type': 'mixed',
            'tag': 'loopback-in',
            'listen': '127.0.0.1',
            'listen_port': input.loopbackMixedPort!.clamp(1024, 65535),
          },
      ],
      'outbounds': <Map<String, Object?>>[
        primaryOutbound,
        <String, Object?>{
          'type': 'direct',
          'tag': 'direct',
        },
      ],
      'route': routeConfig,
    };
  }

  static String buildJson(SingBoxConfigInput input) {
    return const JsonEncoder.withIndent('  ').convert(buildMap(input));
  }

  /// Generates lightweight YAML configuration for `hev-socks5-tunnel` fallback.
  static String buildHevSocks5Yaml({
    required int socksPort,
    int mtu = 1280,
    bool allowIpv6 = false,
  }) {
    final safeMtu = mtu.clamp(1280, 1400);
    final ipv6Line = allowIpv6 ? '\n  ipv6: \'fc00::1\'' : '';
    return '''
tunnel:
  name: tun0
  mtu: $safeMtu
  multi-queue: false
  ipv4: 172.19.0.1$ipv6Line

socks5:
  port: $socksPort
  address: 127.0.0.1
  udp: 'udp'

misc:
  task-stack-size: 81920
  log-level: warn
''';
  }
}
