/// Centralized endpoints, probe URLs, and default engine priority chain
/// for Stage 1.
///
/// Mirrors `docs/03-product-requirements.md` §5 and `docs/04-tech-stack-architecture.md` §2/§5.
abstract final class EndpointConstants {
  static const String baseUrl = 'https://azadivpn.me';
  static const String privacyPolicyUrl = '$baseUrl/privacy';
  static const String supportUrl = '$baseUrl/support';
  static const String supportEmail = 'support@azadivpn.me';
  static const String donateUrl = '$baseUrl/donate';
  static const String officialGithubUrl =
      'https://github.com/Meraj720/azadi-vpn-client';
  static const String officialLicenseUrl =
      '$officialGithubUrl/blob/main/LICENSE';
  static const String remoteConfigPrimaryUrl = '$baseUrl/api/v1/remote-config.json';
  static const String v2PrimaryBrokerUrl = 'https://api.azadivpn.me/v2/config';
  static const List<String> v2DefaultMirrorUrls = <String>[];
  static const String v2DohTxtRecordName = '_config.azadivpn.me';
  static const Duration v2ChannelTimeout = Duration(seconds: 4);
  static const Duration v2RemoteExpiryGrace = Duration(minutes: 15);
  static const String lastValidConfigFileName = 'last_valid_config.json';
  static const String metricsApiUrl = '$baseUrl/api/v1/metrics';
  static const String supportReportUrl = '$baseUrl/api/v1/support';
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=me.azadivpn.app';
  static const String androidDirectDownloadUrl = '$baseUrl/download/android';
  static const String windowsDownloadUrl = '$baseUrl/download/windows';

  static const List<String> connectedExitIpLookupUrls = <String>[
    'https://1.1.1.1/cdn-cgi/trace',
    'https://api.ipify.org',
  ];

  static const List<String> defaultRemoteConfigMirrors = <String>[
    remoteConfigPrimaryUrl,
  ];

  /// Fast captive-portal style HTTPS 204 health check URLs probed through the
  /// candidate proxy loopback port before transitioning to CONNECTED.
  static const List<String> healthProbeUrls = <String>[
    'https://cp.cloudflare.com/generate_204',
    'https://www.gstatic.com/generate_204',
    'https://www.cloudflare.com/cdn-cgi/trace',
  ];

  /// Per-transport handshake + 204 probe budgets (ms).
  static const int aetherConnectTimeoutMs = 76000;
  static const int emergencyConnectTimeoutMs = 10000;
  static const int globalRealityConnectTimeoutMs = 15000;
  static const int healthProbeTimeoutMs = 8000;

  /// Canonical Stage 1 fallback chain order.
  static const List<String> defaultEnginePriority = <String>[
    'aether_masque',
    'aether_wg',
    'emergency_nodes',
  ];

  /// Encrypted DoH endpoint inside the tunnel to guarantee zero DNS leaks.
  static const String tunnelDohHost = '1.1.1.1';
  static const String tunnelDohPath = '/dns-query';

  /// Loopback Clash API port exposed strictly on 127.0.0.1 by sing-box for
  /// local live traffic speed & session counter visualization.
  static const String clashApiHost = '127.0.0.1';
  static const int clashApiPort = 18290;

  /// Local loopback SOCKS5 port assigned to Aether during orchestration.
  static const int aetherSocksPort = 18190;

  /// Windows mixed (HTTP CONNECT + SOCKS5) inbound port for System/Local Proxy modes.
  static const int windowsMixedProxyPort = 10808;
}

/// Embedded Ed25519 public verification keys (Dual-Key Rotation per `docs/05` §3).
/// Private keys NEVER leave the founder's offline computer.
abstract final class RemoteConfigPublicKeys {
  static const String primaryKeyId = 'azadi-key-1-primary';
  static const String primaryPublicKeyBase64 =
      'DtOKLGrgLpWvVxq5UmIXsl2/3z8IwkQV3pvLEWahktI=';

  static const String backupKeyId = 'azadi-key-2-backup';
  static const String backupPublicKeyBase64 =
      'WdI1319ui+T6DMlJHsm6hOMu4Jf5sMoUoe7EPnZgiRs=';
}
