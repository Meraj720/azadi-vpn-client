import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/vpn/aether_launch_config.dart';
import 'package:azadi_vpn/core/vpn/aether_quick_reconnect_manager.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/smart_connect_engine.dart';
import 'package:azadi_vpn/core/vpn/socks5_health_prober.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/windows/windows_service_pipe_client.dart';
import 'package:azadi_vpn/platform/windows/windows_system_proxy_manager.dart';
import 'package:azadi_vpn/platform/windows/windows_vpn_engine_adapter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _FakeAndroidBridge extends AndroidVpnBridge {
  final StreamController<AndroidVpnStatusEvent> statusController =
      StreamController<AndroidVpnStatusEvent>.broadcast();
  final List<Map<String, Object?>> connectCalls = <Map<String, Object?>>[];
  int invalidateCalls = 0;
  bool shouldFailConnect = false;
  bool warmCacheExists = false;

  @override
  Future<bool> hasAetherQuickReconnectCache() async => warmCacheExists;

  @override
  Stream<AndroidVpnStatusEvent> get statusEvents => statusController.stream;

  @override
  Future<bool> hasVpnPermission() async => true;

  @override
  Future<bool> requestPostNotificationsIfNeeded() async => true;

  @override
  Future<int> getAndroidSdkInt() async => 34;

  @override
  Future<AndroidPreparedRuleSets> prepareRuleSets() async {
    return const AndroidPreparedRuleSets(
      geoipIrPath: '/data/rules/geoip-ir.srs',
      geositeIrPath: '/data/rules/geosite-ir.srs',
      dataDir: '/data/rules',
    );
  }

  @override
  Future<int> invalidateAetherCache() async {
    invalidateCalls++;
    return 1;
  }

  @override
  Future<AndroidCoreConnectResult> connectCore({
    required String engineKey,
    required String singboxConfigJson,
    required String hevSocks5Yaml,
    required int socksPort,
    required int mtu,
    required int connectTimeoutMs,
    required int probeTimeoutMs,
    required bool smartRouteEnabled,
    bool allowIpv6 = false,
    String aetherProtocol = 'masque_auto',
    String exitCountryCode = 'auto',
    String scanMode = 'turbo',
    String dpiNoise = 'firewall',
    bool tlsFragmentEnabled = false,
    String tlsFragmentSize = '8-16',
    String tlsFragmentDelay = '2-10',
    bool echEnabled = false,
    String ipPreference = 'v4',
    String upstreamProxyUrl = '',
    String preferredMasqueVariant = 'quic',
    bool forceGatewayRescan = false,
    String masqueSni = 'www.cloudflare.com',
    bool enableQuicV2Opener = true,
    bool enableH2Fallback = true,
    bool enableNoize = true,
    bool quickReconnect = true,
    String? cleanWarpEndpoint,
    bool splitTunnelingEnabled = false,
    String splitTunnelingMode = 'bypass',
    List<String> splitTunnelingApps = const <String>[],
  }) async {
    connectCalls.add(<String, Object?>{
      'engineKey': engineKey,
      'mtu': mtu,
      'connectTimeoutMs': connectTimeoutMs,
      'aetherProtocol': aetherProtocol,
      'masqueSni': masqueSni,
      'enableQuicV2Opener': enableQuicV2Opener,
      'enableH2Fallback': enableH2Fallback,
      'enableNoize': enableNoize,
      'quickReconnect': quickReconnect,
      'tlsFragmentEnabled': tlsFragmentEnabled,
      'tlsFragmentSize': tlsFragmentSize,
      'tlsFragmentDelay': tlsFragmentDelay,
      'forceGatewayRescan': forceGatewayRescan,
    });
    statusController.add(
      const AndroidVpnStatusEvent(
        status: 'connecting',
        engineKey: 'aether_masque',
        transportLabel: 'Aether MASQUE',
        warpStage: 'scanning_endpoints',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    if (shouldFailConnect) {
      throw const AndroidVpnBridgeException(
        code: 'PROBE_TIMEOUT',
        message: 'Simulated handshake timeout',
      );
    }
    return AndroidCoreConnectResult(
      engineKey: engineKey,
      transportLabel: 'Aether MASQUE',
      latencyMs: 38,
      activeVariant: 'quic',
    );
  }
}

class _FakePipeClient extends WindowsServicePipeClient {
  final List<Map<String, Object?>> commands = <Map<String, Object?>>[];

  @override
  Future<bool> isPipeAvailable() async => true;

  @override
  Future<bool> ensureServiceReady({bool allowElevationPrompt = true}) async => true;

  @override
  Future<WindowsServiceResponse?> tryPing({bool quickProbe = false}) async {
    return const WindowsServiceResponse(
      ok: true,
      status: 'connected',
      serviceMode: true,
      reconnecting: false,
      uptimeSec: 1,
      socksPort: 18190,
      hasQuickReconnectCache: true,
    );
  }

  bool failStartCore = false;

  @override
  Future<WindowsServiceResponse> sendCommand(
    Map<String, Object?> payload, {
    int notFoundRetries = 4,
  }) async {
    commands.add(payload);
    if (failStartCore && payload['op'] == 'start_core') {
      return const WindowsServiceResponse(
        ok: false,
        status: 'error',
        errorCode: 'PROBE_TIMEOUT',
        serviceMode: true,
        reconnecting: false,
        uptimeSec: 0,
        socksPort: 18190,
      );
    }
    return const WindowsServiceResponse(
      ok: true,
      status: 'connected',
      serviceMode: true,
      reconnecting: false,
      uptimeSec: 1,
      socksPort: 18190,
    );
  }
}

class _NoopProxyManager extends WindowsSystemProxyManager {
  @override
  Future<void> clearStaleAzadiProxyIfMatching({required int port}) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase M6.5-B — Aether v2.4.0+ Integration, warp_profile & --gool Guardrail', () {
    test('AetherLaunchBuilder maps warp_profile dynamically to Aether flags and MTU', () {
      const defaultSettings = AppSettings();
      const profile = WarpProfileConfig(
        engine: 'aether',
        minVersion: '2.4.0',
        masqueSni: 'edge-sni.example.com',
        enableQuicV2Opener: true,
        enableH2Fallback: true,
        enableNoize: true,
        fragment: TlsFragmentSpec(
          enabled: true,
          length: '10-30',
          intervalMs: '10-20',
        ),
        mtu: 1340,
        quickReconnect: true,
        gool: false,
      );

      final quicArgs = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: defaultSettings,
        warpProfile: profile,
        socksPort: 18190,
        configFilePath: r'C:\runtime\aether-masque.toml',
        masqueVariant: 'quic',
      );
      expect(quicArgs, contains('--masque'));
      expect(quicArgs, isNot(contains('--h2')));
      expect(quicArgs, containsAllInOrder(<String>['--masque-sni', 'edge-sni.example.com']));
      expect(quicArgs, containsAllInOrder(<String>['--opener', 'quic-v2']));
      expect(quicArgs, containsAllInOrder(<String>['--noize', 'firewall']));
      expect(quicArgs, contains('--fragment'));
      expect(quicArgs, containsAllInOrder(<String>['--fragment-size', '10-30']));
      expect(quicArgs, containsAllInOrder(<String>['--fragment-delay', '10-20']));
      expect(quicArgs, contains('--quick-reconnect'));
      expect(
        AetherLaunchBuilder.resolveEffectiveMtu(
          settings: defaultSettings,
          warpProfile: profile,
        ),
        1340,
      );

      // TCP 443 --h2 primary path: must NOT emit --noize (QUIC/HTTP3-only) and
      // must start unfragmented unless tlsFragmentEnabled is forced or variant is h2_frag.
      final h2Args = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: defaultSettings,
        warpProfile: profile,
        socksPort: 18190,
        configFilePath: r'C:\runtime\aether-masque.toml',
        masqueVariant: 'h2',
      );
      expect(h2Args, containsAllInOrder(<String>['--masque', '--h2']));
      expect(h2Args, isNot(contains('--noize')));
      expect(h2Args, isNot(contains('--fragment')));
      expect(h2Args, isNot(contains('--opener')));
      expect(h2Args, containsAllInOrder(<String>['--startup-secs', '30']));
      expect(h2Args, containsAllInOrder(<String>['--validate-secs', '10']));

      // h2_frag fallback path: MUST emit --fragment without --noize
      final h2FragArgs = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: defaultSettings,
        warpProfile: profile,
        socksPort: 18190,
        configFilePath: r'C:\runtime\aether-masque.toml',
        masqueVariant: 'h2_frag',
      );
      expect(h2FragArgs, containsAllInOrder(<String>['--masque', '--h2']));
      expect(h2FragArgs, contains('--fragment'));
      expect(h2FragArgs, isNot(contains('--noize')));

      // Default auto variant order starts with fast UDP QUIC -> unfragmented H2 -> fragmented H2
      expect(
        AetherLaunchBuilder.resolveMasqueVariants(
          engine: VpnCoreEngine.aetherMasque,
          protocol: AetherProtocol.masqueAuto,
          warpProfile: profile,
          preferredVariant: defaultSettings.lastSuccessfulMasqueVariant,
        ),
        const <String>['quic', 'h2', 'h2_frag'],
      );
      expect(quicArgs, containsAllInOrder(<String>['--startup-secs', '8']));
      expect(quicArgs, containsAllInOrder(<String>['--validate-secs', '4']));
      // Cold Scan (no warm cache) upgrades default --turbo to --scan balanced for nearest PoP.
      expect(quicArgs, containsAllInOrder(<String>['--scan', 'balanced']));
      expect(quicArgs, isNot(contains('--turbo')));

      final warmQuicArgs = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: defaultSettings,
        warpProfile: profile,
        socksPort: 18190,
        configFilePath: r'C:\runtime\aether-masque.toml',
        masqueVariant: 'quic',
        hasWarmCache: true,
      );
      expect(warmQuicArgs, contains('--quick-reconnect'));
      expect(warmQuicArgs, contains('--turbo'));
      expect(
        AetherLaunchBuilder.resolveVariantWaitBudgetMs(
          protocol: AetherProtocol.masqueAuto,
          variant: 'quic',
          warpProfile: profile,
          isWarmQuickAttempt: false,
        ),
        9000,
      );
      expect(
        AetherLaunchBuilder.resolveVariantWaitBudgetMs(
          protocol: AetherProtocol.masqueAuto,
          variant: 'quic',
          warpProfile: profile,
          isWarmQuickAttempt: true,
        ),
        4500,
      );
      expect(
        WarpProfileConfig.defaultMasqueSniList.startsWith('android.chat.openai.com'),
        isTrue,
      );

      // Multi-SNI comma list normalization
      final parsedMultiSni = WarpProfileConfig.tryParse(<String, Object?>{
        'engine': 'aether',
        'min_version': '2.5.0',
        'masque_sni': ' www.cloudflare.com , nodejs.org , hubspot.com , chatgpt.com ',
        'mtu': 1280,
      });
      expect(parsedMultiSni, isNotNull);
      expect(
        parsedMultiSni!.masqueSni,
        'www.cloudflare.com,nodejs.org,hubspot.com,chatgpt.com',
      );
      final multiSniArgs = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: defaultSettings,
        warpProfile: parsedMultiSni,
        socksPort: 18190,
        configFilePath: r'C:\runtime\aether-masque.toml',
        masqueVariant: 'quic',
      );
      expect(
        multiSniArgs,
        containsAllInOrder(<String>[
          '--masque-sni',
          'www.cloudflare.com,nodejs.org,hubspot.com,chatgpt.com',
        ]),
      );
      expect(
        AetherLaunchBuilder.sanitizeMasqueSni('invalid host; rm -rf /'),
        WarpProfileConfig.defaultMasqueSniList,
      );

      // Remote disabling flags
      const restrictedProfile = WarpProfileConfig(
        masqueSni: 'www.cloudflare.com',
        enableQuicV2Opener: false,
        enableH2Fallback: false,
        enableNoize: false,
        fragment: TlsFragmentSpec(enabled: false),
        mtu: 1280,
        quickReconnect: false,
      );
      expect(
        AetherLaunchBuilder.resolveMasqueVariants(
          engine: VpnCoreEngine.aetherMasque,
          protocol: AetherProtocol.masqueAuto,
          warpProfile: restrictedProfile,
          preferredVariant: 'h2',
        ),
        const <String>['quic'],
      );
      final restrictedArgs = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: defaultSettings,
        warpProfile: restrictedProfile,
        socksPort: 18190,
        configFilePath: r'C:\runtime\aether-masque.toml',
        masqueVariant: 'quic',
      );
      expect(restrictedArgs, contains('--no-quic-v2'));
      expect(restrictedArgs, containsAllInOrder(<String>['--noize', 'off']));
      expect(restrictedArgs, isNot(contains('--fragment')));
      expect(restrictedArgs, contains('--no-quick-reconnect'));
    });

    test(
      'WarpProfileConfig.preferredTransport defaults to quic, supports remote h2 override, and per-network MASQUE memory isolates Wi-Fi vs Cellular',
      () async {
        // 1) Backward compatibility with rev=2026121604 (omits preferred_transport -> 'quic')
        final legacyV2 = WarpProfileConfig.tryParse(<String, Object?>{
          'engine': 'aether',
          'min_version': '2.4.0',
          'masque_sni': 'android.chat.openai.com,openai.com',
          'enable_quic_v2_opener': true,
          'enable_h2_fallback': true,
          'enable_noize': true,
          'mtu': 1280,
          'quick_reconnect': true,
          'gool': false,
        });
        expect(legacyV2, isNotNull);
        expect(legacyV2!.preferredTransport, 'quic');

        // 2) Remote emergency override: preferred_transport='h2' switches chain to H2-first
        final remoteH2 = WarpProfileConfig.tryParse(<String, Object?>{
          'engine': 'aether',
          'min_version': '2.4.0',
          'masque_sni': 'android.chat.openai.com',
          'preferred_transport': 'h2',
          'enable_h2_fallback': true,
          'mtu': 1280,
        });
        expect(remoteH2, isNotNull);
        expect(remoteH2!.preferredTransport, 'h2');
        expect(
          AetherLaunchBuilder.resolvePreferredMasqueVariant(
            warpProfile: remoteH2,
            networkPreferredVariant: 'quic',
            forceGatewayRescan: true,
          ),
          'h2',
        );
        expect(
          AetherLaunchBuilder.resolveMasqueVariants(
            engine: VpnCoreEngine.aetherMasque,
            protocol: AetherProtocol.masqueAuto,
            warpProfile: remoteH2,
            preferredVariant: 'quic',
          ),
          const <String>['h2', 'h2_frag', 'quic'],
        );

        // 3) Per-network MASQUE memory: UDP-blocked Wi-Fi remembers 'h2' while Cellular stays 'quic'
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(prefs);
        final store = SmartConnectMemoryStore(repository: repo);

        await store.recordMasqueVariant('wifi-net-hash', 'h2');
        await store.recordMasqueVariant('cell-net-hash', 'quic');

        expect(store.getMasqueVariant('wifi-net-hash'), 'h2');
        expect(store.getMasqueVariant('cell-net-hash'), 'quic');
        expect(store.getMasqueVariant('brand-new-net'), isNull);

        expect(
          AetherLaunchBuilder.resolvePreferredMasqueVariant(
            warpProfile: legacyV2,
            networkPreferredVariant: store.getMasqueVariant('wifi-net-hash'),
          ),
          'h2',
        );
        expect(
          AetherLaunchBuilder.resolvePreferredMasqueVariant(
            warpProfile: legacyV2,
            networkPreferredVariant: store.getMasqueVariant('cell-net-hash'),
          ),
          'quic',
        );
        expect(
          AetherLaunchBuilder.resolvePreferredMasqueVariant(
            warpProfile: legacyV2,
            networkPreferredVariant: store.getMasqueVariant('brand-new-net'),
          ),
          'quic',
        );
        // On forceGatewayRescan (network switch / manual rescan), starts fresh from 'quic'
        expect(
          AetherLaunchBuilder.resolvePreferredMasqueVariant(
            warpProfile: legacyV2,
            networkPreferredVariant: store.getMasqueVariant('wifi-net-hash'),
            forceGatewayRescan: true,
          ),
          'quic',
        );

        // 4) Android Kotlin & Windows C++ parity contract checks
        final kotlinCore = File(
          'android/app/src/main/kotlin/me/azadivpn/app/vpn/LocalCoreProcessManager.kt',
        ).readAsStringSync();
        expect(kotlinCore, contains('listOf("quic", "h2", "h2_frag")'));
        expect(kotlinCore, contains('if (isWarmQuickAttempt) 4500 else 9000'));
        expect(kotlinCore, contains('listOf("--scan", "balanced")'));
        expect(kotlinCore, contains('if (isFastFailoverQuic) "8" else "30"'));
        expect(kotlinCore, contains('if (isFastFailoverQuic) "4" else "10"'));

        final winRunner =
            File('windows/service/core_runner.cpp').readAsStringSync();
        expect(
          winRunner,
          contains('{MasqueVariant::kQuic, MasqueVariant::kH2, MasqueVariant::kH2Frag}'),
        );
        expect(winRunner, contains('--scan balanced'));
        expect(winRunner, contains('--startup-secs 8'));
        expect(winRunner, contains('is_cold_scan ? 9000 : 4500'));
      },
    );

    test('strictly forbids --gool under any AppSettings or assertNoGoolFlags check', () {
      const goolSettings = AppSettings(aetherProtocol: AetherProtocol.gool);
      expect(
        AetherLaunchBuilder.resolveSafeProtocol(
          engine: VpnCoreEngine.aetherMasque,
          settings: goolSettings,
        ),
        AetherProtocol.masqueAuto,
      );
      final args = AetherLaunchBuilder.buildArgs(
        engine: VpnCoreEngine.aetherMasque,
        settings: goolSettings,
        warpProfile: const WarpProfileConfig(),
        socksPort: 18190,
        configFilePath: '/data/aether-masque.toml',
      );
      expect(args.any((a) => a.toLowerCase().contains('gool')), isFalse);
      expect(
        () => AetherLaunchBuilder.assertNoGoolFlags(<String>['--gool']),
        throwsStateError,
      );
    });

    test('AetherQuickReconnectManager deletes aether-*-lastconn.toml on network change or 2 failures in 5s while preserving identities', () async {
      final tmpDir = await Directory.systemTemp.createTemp('azadi-lastconn-');
      addTearDown(() => tmpDir.delete(recursive: true));

      final identityFile = File('${tmpDir.path}${Platform.pathSeparator}aether-masque.toml');
      final lastConnFile = File('${tmpDir.path}${Platform.pathSeparator}aether-masque-lastconn.toml');
      await identityFile.writeAsString('device_id = "keep-me"');
      await lastConnFile.writeAsString('gateway = "162.159.198.1:443"');

      expect(await AetherQuickReconnectManager.hasLastConnCacheInDir(tmpDir), isTrue);

      var now = DateTime.utc(2026, 12, 13, 14, 0, 0);
      var currentNet = 'wifi-home';
      final manager = AetherQuickReconnectManager(
        nowUtc: () => now,
        networkFingerprintReader: () async => currentNet,
      );

      // Same network -> keeps cache
      expect(
        await manager.prepareBeforeConnect(
          invalidateCache: () => AetherQuickReconnectManager.deleteLastConnCacheInDir(tmpDir),
        ),
        isFalse,
      );
      expect(await lastConnFile.exists(), isTrue);

      // Network/carrier switches -> invalidates lastconn.toml and forces fresh scan, keeps identity
      currentNet = 'cellular-irancell';
      expect(
        await manager.prepareBeforeConnect(
          invalidateCache: () => AetherQuickReconnectManager.deleteLastConnCacheInDir(tmpDir),
        ),
        isTrue,
      );
      expect(await lastConnFile.exists(), isFalse);
      expect(await identityFile.exists(), isTrue);

      // Recreate lastconn.toml; 2 failures spaced 7s apart must NOT trip invalidation
      await lastConnFile.writeAsString('gateway = "162.159.198.2:443"');
      expect(
        await manager.recordHandshakeFailure(
          invalidateCache: () => AetherQuickReconnectManager.deleteLastConnCacheInDir(tmpDir),
        ),
        isFalse,
      );
      now = now.add(const Duration(seconds: 7));
      expect(
        await manager.recordHandshakeFailure(
          invalidateCache: () => AetherQuickReconnectManager.deleteLastConnCacheInDir(tmpDir),
        ),
        isFalse,
      );
      expect(await lastConnFile.exists(), isTrue);

      // 2nd failure within 4s of the previous failure MUST delete lastconn.toml & arm full scan
      now = now.add(const Duration(seconds: 4));
      expect(
        await manager.recordHandshakeFailure(
          invalidateCache: () => AetherQuickReconnectManager.deleteLastConnCacheInDir(tmpDir),
        ),
        isTrue,
      );
      expect(await lastConnFile.exists(), isFalse);
      expect(await identityFile.exists(), isTrue);
      expect(manager.isForceFullScanPending, isTrue);
    });

    test('exposes live WarpConnectionStage transitions via VpnController + AndroidVpnEngineAdapter and preserves .ir Smart Route', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'vpn.disclosureAccepted': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeBridge = _FakeAndroidBridge();
      addTearDown(fakeBridge.statusController.close);

      var currentNet = 'wifi-a';
      var now = DateTime.utc(2026, 12, 13, 14, 0, 0);
      final qrManager = AetherQuickReconnectManager(
        nowUtc: () => now,
        networkFingerprintReader: () async => currentNet,
      );

      final adapter = AndroidVpnEngineAdapter(
        bridge: fakeBridge,
        readSettings: () => const AppSettings(
          vpnDisclosureAccepted: true,
          routeMode: AzadiRouteMode.autoDirect,
        ),
        readRemoteConfig: () => const RemoteConfigPayload(
          schemaVersion: 2,
          revision: 2026121301,
          warpProfile: WarpProfileConfig(
            masqueSni: 'custom-sni.cloudflare.com',
            enableQuicV2Opener: true,
            enableH2Fallback: true,
            enableNoize: true,
            fragment: TlsFragmentSpec(enabled: true, length: '10-30', intervalMs: '10-20'),
            mtu: 1320,
            quickReconnect: true,
          ),
        ),
        quickReconnectManager: qrManager,
      );

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          audioServiceProvider.overrideWithValue(AzadiAudioService(_NoopAudioBridge())),
          vpnEngineAdapterProvider.overrideWithValue(adapter),
        ],
      );
      addTearDown(container.dispose);

      final observedStages = <WarpConnectionStage>[];
      container.listen<VpnSessionState>(
        vpnControllerProvider,
        (_, next) => observedStages.add(next.warpStage),
        fireImmediately: false,
      );

      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
      expect(observedStages, contains(WarpConnectionStage.scanningEndpoints));
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(container.read(vpnControllerProvider).warpStage, WarpConnectionStage.connected);
      expect(fakeBridge.connectCalls.single['masqueSni'], 'custom-sni.cloudflare.com');
      expect(fakeBridge.connectCalls.single['mtu'], 1320);

      // Disconnect -> resets warpStage to none
      await container.read(vpnControllerProvider.notifier).disconnect();
      expect(container.read(vpnControllerProvider).warpStage, WarpConnectionStage.none);

      // Network switch invalidates cache on next connect + 2 failures in 5s triggers invalidation & failed stage
      currentNet = 'lte-b';
      fakeBridge.shouldFailConnect = true;
      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
      expect(fakeBridge.invalidateCalls, 1);
      expect(container.read(vpnControllerProvider).isError, isTrue);
      expect(container.read(vpnControllerProvider).warpStage, WarpConnectionStage.failed);

      now = now.add(const Duration(seconds: 3));
      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
      expect(fakeBridge.invalidateCalls, 2);

      // Verify Smart Route .ir bypass remains intact with warpProfile MTU
      final sbJson = jsonDecode(
        SingBoxConfigBuilder.buildJson(
          const SingBoxConfigInput(
            socksPort: 18190,
            smartRouteEnabled: true,
            geoipIrRulePath: r'C:\rules\geoip-ir.srs',
            geositeIrRulePath: r'C:\rules\geosite-ir.srs',
            mtu: 1320,
          ),
        ),
      ) as Map<String, Object?>;
      final inbounds = sbJson['inbounds'] as List<Object?>;
      expect((inbounds.first as Map)['mtu'], 1320);
      final route = sbJson['route'] as Map<String, Object?>;
      final rules = route['rules'] as List<Object?>;
      expect(
        rules.any((r) => (r as Map)['domain_suffix'] is List && (r['domain_suffix'] as List).contains('.ir')),
        isTrue,
      );
    });

    test('WindowsVpnEngineAdapter forwards warp_profile IPC fields & invalidates service cache on carrier switch', () async {
      final pipe = _FakePipeClient()..failStartCore = true;
      var netFp = 'eth-1';
      final qrManager = AetherQuickReconnectManager(
        networkFingerprintReader: () async => netFp,
      );
      final adapter = WindowsVpnEngineAdapter(
        pipeClient: pipe,
        proxyManager: _NoopProxyManager(),
        readSettings: () => const AppSettings(
          windowsConnectionMode: WindowsConnectionMode.tun,
          routeMode: AzadiRouteMode.autoDirect,
        ),
        readRemoteConfig: () => const RemoteConfigPayload(
          schemaVersion: 2,
          revision: 2026121301,
          warpProfile: WarpProfileConfig(
            masqueSni: 'win-sni.cloudflare.com',
            enableQuicV2Opener: true,
            enableH2Fallback: true,
            enableNoize: true,
            mtu: 1300,
            quickReconnect: true,
          ),
        ),
        quickReconnectManager: qrManager,
      );

      // Prime first fingerprint, then simulate network switch
      await qrManager.prepareBeforeConnect(invalidateCache: () async {});
      netFp = 'wifi-2';

      // Trigger connect (fails on loopback probe in test env, after sending start_core IPC)
      try {
        await adapter.connect();
      } on Object {
        // Expected in unit test without live aether.exe/service
      }

      expect(pipe.commands.any((c) => c['op'] == 'invalidate_aether_cache'), isTrue);
      final startCoreCmd = pipe.commands.firstWhere((c) => c['op'] == 'start_core');
      expect(startCoreCmd['masqueSni'], 'win-sni.cloudflare.com');
      expect(startCoreCmd['enableQuicV2Opener'], isTrue);
      expect(startCoreCmd['enableH2Fallback'], isTrue);
      expect(startCoreCmd['enableNoize'], isTrue);
      expect(startCoreCmd['noQuickReconnect'], isTrue);
      expect(startCoreCmd['aetherProtocol'], isNot('gool'));
    });

    test('SmartConnect enforces 20s cold-start WARP budget when no lastconn.toml exists on disk', () async {
      final fakeBridge = _FakeAndroidBridge()..warmCacheExists = false;
      addTearDown(fakeBridge.statusController.close);
      final adapter = AndroidVpnEngineAdapter(
        bridge: fakeBridge,
        readSettings: () => const AppSettings(
          vpnDisclosureAccepted: true,
          routeMode: AzadiRouteMode.smartConnect,
        ),
        readRemoteConfig: () => const RemoteConfigPayload(
          schemaVersion: 2,
          revision: 2026121301,
          warpProfile: WarpProfileConfig(quickReconnect: true),
        ),
      );

      await adapter.connect();
      expect(fakeBridge.connectCalls.first['connectTimeoutMs'], 20000);

      // Once a real lastconn.toml exists on disk, Smart Connect switches WARP to 4.5s budget
      fakeBridge.warmCacheExists = true;
      fakeBridge.connectCalls.clear();
      await adapter.connect();
      expect(fakeBridge.connectCalls.first['connectTimeoutMs'], 4500);
    });

    test('Socks5HealthProber strictly uses ATYP=0x03 (remote DNS) and records exact SOCKS5 failure diagnostic', () async {
      final observedAtyp = <int>[];
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      final sub = server.listen((client) async {
        final buf = <int>[];
        var repliedGreeting = false;
        client.listen((chunk) async {
          buf.addAll(chunk);
          if (!repliedGreeting && buf.length >= 3) {
            repliedGreeting = true;
            client.add(const <int>[0x05, 0x00]);
            await client.flush();
          } else if (repliedGreeting && buf.length >= 8) {
            observedAtyp.add(buf[6]); // VER(0) CMD(1) RSV(2) VER2(3).. greeting(3 bytes) + CONNECT: VER(3) CMD(4) RSV(5) ATYP(6)
            client.add(const <int>[0x05, 0x01, 0x00, 0x01, 0, 0, 0, 0, 0, 0]);
            await client.flush();
            await client.close();
          }
        });
      });
      addTearDown(sub.cancel);

      Socks5HealthProber.clearLastFailureDiagnostic();
      final res = await Socks5HealthProber.probeViaSocks5(
        socksPort: server.port,
        probeUrls: const <String>['https://cp.cloudflare.com/generate_204'],
        timeoutMs: 2500,
      );
      expect(res, isNull);
      expect(observedAtyp, <int>[0x03]);
      expect(
        Socks5HealthProber.lastFailureDiagnostic,
        contains('socks5_connect_rep=0x01(general_failure)'),
      );
    });
  });
}
