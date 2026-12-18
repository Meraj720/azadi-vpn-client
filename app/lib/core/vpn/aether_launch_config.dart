import 'dart:async';
import 'dart:io';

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

  /// Parallel TLS pre-probe across comma-separated SNI candidates against a
  /// WARP MASQUE edge (`162.159.198.2:443`), selecting the highest-priority SNI
  /// whose ClientHello completes without reset/stall (matching ArmanVPN `sni.go`).
  /// Falls back to the sanitized CSV if probing cannot isolate a single winner.
  static Future<String> pickPreferredWorkingSni(
    String rawSniCsv, {
    String gatewayHost = '162.159.198.2',
    int gatewayPort = 443,
    Duration timeout = const Duration(milliseconds: 3500),
    Duration preferEarlyWait = const Duration(milliseconds: 1200),
  }) async {
    final normalized = sanitizeMasqueSni(rawSniCsv);
    final candidates = normalized.split(',').take(8).toList(growable: false);
    if (candidates.length <= 1 || Platform.environment.containsKey('FLUTTER_TEST')) {
      return normalized;
    }

    final winners = List<bool?>.filled(candidates.length, null);
    final completer = Completer<String>();
    var settledCount = 0;
    Timer? preferTimer;

    void finish(String value) {
      preferTimer?.cancel();
      if (!completer.isCompleted) {
        completer.complete(value);
      }
    }

    final totalTimer = Timer(timeout, () {
      for (var i = 0; i < candidates.length; i++) {
        if (winners[i] == true) {
          finish(candidates[i]);
          return;
        }
      }
      finish(normalized);
    });

    Future<void> probeOne(int index, String sni) async {
      Socket? raw;
      SecureSocket? tls;
      try {
        raw = await Socket.connect(
          gatewayHost,
          gatewayPort,
          timeout: const Duration(milliseconds: 2500),
        );
        tls = await SecureSocket.secure(
          raw,
          host: sni,
          supportedProtocols: const <String>['h2'],
          onBadCertificate: (_) => true,
        ).timeout(const Duration(milliseconds: 2500));
        winners[index] = true;
      } on Object {
        winners[index] = false;
      } finally {
        try {
          await tls?.close();
        } on Object {
          // Ignore close errors cleanly.
        }
        try {
          raw?.destroy();
        } on Object {
          // Ignore close errors cleanly.
        }
      }

      if (completer.isCompleted) return;
      settledCount++;

      for (var i = 0; i < candidates.length; i++) {
        if (winners[i] == null) break;
        if (winners[i] == true) {
          finish(candidates[i]);
          return;
        }
      }

      if (winners[index] == true && preferTimer == null) {
        preferTimer = Timer(preferEarlyWait, () {
          for (var i = 0; i < candidates.length; i++) {
            if (winners[i] == true) {
              finish(candidates[i]);
              return;
            }
          }
          finish(normalized);
        });
      }

      if (settledCount >= candidates.length) {
        for (var i = 0; i < candidates.length; i++) {
          if (winners[i] == true) {
            finish(candidates[i]);
            return;
          }
        }
        finish(normalized);
      }
    }

    for (var i = 0; i < candidates.length; i++) {
      unawaited(probeOne(i, candidates[i]));
    }

    try {
      return await completer.future;
    } finally {
      totalTimer.cancel();
      preferTimer?.cancel();
    }
  }

  /// Resolves effective TUN MTU (`1280..1400`), applying `warp_profile.mtu`
  /// when user MTU is at default (`1280`) or clamping user preference to avoid
  /// outer encapsulation fragmentation (`1500` causes stalls over TUN+VLESS/MASQUE).
  static int resolveEffectiveMtu({
    required AppSettings settings,
    required WarpProfileConfig warpProfile,
  }) {
    final profileMtu = warpProfile.mtu.clamp(1280, 1400);
    if (settings.customMtu == 1280) {
      return profileMtu;
    }
    return settings.customMtu.clamp(1280, 1400);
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

  /// Resolves the preferred MASQUE carrier (`quic` | `h2` | `h2_frag`) for the
  /// current network:
  /// 1. When `enableH2Fallback` is false -> strictly `'quic'`.
  /// 2. When remote `warpProfile.preferredTransport == 'h2'` -> `'h2'` (emergency override).
  /// 3. On `forceGatewayRescan` (network/carrier switch or manual rescan) -> `'quic'`.
  /// 4. Per-network memorized winner (`networkPreferredVariant`) if available.
  /// 5. Otherwise `warpProfile.preferredTransport` (defaults to `'quic'`).
  static String resolvePreferredMasqueVariant({
    required WarpProfileConfig warpProfile,
    String? networkPreferredVariant,
    bool forceGatewayRescan = false,
  }) {
    if (!warpProfile.enableH2Fallback) {
      return 'quic';
    }
    if (warpProfile.preferredTransport == 'h2') {
      return 'h2';
    }
    if (forceGatewayRescan) {
      return 'quic';
    }
    final normalizedNet = networkPreferredVariant?.trim().toLowerCase() ?? '';
    if (normalizedNet == 'quic' ||
        normalizedNet == 'h2' ||
        normalizedNet == 'h2_frag') {
      return normalizedNet;
    }
    return WarpProfileConfig.normalizePreferredTransport(
      warpProfile.preferredTransport,
    );
  }

  /// Resolves the per-variant startup/scan wait budget in milliseconds.
  /// Auto-MASQUE `quic` gets a tight `~9s` Cold Start (`4.5s` Warm) budget so
  /// UDP-open networks connect at full speed while UDP-blocked ISPs fall back
  /// rapidly to TCP HTTP/2 (`h2`) without 30s stalls.
  static int resolveVariantWaitBudgetMs({
    required AetherProtocol protocol,
    required String variant,
    required WarpProfileConfig warpProfile,
    required bool isWarmQuickAttempt,
    int connectTimeoutMs = 20000,
  }) {
    final safeProto =
        protocol == AetherProtocol.gool ? AetherProtocol.masqueAuto : protocol;
    if (safeProto == AetherProtocol.mim) {
      return 40000;
    }
    if (safeProto == AetherProtocol.wireguard) {
      return connectTimeoutMs.clamp(12000, 32000);
    }
    if (variant == 'quic' &&
        safeProto == AetherProtocol.masqueAuto &&
        warpProfile.enableH2Fallback) {
      return isWarmQuickAttempt ? 4500 : 9000;
    }
    final baseWaitMs = switch (variant) {
      'h2_frag' => 40000,
      'h2' => 35000,
      _ => 30000,
    };
    if (isWarmQuickAttempt && connectTimeoutMs <= 20000) {
      return baseWaitMs.clamp(4500, connectTimeoutMs);
    }
    return baseWaitMs;
  }

  /// Computes the MASQUE fallback chain honoring `warpProfile.enableH2Fallback`
  /// and `warpProfile.preferredTransport`.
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

    // masqueAuto: prefer fast UDP HTTP/3 QUIC first (lowest latency & no TCP-over-TCP),
    // falling back rapidly to unfragmented TCP HTTP/2 -> fragmented HTTP/2, unless
    // remote `warp_profile.preferred_transport == 'h2'` or per-network memory selects H2.
    if (!warpProfile.enableH2Fallback) {
      return const <String>['quic'];
    }
    final effectivePref = warpProfile.preferredTransport == 'h2' &&
            preferredVariant != 'h2_frag'
        ? 'h2'
        : preferredVariant;
    return switch (effectivePref) {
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
    bool hasWarmCache = false,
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

    // Keep clean HTTP/2 unfragmented on first pass; fragment only on explicit
    // user toggle, `h2_frag` fallback, or WARP API calls under QUIC.
    final useFragment = !isWireguard &&
        (settings.tlsFragmentEnabled ||
            masqueVariant == 'h2_frag' ||
            (!useH2 && warpProfile.fragment.enabled));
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

    final useQuickReconnect = warpProfile.quickReconnect &&
        !forceFullScan &&
        masqueVariant != 'h2_frag';
    final isColdScan = !useQuickReconnect || !hasWarmCache;

    // On Cold Scan (no lastconn.toml or forced rescan), upgrade default `--turbo`
    // ("stop at first answer") to `--scan balanced` ("collect a few, keep the fastest")
    // so Aether locks onto the lowest-RTT nearest PoP (e.g. Dubai/Fujairah) and caches it.
    final scanArgs = settings.aetherScanMode == AetherScanMode.turbo
        ? (isColdScan
            ? const <String>['--scan', 'balanced']
            : const <String>['--turbo'])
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

    final isFastFailoverQuic = !isWireguard &&
        !useH2 &&
        effProto == AetherProtocol.masqueAuto &&
        warpProfile.enableH2Fallback;
    final startupSecs = isFastFailoverQuic ? '8' : '30';
    final validateSecs = isFastFailoverQuic ? '4' : '10';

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
