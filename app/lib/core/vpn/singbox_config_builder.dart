import 'dart:convert';

/// Stage 1 automatic multi-core engines in priority order (`docs/04` §2).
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
  psiphon(
    remoteKey: 'psiphon',
    displayName: 'Psiphon',
    requiresApi29: false,
    defaultMtu: 1400,
  ),
  tor(
    remoteKey: 'tor',
    displayName: 'Tor (Lyrebird)',
    requiresApi29: true,
    defaultMtu: 1280,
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

/// Sanitized sing-box direct emergency node configuration (VLESS/Trojan/CDN),
/// delivered dynamically or via runtime environment (never hardcoded secrets).
class EmergencyRescueNode {
  const EmergencyRescueNode({
    required this.id,
    required this.outboundConfig,
  });

  final String id;
  final Map<String, Object?> outboundConfig;

  Map<String, Object?> toSingBoxOutbound({String tag = 'proxy'}) {
    final copy = Map<String, Object?>.from(outboundConfig);
    copy['tag'] = tag;
    return copy;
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
    this.mtu = 1280,
    this.debugLogging = false,
    this.inboundMode = SingBoxInboundMode.tun,
    this.localProxyPort = 10808,
    this.tunInterfaceName,
    this.strictRoute = false,
    this.processNamesBypass = const <String>[],
    this.dnsServer = '1.1.1.1',
    this.clashApiPort = 18290,
  });

  final String socksHost;
  final int? socksPort;
  final EmergencyRescueNode? emergencyNode;
  final bool smartRouteEnabled;
  final String geoipIrRulePath;
  final String geositeIrRulePath;
  final bool allowIpv6;
  final int mtu;
  final bool debugLogging;
  final SingBoxInboundMode inboundMode;
  final int localProxyPort;
  final String? tunInterfaceName;
  final bool strictRoute;
  final List<String> processNamesBypass;
  final String dnsServer;
  final int? clashApiPort;
}

/// Builds strict `sing-box` v1.14+ JSON configs enforcing DNS leak guard,
/// IPv6 leak blocking, Smart Route (`geoip-ir` / `geosite-ir` + LAN direct),
/// and SOCKS5 / Emergency Rescue outbound chaining.
abstract final class SingBoxConfigBuilder {
  static Map<String, Object?> buildMap(SingBoxConfigInput input) {
    if (input.socksPort == null && input.emergencyNode == null) {
      throw ArgumentError(
        'Either socksPort or emergencyNode must be provided.',
      );
    }

    final safeMtu = input.mtu.clamp(1200, 1500);
    final smartRouteReady = input.smartRouteEnabled &&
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
      if (smartRouteReady)
        <String, Object?>{
          'type': 'local',
          'tag': 'dns-direct',
        },
    ];

    final dnsRules = <Map<String, Object?>>[
      if (smartRouteReady)
        <String, Object?>{
          'rule_set': <String>['geosite-ir'],
          'server': 'dns-direct',
        },
    ];

    final tunAddresses = <String>[
      '172.19.0.1/30',
      if (input.allowIpv6) 'fdfe:dcba:9876::1/126',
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
      <String, Object?>{
        'ip_is_private': true,
        'outbound': 'direct',
      },
      if (smartRouteReady)
        <String, Object?>{
          'rule_set': <String>['geoip-ir', 'geosite-ir'],
          'outbound': 'direct',
        },
    ];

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
          'stack': 'gvisor',
        },
      SingBoxInboundMode.systemProxy => <String, Object?>{
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': input.localProxyPort.clamp(1024, 65535),
          'set_system_proxy': true,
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
      if (smartRouteReady) 'default_domain_resolver': 'dns-direct',
      if (smartRouteReady)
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
      'final': 'proxy',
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
        'final': 'dns-remote',
        'strategy': input.allowIpv6 ? 'prefer_ipv4' : 'ipv4_only',
      },
      'inbounds': <Map<String, Object?>>[
        inboundConfig,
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
    final safeMtu = mtu.clamp(1200, 1500);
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
