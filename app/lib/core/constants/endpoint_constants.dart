/// Centralized endpoints, probe URLs, default engine priority chain, and
/// public Tor Project built-in pluggable-transport bridges for Stage 1.
///
/// Mirrors `docs/03-product-requirements.md` §5 and `docs/04-tech-stack-architecture.md` §2/§5.
abstract final class EndpointConstants {
  static const String baseUrl = 'https://azadivpn.me';
  static const String privacyPolicyUrl = '$baseUrl/privacy';
  static const String supportUrl = '$baseUrl/support';
  static const String donateUrl = '$baseUrl/donate';
  static const String officialGithubUrl =
      'https://github.com/Meraj720/azadi-vpn-client';
  static const String remoteConfigPrimaryUrl = '$baseUrl/api/v1/remote-config.json';
  static const String metricsApiUrl = '$baseUrl/api/v1/metrics';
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
  ];

  /// Per-transport handshake + 204 probe budgets (ms).
  static const int aetherConnectTimeoutMs = 36000;
  static const int psiphonConnectTimeoutMs = 25000;
  static const int torConnectTimeoutMs = 45000;
  static const int emergencyConnectTimeoutMs = 10000;
  static const int healthProbeTimeoutMs = 8000;

  /// Canonical Stage 1 fallback chain order matching docs/04 Section 2.1 & 5.
  static const List<String> defaultEnginePriority = <String>[
    'aether_masque',
    'aether_wg',
    'psiphon',
    'tor',
    'emergency_nodes',
  ];

  /// Encrypted DoH endpoint inside the tunnel to guarantee zero DNS leaks.
  static const String tunnelDohHost = '1.1.1.1';
  static const String tunnelDohPath = '/dns-query';

  /// Loopback Clash API port exposed strictly on 127.0.0.1 by sing-box for
  /// local live traffic speed & session counter visualization.
  static const String clashApiHost = '127.0.0.1';
  static const int clashApiPort = 18290;

  /// Local loopback SOCKS5 ports assigned per engine during orchestration.
  static const int aetherSocksPort = 18190;
  static const int psiphonSocksPort = 18210;
  static const int torSocksPort = 18200;

  /// Windows mixed (HTTP CONNECT + SOCKS5) inbound port for System/Local Proxy modes.
  static const int windowsMixedProxyPort = 10808;

  /// Public open-source built-in Tor Project bridge lines (`obfs4`, `Snowflake`,
  /// `meek_lite`) verified against Tor Browser & Aether v2.4.0 built-in defaults.
  /// `Aether --tor-only` also dynamically queries BridgeDB MOAT (incl. WebTunnel)
  /// + Onionoo via Lyrebird (`liblyrebird.so`), and signed `remote-config.json` overrides arrive in M5.
  static const List<String> defaultTorBridges = <String>[
    'obfs4 146.57.248.225:22 10A6CD36A537FCE513A322361547444B393989F0 cert=K1gDtDAIcUfeLqbstggjIw2rtgIKqdIhUlHp82XRqNSq/mtAjp1BIC9vHKJ2FAEpGssTPw iat-mode=0',
    'obfs4 209.148.46.65:443 74FAD13168806246602538555B5521A0383A1875 cert=ssH+9rP8dG2NLDN2XuFw63hIO/9MNNinLmxQDpVa+7kTOa9/m+tGWT1SmSYpQ9uTBGa6Hw iat-mode=0',
    'obfs4 45.145.95.6:27015 C5B7CD6946FF10C5B3E89691A7D3F2C122D2117C cert=TD7PbUO0/0k6xYHMPW3vJxICfkMZNdkRrb63Zhl5j9dW3iRGiCx0A7mPhe5T2EDzQ35+Zw iat-mode=0',
    'obfs4 212.83.43.74:443 39562501228A4D5E27FCA4C0C81A01EE23AE3EE4 cert=PBwr+S8JTVZo6MPdHnkTwXJPILWADLqfMGoVvhZClMq/Urndyd42BwX9YFJHZnBB3H0XCw iat-mode=1',
    'obfs4 51.222.13.177:80 5EDAC3B810E12B01F6FD8050D2FD3E277B289A08 cert=2uplIpLQ0q9+0qMFrK5pkaYRDOe460LL9WHBvatgkuRr/SL31wBOEupaMMJ6koRE6Ld0ew iat-mode=0',
    'obfs4 37.218.245.14:38224 D9A82D2F9C2F65A18407B1D2B764F130847F8B5D cert=bjRaMrr1BRiAW8IE9U5z27fQaYgOhX1UCmOpg2pFpoMvo6ZgQMzLsaTzzQNTlm7hNcb+Sg iat-mode=0',
    'obfs4 212.83.43.95:443 BFE712113A72899AD685764B211FACD30FF52C31 cert=ayq0XzCwhpdysn5o0EyDUbmSOx3X/oTEbzDMvczHOdBJKlvIdHHLJGkZARtT4dcBFArPPg iat-mode=1',
    'snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478 utls-imitate=hellorandomizedalpn',
    'snowflake 192.0.2.4:80 8838024498816A039FCBBAB14E6F40A0843051FA fingerprint=8838024498816A039FCBBAB14E6F40A0843051FA url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478 utls-imitate=hellorandomizedalpn',
  ];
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
