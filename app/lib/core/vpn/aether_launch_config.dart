import '../../config/settings/app_settings.dart';
import '../remote_config/remote_config_models.dart';
import 'singbox_config_builder.dart';

/// Builds and strictly validates `CluvexStudio/Aether` (`v2.4.0+` / `v2.5.0`)
/// CLI arguments from local [AppSettings] + signed remote [WarpProfileConfig]
/// (`docs/08` §3).
///
/// Hard Guardrail: `--gool` / WARP-on-WARP is strictly prohibited and NEVER
/// emitted under any configuration (`docs/08` §1).
abstract final class AetherLaunchBuilder {
  static final RegExp _sniHostPattern = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9_-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9_-]{0,61}[A-Za-z0-9])?)*$',
  );

  static const Set<String> forbiddenGoolFlags = <String>{
    '--gool',
    '--gool-classic',
    '--gool-peer',
    '--wiw',
    '--wiw-outer',
    '--wiw-inner',
    '--wiw-peers',
    '--wiw-scan',
  };

  /// Sanitizes `--masque-sni` (single hostname or comma-separated hostname list).
  static String sanitizeMasqueSni(
    String raw, {
    String fallback = WarpProfileConfig.defaultMasqueSniList,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 512 ||
        RegExp(r'[\r\n\x00-\x1f]').hasMatch(trimmed)) {
      return fallback;
    }
    final validTokens = <String>[];
    for (final segment in trimmed.split(',')) {
      final token = segment.trim();
      if (token.isEmpty ||
          token.length > 253 ||
          RegExp(r'\s').hasMatch(token) ||
          !_sniHostPattern.hasMatch(token)) {
        return fallback;
      }
      if (!validTokens.contains(token)) {
        validTokens.add(token);
      }
    }
    if (validTokens.isEmpty) {
      return fallback;
    }
    return validTokens.join(',');
  }

  /// Resolves effective WARP MTU (`1200..1500`), applying `warp_profile.mtu`
  /// when user MTU is at default (`1280`) or clamping user preference.
  static int resolveEffectiveMtu({
    required AppSettings settings,
    required WarpProfileConfig warpProfile,
  }) {
    final profileMtu = warpProfile.mtu.clamp(1200, 1500);
    if (settings.customMtu == 1280) {
      return profileMtu;
    }
    return settings.customMtu.clamp(1200, 1500);
  }

  /// Normalizes protocol selection, strictly remapping legacy `gool` to
  /// `masqueAuto` so `--gool` can never be selected.
  static AetherProtocol resolveSafeProtocol({
    required VpnCoreEngine engine,
    required AppSettings settings,
    String masqueVariant = 'quic',
  }) {
    if (engine == VpnCoreEngine.aetherWireGuard) {
      return AetherProtocol.wireguard;
    }
    if (masqueVariant == 'mim_h2') {
      return AetherProtocol.mim;
    }
    if (settings.aetherProtocol == AetherProtocol.gool) {
      return AetherProtocol.masqueAuto;
    }
    return settings.aetherProtocol;
  }

  /// Computes the MASQUE fallback chain honoring `warpProfile.enableH2Fallback`.
  static List<String> resolveMasqueVariants({
    required VpnCoreEngine engine,
    required AetherProtocol protocol,
    required WarpProfileConfig warpProfile,
    required String preferredVariant,
    bool hasMasqueIdentity = true,
  }) {
    if (engine == VpnCoreEngine.aetherWireGuard ||
        protocol == AetherProtocol.wireguard) {
      return const <String>['default'];
    }

    final safeProto =
        protocol == AetherProtocol.gool ? AetherProtocol.masqueAuto : protocol;

    if (safeProto == AetherProtocol.mim) {
      if (!warpProfile.enableH2Fallback) return const <String>['quic'];
      return preferredVariant == 'h2'
          ? const <String>['h2', 'quic']
          : const <String>['quic', 'h2'];
    }

    if (safeProto == AetherProtocol.masqueH3) {
      return const <String>['quic'];
    }

    if (safeProto == AetherProtocol.masqueH2) {
      return warpProfile.enableH2Fallback
          ? const <String>['h2']
          : const <String>['quic'];
    }

    // masqueAuto
    if (!warpProfile.enableH2Fallback) {
      return const <String>['quic'];
    }
    return switch (preferredVariant) {
      'h2' => const <String>['h2', 'h2_frag', 'quic'],
      'h2_frag' when hasMasqueIdentity =>
        const <String>['h2_frag', 'h2', 'quic'],
      'h2_frag' => const <String>['h2', 'h2_frag', 'quic'],
      _ => const <String>['quic', 'h2', 'h2_frag'],
    };
  }

  /// Builds validated Aether CLI arguments from [settings] + [warpProfile].
  static List<String> buildArgs({
    required VpnCoreEngine engine,
    required AppSettings settings,
    required WarpProfileConfig warpProfile,
    required int socksPort,
    required String configFilePath,
    String masqueVariant = 'quic',
    String? cleanWarpEndpoint,
    bool forceFullScan = false,
    bool isAndroid = false,
  }) {
    if (engine == VpnCoreEngine.globalReality ||
        engine == VpnCoreEngine.emergencyNodes) {
      throw ArgumentError('AetherLaunchBuilder does not apply to $engine');
    }

    final effProto = resolveSafeProtocol(
      engine: engine,
      settings: settings,
      masqueVariant: masqueVariant,
    );
    final isWireguard = effProto == AetherProtocol.wireguard;
    final useH2 = !isWireguard &&
        warpProfile.enableH2Fallback &&
        (masqueVariant != 'quic' || effProto == AetherProtocol.masqueH2);

    final useFragment = !isWireguard &&
        (warpProfile.fragment.enabled ||
            settings.tlsFragmentEnabled ||
            masqueVariant == 'h2_frag');
    final fragSize = settings.tlsFragmentEnabled
        ? VpnOptionValidators.sanitizeFragmentSpec(
            settings.tlsFragmentSize,
            fallback: warpProfile.fragment.length,
          )
        : VpnOptionValidators.sanitizeFragmentSpec(
            warpProfile.fragment.length,
            fallback: '10-30',
          );
    final fragDelay = settings.tlsFragmentEnabled
        ? VpnOptionValidators.sanitizeFragmentSpec(
            settings.tlsFragmentDelay,
            fallback: warpProfile.fragment.intervalMs,
          )
        : VpnOptionValidators.sanitizeFragmentSpec(
            warpProfile.fragment.intervalMs,
            fallback: '10-20',
          );

    final String effNoise;
    if (!warpProfile.enableNoize) {
      effNoise = 'off';
    } else if ((useH2 || masqueVariant == 'h2_frag') &&
        settings.dpiNoise == DpiNoiseProfile.firewall) {
      effNoise = 'gfw';
    } else {
      effNoise = settings.dpiNoise.cliValue;
    }

    final ipFlag = switch (settings.ipPreference) {
      AetherIpPreference.v4 => '-4',
      AetherIpPreference.both => '--dual',
      AetherIpPreference.v6 => '-6',
    };

    final protoArgs = switch (effProto) {
      AetherProtocol.wireguard => const <String>['--wg'],
      AetherProtocol.mim => <String>['--mim', if (useH2) '--h2'],
      AetherProtocol.masqueH3 => const <String>['--masque', '--h3'],
      AetherProtocol.masqueAuto ||
      AetherProtocol.masqueH2 ||
      AetherProtocol.gool =>
        <String>['--masque', if (useH2) '--h2'],
    };

    final scanArgs = settings.aetherScanMode == AetherScanMode.turbo
        ? const <String>['--turbo']
        : <String>['--scan', settings.aetherScanMode.cliValue];

    final safeMasqueSni = sanitizeMasqueSni(warpProfile.masqueSni);
    final safeCleanEp = (cleanWarpEndpoint != null &&
            cleanWarpEndpoint.trim().isNotEmpty &&
            !RegExp(r'\s').hasMatch(cleanWarpEndpoint))
        ? cleanWarpEndpoint.trim()
        : null;
    final exitCountry = AzadiCountries.normalizeCode(settings.exitCountryCode);
    final effExitCountry = exitCountry != 'auto'
        ? exitCountry
        : (effProto == AetherProtocol.mim ? AzadiCountries.nonIranSpec : 'auto');
    final upstreamUrl =
        VpnOptionValidators.sanitizeUpstreamProxyUrl(settings.upstreamProxyUrl);
    final useQuickReconnect = warpProfile.quickReconnect &&
        !forceFullScan &&
        masqueVariant != 'h2_frag';

    final startupSecs = useH2 ? (isAndroid ? '17' : '14') : '9';
    final validateSecs = useH2 ? (isAndroid ? '8' : '6') : '7';

    final args = <String>[
      ...protoArgs,
      ipFlag,
      ...scanArgs,
      // Apply --noize strictly for QUIC/HTTP3 (or WireGuard); never pass --noize on TCP HTTP/2 (--h2).
      if (!useH2) ...<String>[
        '--noize',
        effNoise,
      ],
      if (!isWireguard) ...<String>[
        '--masque-sni',
        safeMasqueSni,
        if (!useH2)
          ...(warpProfile.enableQuicV2Opener
              ? const <String>['--opener', 'quic-v2']
              : const <String>['--no-quic-v2']),
        '--startup-secs',
        startupSecs,
      ],
      if (useFragment) ...<String>[
        '--fragment',
        '--fragment-size',
        fragSize,
        '--fragment-delay',
        fragDelay,
      ],
      if (settings.echEnabled) ...<String>[
        '--ech',
        'auto',
        '--enable-ech-grease',
      ],
      if (safeCleanEp != null) ...<String>[
        useH2 ? '--h2-peer' : '--peer',
        safeCleanEp,
      ],
      '--bind',
      '127.0.0.1:$socksPort',
      if (settings.routeMode != AzadiRouteMode.globalReality &&
          effExitCountry != 'auto') ...<String>[
        '--exit-loc',
        effExitCountry,
      ],
      if (upstreamUrl.isNotEmpty) ...<String>['--upstream', upstreamUrl],
      '--config',
      configFilePath,
      useQuickReconnect ? '--quick-reconnect' : '--no-quick-reconnect',
      '--validate-secs',
      validateSecs,
    ];

    assertNoGoolFlags(args);
    return args;
  }

  /// Enforces the hard prohibition against `--gool` (`docs/08` §1).
  static void assertNoGoolFlags(List<String> args) {
    for (final arg in args) {
      final lower = arg.trim().toLowerCase();
      if (forbiddenGoolFlags.contains(lower) || lower.contains('gool')) {
        throw StateError('Forbidden --gool flag detected in Aether args: $arg');
      }
    }
  }
}
