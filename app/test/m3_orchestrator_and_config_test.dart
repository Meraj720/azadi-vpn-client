import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/constants/endpoint_constants.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/telemetry/live_traffic_monitor.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/geo_rules_updater_service.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/socks5_health_prober.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/windows/windows_apps_scanner.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_settings_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/shared/split_tunneling_dialog.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:azadi_vpn/ui/widgets/connect_button/azadi_connect_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAudioBridge extends PlatformAudioBridge {
  final List<AzadiSoundEffect> played = [];

  @override
  Future<bool> play(AzadiSoundEffect effect) async {
    played.add(effect);
    return true;
  }

  @override
  Future<void> dispose() async {}
}

class _FakeAndroidVpnBridge extends AndroidVpnBridge {
  bool permissionGranted = true;
  bool prepareCalled = false;
  bool vpnSettingsOpened = false;
  int sdkInt = 35;
  int disconnectCalls = 0;
  AndroidVpnStatusEvent? liveStatus;
  final List<String> connectedEngineKeys = [];
  final List<Map<String, Object?>> connectCalls = [];
  List<AndroidInstalledApp> installedApps = const <AndroidInstalledApp>[
    AndroidInstalledApp(
      packageName: 'com.whatsapp',
      appName: 'WhatsApp',
      isSystemApp: false,
    ),
    AndroidInstalledApp(
      packageName: 'org.telegram.messenger',
      appName: 'Telegram',
      isSystemApp: false,
    ),
    AndroidInstalledApp(
      packageName: 'com.android.settings',
      appName: 'Settings',
      isSystemApp: true,
    ),
  ];
  final StreamController<AndroidVpnStatusEvent> eventsController =
      StreamController<AndroidVpnStatusEvent>.broadcast();

  @override
  Stream<AndroidVpnStatusEvent> get statusEvents => eventsController.stream;

  @override
  Future<int> getAndroidSdkInt() async => sdkInt;

  @override
  Future<bool> hasVpnPermission() async => permissionGranted;

  @override
  Future<bool> requestVpnPermission() async {
    prepareCalled = true;
    return permissionGranted;
  }

  @override
  Future<bool> requestPostNotificationsIfNeeded() async => true;

  @override
  Future<void> openAndroidVpnSettings() async {
    vpnSettingsOpened = true;
  }

  @override
  Future<List<AndroidInstalledApp>> getInstalledApps({
    bool forceRefresh = false,
  }) async {
    return installedApps;
  }

  @override
  Future<Map<String, Uint8List>> loadAppIconsPng(
    List<String> packageNames,
  ) async {
    final samplePng = WindowsAppsScanner.encodeRgbaToPng(
      Uint8List.fromList(<int>[
        20, 184, 166, 255, 255, 255, 255, 255, //
        17, 28, 53, 255, 0, 0, 0, 0, //
      ]),
      2,
      2,
    );
    return <String, Uint8List>{
      for (final p in packageNames) p.toLowerCase(): samplePng,
    };
  }

  @override
  Future<int> invalidateAetherCache() async => 0;

  @override
  Future<bool> hasAetherQuickReconnectCache() async => false;

  @override
  Future<AndroidPreparedRuleSets> prepareRuleSets() async {
    return const AndroidPreparedRuleSets(
      geoipIrPath: '/data/user/0/me.azadivpn.app/files/rules/geoip-ir.srs',
      geositeIrPath: '/data/user/0/me.azadivpn.app/files/rules/geosite-ir.srs',
      dataDir: '/data/user/0/me.azadivpn.app/files',
    );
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
    connectedEngineKeys.add(engineKey);
    connectCalls.add(<String, Object?>{
      'engineKey': engineKey,
      'singboxConfigJson': singboxConfigJson,
      'mtu': mtu,
      'allowIpv6': allowIpv6,
      'aetherProtocol': aetherProtocol,
      'scanMode': scanMode,
      'dpiNoise': dpiNoise,
      'tlsFragmentEnabled': tlsFragmentEnabled,
      'echEnabled': echEnabled,
      'ipPreference': ipPreference,
      'preferredMasqueVariant': preferredMasqueVariant,
      'forceGatewayRescan': forceGatewayRescan,
      'splitTunnelingEnabled': splitTunnelingEnabled,
      'splitTunnelingMode': splitTunnelingMode,
      'splitTunnelingApps': splitTunnelingApps,
    });
    return AndroidCoreConnectResult(
      engineKey: engineKey,
      transportLabel:
          engineKey == 'global_reality' ? 'VLESS + Reality' : 'Aether MASQUE',
      latencyMs: 52,
      activeVariant: engineKey == 'aether_masque' ? 'h2' : null,
      clashApiPort: 18290,
      loopbackProxyPort: 18192,
    );
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  @override
  Future<AndroidVpnStatusEvent?> getVpnStatus() async =>
      liveStatus ?? const AndroidVpnStatusEvent(status: 'idle');

  void dispose() {
    eventsController.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SingBoxConfigBuilder & Smart Route', () {
    test('builds sing-box 1.14+ JSON with DNS/IPv6 leak guard & Smart Route',
        () {
      final raw = SingBoxConfigBuilder.buildJson(
        const SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: true,
          geoipIrRulePath: '/files/rules/geoip-ir.srs',
          geositeIrRulePath: '/files/rules/geosite-ir.srs',
          allowIpv6: false,
          mtu: 1280,
        ),
      );

      final parsed = jsonDecode(raw) as Map<String, dynamic>;
      final dns = parsed['dns'] as Map<String, dynamic>;
      expect(dns['strategy'], 'ipv4_only');
      expect(dns['final'], 'dns-remote');
      final dnsServers = dns['servers'] as List<dynamic>;
      expect(dnsServers.first['type'], 'https');
      expect(dnsServers.first['detour'], 'proxy');
      expect(dnsServers.length, 2);

      final route = parsed['route'] as Map<String, dynamic>;
      final ruleSets = route['rule_set'] as List<dynamic>;
      expect(ruleSets.length, 2);
      final rules = route['rules'] as List<dynamic>;
      expect(
        rules.any((r) => (r as Map)['ip_version'] == 6 && r['action'] == 'reject'),
        isTrue,
      );
      expect(
        rules.any((r) =>
            (r as Map)['rule_set'] != null && r['outbound'] == 'direct'),
        isTrue,
      );
    });

    test('omits Iran rule-sets cleanly when Smart Route is disabled', () {
      final map = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: false,
          geoipIrRulePath: '/files/rules/geoip-ir.srs',
          geositeIrRulePath: '/files/rules/geosite-ir.srs',
          allowIpv6: true,
        ),
      );
      final route = map['route'] as Map<String, dynamic>;
      expect(route.containsKey('rule_set'), isFalse);
      final dns = map['dns'] as Map<String, dynamic>;
      expect(dns['strategy'], 'prefer_ipv4');
      expect((dns['servers'] as List).length, 1);

      final yaml = SingBoxConfigBuilder.buildHevSocks5Yaml(socksPort: 18190);
      expect(yaml, contains('port: 18190'));
      expect(yaml, contains('ipv4: 172.19.0.1'));
    });

    test('builds VLESS + XTLS-Vision + Reality outbound schema cleanly', () {
      final node = EmergencyRescueNode.tryParse(
        const <String, Object?>{
          'id': 'global-test-1',
          'country': 'DE',
          'server': '203.0.113.42',
          'server_port': 443,
          'uuid': '11111111-2222-4333-8444-555555555555',
          'flow': 'xtls-rprx-vision',
          'sni': 'www.microsoft.com',
          'public_key': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          'short_id': 'ab12cd34',
          'fingerprint': 'chrome',
        },
        fallbackId: 'global-1',
        allowedTypes: const <String>{'vless'},
      );
      expect(node, isNotNull);
      expect(node!.isVlessReality, isTrue);
      expect(node.countryCode, 'DE');

      final built = SingBoxConfigBuilder.buildMap(
        SingBoxConfigInput(
          emergencyNode: node,
          smartRouteEnabled: true,
          geoipIrRulePath: '/rules/geoip-ir.srs',
          geositeIrRulePath: '/rules/geosite-ir.srs',
        ),
      );
      final outbounds = built['outbounds'] as List<Object?>;
      final proxy = outbounds.first as Map<String, Object?>;
      expect(proxy['type'], 'vless');
      expect(proxy['flow'], 'xtls-rprx-vision');
      final tls = proxy['tls'] as Map<String, Object?>;
      expect(tls['enabled'], isTrue);
      expect(tls['server_name'], 'www.microsoft.com');
      final utls = tls['utls'] as Map<String, Object?>;
      expect(utls['fingerprint'], 'chrome');
      final reality = tls['reality'] as Map<String, Object?>;
      expect(reality['enabled'], isTrue);
      expect(reality['short_id'], 'ab12cd34');
    });

    test('validates Split Tunneling process, domain, and IP/CIDR inputs strictly',
        () {
      expect(VpnOptionValidators.normalizeProcessName('chrome.exe'), 'chrome.exe');
      expect(
        VpnOptionValidators.normalizeProcessName('Telegram.EXE'),
        'Telegram.exe',
      );
      expect(
        VpnOptionValidators.normalizeProcessName(r'C:\Temp\Telegram.EXE'),
        isNull,
      );
      expect(VpnOptionValidators.normalizeProcessName('aether.exe'), isNull);
      expect(VpnOptionValidators.normalizeProcessName('bad;cmd.exe'), isNull);
      expect(VpnOptionValidators.normalizeProcessName('notexe.txt'), isNull);

      expect(
        VpnOptionValidators.normalizeDomainRule('https://Example.COM/path'),
        'example.com',
      );
      expect(VpnOptionValidators.normalizeDomainRule('.ir'), '.ir');
      expect(VpnOptionValidators.normalizeDomainRule('192.168.1.50'), isNull);
      expect(VpnOptionValidators.normalizeDomainRule('bad domain'), isNull);

      expect(
        VpnOptionValidators.normalizeIpCidrRule('192.168.1.50'),
        '192.168.1.50',
      );
      expect(VpnOptionValidators.normalizeIpCidrRule('10.0.0.0/8'), '10.0.0.0/8');
      expect(VpnOptionValidators.normalizeIpCidrRule('256.1.1.1'), isNull);
      expect(VpnOptionValidators.normalizeIpCidrRule('10.0.0.0/33'), isNull);
    });

    test('builds Split Tunneling bypass mode sing-box config cleanly', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      await repo.saveSplitTunnelingEnabled(true);
      await repo.saveSplitTunnelingMode('bypass');
      await repo.saveSplitTunnelingApps(['chrome.exe', 'bad/path.exe', 'aether.exe']);
      await repo.saveSplitTunnelingDomains(['example.com', '.ir', '192.168.1.1']);
      await repo.saveSplitTunnelingIps(['192.168.1.50', '10.0.0.0/8', '999.1.1.1']);

      final loaded = repo.load();
      expect(loaded.splitTunnelingEnabled, isTrue);
      expect(loaded.splitTunnelingMode, 'bypass');
      expect(loaded.splitTunnelingApps, ['chrome.exe']);
      expect(loaded.splitTunnelingDomains, ['example.com', '.ir']);
      expect(loaded.splitTunnelingIps, ['192.168.1.50', '10.0.0.0/8']);

      final map = SingBoxConfigBuilder.buildMap(
        SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: true,
          geoipIrRulePath: '/files/rules/geoip-ir.srs',
          geositeIrRulePath: '/files/rules/geosite-ir.srs',
          processNamesBypass: const ['aether.exe', 'AzadiVpnService.exe', 'sing-box.exe'],
          splitTunnelingEnabled: loaded.splitTunnelingEnabled,
          splitTunnelingMode: loaded.splitTunnelingMode,
          splitTunnelingApps: loaded.splitTunnelingApps,
          splitTunnelingDomains: loaded.splitTunnelingDomains,
          splitTunnelingIps: loaded.splitTunnelingIps,
        ),
      );

      final dns = map['dns'] as Map<String, Object?>;
      expect(dns['final'], 'dns-remote');
      final dnsRules = (dns['rules'] as List).cast<Map<String, Object?>>();
      expect(
        dnsRules.any((r) =>
            r['server'] == 'dns-direct' &&
            (r['domain_suffix'] as List?)?.contains('example.com') == true),
        isTrue,
      );

      final route = map['route'] as Map<String, Object?>;
      expect(route['final'], 'proxy');
      final rules = (route['rules'] as List).cast<Map<String, Object?>>();
      expect(
        rules.any((r) =>
            r['outbound'] == 'direct' &&
            (r['process_name'] as List?)?.contains('chrome.exe') == true),
        isTrue,
      );
      expect(
        rules.any((r) =>
            r['outbound'] == 'direct' &&
            (r['domain_suffix'] as List?)?.contains('example.com') == true),
        isTrue,
      );
      expect(
        rules.any((r) =>
            r['outbound'] == 'direct' &&
            (r['ip_cidr'] as List?)?.contains('192.168.1.50/32') == true &&
            (r['ip_cidr'] as List?)?.contains('10.0.0.0/8') == true),
        isTrue,
      );
    });

    test('builds Split Tunneling only mode sing-box config with direct final',
        () {
      final map = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: true,
          geoipIrRulePath: '/files/rules/geoip-ir.srs',
          geositeIrRulePath: '/files/rules/geosite-ir.srs',
          processNamesBypass: ['aether.exe', 'AzadiVpnService.exe', 'sing-box.exe'],
          splitTunnelingEnabled: true,
          splitTunnelingMode: 'only',
          splitTunnelingApps: ['telegram.exe'],
          splitTunnelingDomains: ['example.org'],
          splitTunnelingIps: ['192.168.1.50', '10.0.0.0/8'],
        ),
      );

      final dns = map['dns'] as Map<String, Object?>;
      expect(dns['final'], 'dns-direct');
      final dnsRules = (dns['rules'] as List).cast<Map<String, Object?>>();
      expect(
        dnsRules.any((r) =>
            r['server'] == 'dns-remote' &&
            (r['domain_suffix'] as List?)?.contains('example.org') == true),
        isTrue,
      );

      final route = map['route'] as Map<String, Object?>;
      expect(route['final'], 'direct');
      final rules = (route['rules'] as List).cast<Map<String, Object?>>();
      expect(
        rules.any((r) =>
            r['outbound'] == 'direct' &&
            r['ip_is_private'] == true),
        isTrue,
      );
      expect(
        rules.any((r) =>
            r['outbound'] == 'direct' &&
            (r['process_name'] as List?)?.contains('AzadiVpnService.exe') ==
                true),
        isTrue,
      );
      expect(
        rules.any((r) =>
            r['outbound'] == 'proxy' &&
            (r['process_name'] as List?)?.contains('telegram.exe') == true),
        isTrue,
      );
      expect(
        rules.any((r) =>
            r['outbound'] == 'proxy' &&
            (r['domain_suffix'] as List?)?.contains('example.org') == true),
        isTrue,
      );
      expect(
        rules.any((r) =>
            r['outbound'] == 'proxy' &&
            (r['ip_cidr'] as List?)?.contains('192.168.1.50/32') == true),
        isTrue,
      );
    });

    test('toggles ip_is_private rule when splitTunnelingExcludeLan is false',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      expect(repo.load().splitTunnelingExcludeLan, isTrue);

      await repo.saveSplitTunnelingExcludeLan(false);
      final loaded = repo.load();
      expect(loaded.splitTunnelingExcludeLan, isFalse);

      final bypassMap = SingBoxConfigBuilder.buildMap(
        SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: false,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          splitTunnelingEnabled: true,
          splitTunnelingMode: 'bypass',
          splitTunnelingExcludeLan: loaded.splitTunnelingExcludeLan,
        ),
      );
      final bypassRules =
          ((bypassMap['route'] as Map<String, Object?>)['rules'] as List)
              .cast<Map<String, Object?>>();
      expect(bypassRules.any((r) => r['ip_is_private'] == true), isFalse);

      final onlyMap = SingBoxConfigBuilder.buildMap(
        SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: false,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          splitTunnelingEnabled: true,
          splitTunnelingMode: 'only',
          splitTunnelingIps: const ['192.168.1.50'],
          splitTunnelingExcludeLan: false,
        ),
      );
      final onlyRules =
          ((onlyMap['route'] as Map<String, Object?>)['rules'] as List)
              .cast<Map<String, Object?>>();
      expect(onlyRules.any((r) => r['ip_is_private'] == true), isFalse);
      expect(
        onlyRules.any((r) =>
            r['outbound'] == 'proxy' &&
            (r['ip_cidr'] as List?)?.contains('192.168.1.50/32') == true),
        isTrue,
      );
    });

    test('WindowsAppsScanner identifies background and windowless services accurately',
        () {
      expect(WindowsAppsScanner.classifyBackgroundService('svchost.exe'), isTrue);
      expect(WindowsAppsScanner.classifyBackgroundService('conhost.exe'), isTrue);
      expect(
        WindowsAppsScanner.classifyBackgroundService('RuntimeBroker.exe'),
        isTrue,
      );
      expect(WindowsAppsScanner.classifyBackgroundService('dllhost.exe'), isTrue);
      expect(
        WindowsAppsScanner.classifyBackgroundService('SearchHost.exe'),
        isTrue,
      );
      expect(WindowsAppsScanner.classifyBackgroundService('adskflex.exe'), isTrue);
      expect(
        WindowsAppsScanner.classifyBackgroundService('AdskAccessService.exe'),
        isTrue,
      );
      expect(
        WindowsAppsScanner.classifyBackgroundService('GoogleUpdater.exe'),
        isTrue,
      );
      expect(
        WindowsAppsScanner.classifyBackgroundService('ChromeHelper.exe'),
        isTrue,
      );
      expect(
        WindowsAppsScanner.classifyBackgroundService(
          'customworker.exe',
          sessionName: 'Services',
          windowTitle: 'N/A',
        ),
        isTrue,
      );

      expect(
        WindowsAppsScanner.classifyBackgroundService(
          'chrome.exe',
          sessionName: 'Console',
          windowTitle: 'New Tab - Google Chrome',
        ),
        isFalse,
      );
      expect(
        WindowsAppsScanner.classifyBackgroundService(
          'Discord.exe',
          sessionName: 'Console',
          windowTitle: 'N/A',
        ),
        isFalse,
      );
    });

    test('encodes RGBA icons to valid PNG bytes and extracts Windows .exe icon',
        () async {
      final sampleRgba = Uint8List.fromList(<int>[
        20, 184, 166, 255, 255, 255, 255, 255, //
        17, 28, 53, 255, 0, 0, 0, 0, //
      ]);
      final png = WindowsAppsScanner.encodeRgbaToPng(sampleRgba, 2, 2);
      expect(png.sublist(0, 8), <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(png.length, greaterThan(30));

      if (Platform.isWindows) {
        const notepadPath = r'C:\Windows\System32\notepad.exe';
        if (File(notepadPath).existsSync()) {
          final extracted = await const WindowsAppsScanner().loadAppIconsPng(
            const <String, String>{'notepad.exe': notepadPath},
          );
          final notepadPng = extracted['notepad.exe'];
          expect(notepadPng, isNotNull);
          expect(
            notepadPng!.sublist(0, 8),
            <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
          );
        }

        // Verify native Win32 scan + Start Menu shortcuts completes well under 3s
        // (replacing 15s+ tasklist /V) and returns warm cache immediately.
        const scanner = WindowsAppsScanner();
        final sw = Stopwatch()..start();
        final discovered = await scanner.scanInstalledAndRunningApps(
          forceRefresh: true,
        );
        sw.stop();
        expect(discovered, isNotEmpty);
        expect(sw.elapsedMilliseconds, lessThan(3000));
        expect(scanner.cachedApps, isNotNull);
      }
    });
  });

  group('CoreOrchestrator Fallback Chain', () {
    test('skips API 29+ Aether engines on Android 8/9 (API 26-28) cleanly',
        () {
      final orchestrator = CoreOrchestrator();
      final chainApi28 = orchestrator.buildEligibleChain(
        androidSdkInt: 28,
        emergencyNodes: const [],
      );
      expect(chainApi28, isEmpty);

      final chainApi35 = orchestrator.buildEligibleChain(
        androidSdkInt: 35,
        emergencyNodes: const [],
      );
      expect(chainApi35, [
        VpnCoreEngine.aetherMasque,
        VpnCoreEngine.aetherWireGuard,
      ]);
    });

    test('falls back automatically to Aether WireGuard when MASQUE fails',
        () async {
      final orchestrator = CoreOrchestrator();
      final attempts = <VpnCoreEngine>[];
      final outcome = await orchestrator.connectWithFallback(
        androidSdkInt: 35,
        smartRouteEnabled: true,
        geoipIrRulePath: '/rules/geoip-ir.srs',
        geositeIrRulePath: '/rules/geosite-ir.srs',
        emergencyNodes: const [],
        onAttemptingEngine: attempts.add,
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          if (engine == VpnCoreEngine.aetherWireGuard) {
            return const CoreAttemptOutcome(
              engine: VpnCoreEngine.aetherWireGuard,
              transportLabel: 'Aether WireGuard',
              latencyMs: 120,
            );
          }
          throw Exception('Simulated ISP block on $engine');
        },
      );

      expect(attempts, [
        VpnCoreEngine.aetherMasque,
        VpnCoreEngine.aetherWireGuard,
      ]);
      expect(outcome.engine, VpnCoreEngine.aetherWireGuard);
      expect(outcome.latencyMs, 120);
    });

    test('stops fallback immediately when user cancels in flight', () async {
      final orchestrator = CoreOrchestrator();
      final attempts = <VpnCoreEngine>[];

      await expectLater(
        orchestrator.connectWithFallback(
          androidSdkInt: 35,
          smartRouteEnabled: true,
          geoipIrRulePath: '/rules/geoip-ir.srs',
          geositeIrRulePath: '/rules/geosite-ir.srs',
          emergencyNodes: const [],
          onAttemptingEngine: attempts.add,
          startTransport: ({
            required engine,
            required singboxConfigJson,
            required hevSocks5Yaml,
            required socksPort,
            required mtu,
            required connectTimeoutMs,
          }) async {
            orchestrator.cancel();
            throw Exception('Cancelled during attempt');
          },
        ),
        throwsA(
          isA<VpnOrchestrationAbortException>()
              .having((e) => e.errorCode, 'errorCode', VpnErrorCode.none),
        ),
      );
      expect(attempts, [VpnCoreEngine.aetherMasque]);
    });

    test(
        'Smart Connect tries Turbo first and auto-falls back to Global VLESS+Reality when available',
        () async {
      final configWithGlobal = RemoteConfigPayload.tryParse(<String, Object?>{
        'schema_version': 1,
        'vpn_routing': <String, Object?>{
          'clean_warp_endpoints': <String>['162.159.193.1:443'],
          'global_nodes': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'vps-de-1',
              'country': 'DE',
              'server': '203.0.113.50',
              'server_port': 443,
              'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
              'flow': 'xtls-rprx-vision',
              'sni': 'www.microsoft.com',
              'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
              'short_id': 'a1b2',
            },
          ],
        },
      })!;

      final smartRouting = EffectiveRemoteRouting.resolve(
        settings: const AppSettings(routeMode: AzadiRouteMode.smartConnect),
        remoteConfig: configWithGlobal,
      );
      final smartPlan = await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
        settings: const AppSettings(routeMode: AzadiRouteMode.smartConnect),
        remoteConfig: configWithGlobal,
        routing: smartRouting,
      );
      expect(smartPlan.priorityKeys, <String>['aether_masque', 'global_reality']);
      expect(smartPlan.globalNodes.length, 1);

      final orchestrator = CoreOrchestrator();
      final attempts = <VpnCoreEngine>[];
      final outcome = await orchestrator.connectWithFallback(
        androidSdkInt: 35,
        smartRouteEnabled: true,
        geoipIrRulePath: '/rules/geoip-ir.srs',
        geositeIrRulePath: '/rules/geosite-ir.srs',
        emergencyNodes: const [],
        globalNodes: smartPlan.globalNodes,
        customPriorityKeys: smartPlan.priorityKeys,
        onAttemptingEngine: attempts.add,
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          if (engine == VpnCoreEngine.aetherMasque) {
            throw StateError('Turbo MASQUE timeout');
          }
          return CoreAttemptOutcome(
            engine: engine,
            transportLabel: 'Global (VLESS + Reality)',
            latencyMs: 88,
          );
        },
      );
      expect(attempts, <VpnCoreEngine>[
        VpnCoreEngine.aetherMasque,
        VpnCoreEngine.globalReality,
      ]);
      expect(outcome.engine, VpnCoreEngine.globalReality);

      // Turbo-only never touches global_reality.
      final turboPlan = await EffectiveRemoteRouting.resolveAdapterRoutingPlan(
        settings: const AppSettings(routeMode: AzadiRouteMode.autoDirect),
        remoteConfig: configWithGlobal,
        routing: smartRouting,
      );
      expect(turboPlan.priorityKeys, <String>['aether_masque']);
      expect(turboPlan.globalNodes, isEmpty);

      // Global-only aborts cleanly with globalNodeUnavailable when unconfigured.
      await expectLater(
        EffectiveRemoteRouting.resolveAdapterRoutingPlan(
          settings: const AppSettings(routeMode: AzadiRouteMode.globalReality),
          remoteConfig: RemoteConfigPayload.defaults(),
          routing: smartRouting,
        ),
        throwsA(
          isA<VpnOrchestrationAbortException>().having(
            (e) => e.errorCode,
            'errorCode',
            VpnErrorCode.globalNodeUnavailable,
          ),
        ),
      );
    });
  });

  group('M3 Settings, Google Play Consent Disclosure & Android Bridge', () {
    test('persists smartRouteEnabled and vpnDisclosureAccepted defaults/updates',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final initial = repo.load();
      expect(initial.smartRouteEnabled, isTrue);
      expect(initial.vpnDisclosureAccepted, isFalse);

      await repo.saveSmartRouteEnabled(false);
      await repo.saveVpnDisclosureAccepted(true);

      final reloaded = repo.load();
      expect(reloaded.smartRouteEnabled, isFalse);
      expect(reloaded.vpnDisclosureAccepted, isTrue);
    });

    test('AndroidVpnEngineAdapter refuses VpnService.prepare before disclosure acceptance',
        () async {
      final bridge = _FakeAndroidVpnBridge();
      addTearDown(bridge.dispose);
      final adapter = AndroidVpnEngineAdapter(
        bridge: bridge,
        readSettings: () => const AppSettings(vpnDisclosureAccepted: false),
      );

      await expectLater(
        adapter.connect(),
        throwsA(
          isA<VpnOrchestrationAbortException>().having(
            (e) => e.errorCode,
            'errorCode',
            VpnErrorCode.disclosureDeclined,
          ),
        ),
      );
      expect(bridge.prepareCalled, isFalse);
    });

    test('VpnController honors OS onRevoke event with disconnected sound cue',
        () async {
      SharedPreferences.setMockInitialValues({
        'vpn.disclosureAccepted': true,
        'audio.tactileClicks': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final audioBridge = _RecordingAudioBridge();
      final vpnBridge = _FakeAndroidVpnBridge();
      addTearDown(vpnBridge.dispose);

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          platformAudioBridgeProvider.overrideWithValue(audioBridge),
          vpnEngineAdapterProvider.overrideWithValue(
            AndroidVpnEngineAdapter(
              bridge: vpnBridge,
              readSettings: () => const AppSettings(vpnDisclosureAccepted: true),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);
      await ctrl.handlePrimaryTap();
      expect(
        container.read(vpnControllerProvider).status,
        VpnConnectionStatus.connected,
      );
      expect(
        audioBridge.played,
        [AzadiSoundEffect.tap, AzadiSoundEffect.connected],
      );

      vpnBridge.eventsController.add(
        const AndroidVpnStatusEvent(status: 'idle'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(vpnControllerProvider).status, VpnConnectionStatus.idle);
      expect(
        audioBridge.played,
        [
          AzadiSoundEffect.tap,
          AzadiSoundEffect.connected,
          AzadiSoundEffect.disconnected,
        ],
      );
    });

    testWidgets(
        'Home shows prominent Play disclosure before Android connect & Settings opens VPN settings',
        (tester) async {
      tester.view.physicalSize = const Size(540, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final vpnBridge = _FakeAndroidVpnBridge();
      addTearDown(vpnBridge.dispose);

      try {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              androidVpnBridgeProvider.overrideWithValue(vpnBridge),
              vpnEngineAdapterProvider.overrideWithValue(
                AndroidVpnEngineAdapter(
                  bridge: vpnBridge,
                  readSettings: () =>
                      SettingsRepository(prefs).load(),
                ),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: Scaffold(
                body: MobileHomeScreen(onOpenServers: () {}),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Tapping Squircle Connect before disclosure acceptance opens disclosure dialog.
        await tester.tap(find.byType(AzadiConnectButton));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('VPN Privacy & Permission Notice'), findsOneWidget);
        expect(vpnBridge.connectedEngineKeys, isEmpty);

        // Accepting disclosure persists preference and proceeds to connect.
        await tester.tap(find.text('Accept & Continue'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(SettingsRepository(prefs).load().vpnDisclosureAccepted, isTrue);
        expect(vpnBridge.connectedEngineKeys, ['aether_masque']);

        // Verify Settings opens Android Always-on VPN / Kill Switch settings.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('m3_settings_scope'),
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              androidVpnBridgeProvider.overrideWithValue(vpnBridge),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(body: MobileSettingsScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final vpnSettingsBtn = find.text('Always-on VPN & Kill Switch');
        await tester.scrollUntilVisible(vpnSettingsBtn, 200);
        await tester.tap(vpnSettingsBtn);
        await tester.pump(const Duration(milliseconds: 100));
        expect(vpnBridge.vpnSettingsOpened, isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('validates Android package names & builds Android sing-box 1.14.5 config cleanly', () {
      expect(
        VpnOptionValidators.normalizeAndroidPackageName('com.whatsapp'),
        'com.whatsapp',
      );
      expect(
        VpnOptionValidators.normalizeAndroidPackageName('org.telegram.messenger'),
        'org.telegram.messenger',
      );
      expect(
        VpnOptionValidators.normalizeAndroidPackageName('me.azadivpn.app'),
        isNull,
      );
      expect(
        VpnOptionValidators.normalizeAndroidPackageName('invalid_single_seg'),
        isNull,
      );

      // Android Smart Route + IPv6 capture-and-reject + loopback-in + per-app only mode
      final built = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: EndpointConstants.aetherSocksPort,
          smartRouteEnabled: true,
          geoipIrRulePath: '/rules/geoip-ir.srs',
          geositeIrRulePath: '/rules/geosite-ir.srs',
          allowIpv6: false,
          captureIpv6InTun: true,
          mtu: 1360,
          loopbackMixedPort: 18192,
          splitTunnelingEnabled: true,
          splitTunnelingMode: 'only',
          splitTunnelingApps: <String>['com.whatsapp'],
          handleAppsInPlatformVpn: true,
        ),
      );
      final inbounds = built['inbounds'] as List<Object?>;
      expect(inbounds.length, 2);
      final tunIn = inbounds.first as Map<String, Object?>;
      expect(tunIn['mtu'], 1360);
      expect(
        (tunIn['address'] as List<Object?>),
        contains('fdfe:dcba:9876::1/126'),
      );
      final loopbackIn = inbounds[1] as Map<String, Object?>;
      expect(loopbackIn['type'], 'mixed');
      expect(loopbackIn['tag'], 'loopback-in');
      expect(loopbackIn['listen_port'], 18192);

      final dns = built['dns'] as Map<String, Object?>;
      expect(dns['final'], 'dns-remote');
      final dnsServers = (dns['servers'] as List).cast<Map<String, Object?>>();
      final dnsDirect = dnsServers.firstWhere((s) => s['tag'] == 'dns-direct');
      expect(dnsDirect.containsKey('detour'), isFalse);

      final route = built['route'] as Map<String, Object?>;
      expect(route['final'], 'proxy');
      final rules = (route['rules'] as List).cast<Map<String, Object?>>();
      expect(rules[0]['action'], 'sniff');
      expect(rules[1]['protocol'], 'dns');
      expect(rules[1]['action'], 'hijack-dns');
      expect(rules.any((r) => r.containsKey('process_name')), isFalse);
    });

    test('GeoRulesUpdaterService.resolveAndroidRules prefers valid updated .srs and falls back cleanly', () async {
      final tmpDir = await Directory.systemTemp.createTemp('azadi_android_srs_');
      addTearDown(() async {
        if (tmpDir.existsSync()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final fallback = await GeoRulesUpdaterService.resolveAndroidRules(
        bundledGeoipPath: '/bundled/geoip-ir.srs',
        bundledGeositePath: '/bundled/geosite-ir.srs',
        overrideRuntimeRulesDir: tmpDir,
      );
      expect(fallback.usedUpdated, isFalse);
      expect(fallback.geoipPath, '/bundled/geoip-ir.srs');

      final validSrs = <int>[0x53, 0x52, 0x53, 0x02, ...List<int>.filled(300, 1)];
      await File('${tmpDir.path}${Platform.pathSeparator}geoip-ir.srs')
          .writeAsBytes(validSrs, flush: true);
      await File('${tmpDir.path}${Platform.pathSeparator}geosite-ir.srs')
          .writeAsBytes(validSrs, flush: true);

      final updated = await GeoRulesUpdaterService.resolveAndroidRules(
        bundledGeoipPath: '/bundled/geoip-ir.srs',
        bundledGeositePath: '/bundled/geosite-ir.srs',
        overrideRuntimeRulesDir: tmpDir,
      );
      expect(updated.usedUpdated, isTrue);
      expect(updated.geoipPath, endsWith('geoip-ir.srs'));
      expect(updated.geositePath, endsWith('geosite-ir.srs'));
    });

    test('AndroidVpnEngineAdapter syncs MTU, IPv6, Aether flags, Split Tunneling, callbacks, and Global error', () async {
      final bridge = _FakeAndroidVpnBridge();
      addTearDown(bridge.dispose);

      int? clashPort;
      int? loopbackPort;
      String? variant;
      final diagnostics = <String>[];

      final adapter = AndroidVpnEngineAdapter(
        bridge: bridge,
        readSettings: () => const AppSettings(
          vpnDisclosureAccepted: true,
          routeMode: AzadiRouteMode.autoDirect,
          customMtu: 1380,
          ipPreference: AetherIpPreference.both,
          tlsFragmentEnabled: true,
          echEnabled: true,
          splitTunnelingEnabled: true,
          splitTunnelingMode: 'bypass',
          splitTunnelingApps: <String>['com.whatsapp', 'me.azadivpn.app'],
        ),
        onClashApiPort: (p) => clashPort = p,
        onLoopbackProxyPort: (p) => loopbackPort = p,
        onMasqueVariantSucceeded: (v) => variant = v,
        onDiagnosticLog: diagnostics.add,
      );

      final res = await adapter.connect();
      expect(res.latencyMs, 52);
      expect(clashPort, 18290);
      expect(loopbackPort, 18192);
      expect(variant, 'h2');
      expect(bridge.connectCalls.length, 1);
      final call = bridge.connectCalls.first;
      expect(call['mtu'], 1380);
      expect(call['allowIpv6'], isTrue);
      expect(call['ipPreference'], 'both');
      expect(call['tlsFragmentEnabled'], isTrue);
      expect(call['echEnabled'], isTrue);
      expect(call['splitTunnelingEnabled'], isTrue);
      expect(call['splitTunnelingMode'], 'bypass');
      expect(call['splitTunnelingApps'], <String>['com.whatsapp']);

      // Global mode with no nodes throws globalNodeUnavailable cleanly.
      final globalAdapter = AndroidVpnEngineAdapter(
        bridge: bridge,
        readSettings: () => const AppSettings(
          vpnDisclosureAccepted: true,
          routeMode: AzadiRouteMode.globalReality,
        ),
      );
      await expectLater(
        globalAdapter.connect(),
        throwsA(
          isA<VpnOrchestrationAbortException>().having(
            (e) => e.errorCode,
            'errorCode',
            VpnErrorCode.globalNodeUnavailable,
          ),
        ),
      );
    });

    testWidgets('SplitTunnelingDialog on Android lists PackageManager apps, hides system apps by default, and saves package names', (tester) async {
      tester.view.physicalSize = const Size(540, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final vpnBridge = _FakeAndroidVpnBridge();
      addTearDown(vpnBridge.dispose);

      try {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_RecordingAudioBridge()),
              androidVpnBridgeProvider.overrideWithValue(vpnBridge),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(
                body: SplitTunnelingDialog(compact: true),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('WhatsApp'), findsOneWidget);
        expect(find.text('Telegram'), findsOneWidget);
        // Real Android app icons rendered via Image.memory
        expect(find.byType(Image), findsAtLeastNWidgets(2));
        // System app hidden by default
        expect(find.text('com.android.settings'), findsNothing);
        expect(find.text('Add .exe'), findsNothing);

        // Enable Split Tunneling
        await tester.tap(
          find.byWidgetPredicate(
            (w) =>
                w is AzadiSwitchPill &&
                w.semanticLabel == 'Enable Split Tunneling',
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Toggle Show system apps (1) -> Settings appears with System tag (and never Installed)
        expect(find.text('Installed'), findsNothing);
        await tester.tap(find.text('Show system apps (1)'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('com.android.settings'), findsOneWidget);
        expect(find.text('System'), findsOneWidget);
        expect(find.text('Installed'), findsNothing);

        // Select WhatsApp and Save
        await tester.tap(find.text('WhatsApp'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('Save Changes'));
        await tester.pump(const Duration(milliseconds: 150));

        final saved = SettingsRepository(prefs).load();
        expect(saved.splitTunnelingEnabled, isTrue);
        expect(saved.splitTunnelingApps, <String>['com.whatsapp']);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('MobileSettingsScreen opens Connection Logs sheet with Copy Logs and zero Material Icons', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final vpnBridge = _FakeAndroidVpnBridge();
      addTearDown(vpnBridge.dispose);

      try {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider
                .overrideWithValue(_RecordingAudioBridge()),
            androidVpnBridgeProvider.overrideWithValue(vpnBridge),
          ],
        );
        addTearDown(container.dispose);

        container.read(inMemoryLogStoreProvider.notifier).add(
              level: AzadiLogLevel.error,
              module: 'core',
              message: 'Aether MASQUE [h2] failed | exitCode=1 | stderr=test diag',
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('en'),
              ),
              home: const Scaffold(body: MobileSettingsScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        final logsRow = find.text('Connection Logs');
        await tester.scrollUntilVisible(logsRow, 250);
        await tester.tap(logsRow);
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.text('Copy Logs'), findsOneWidget);
        expect(
          find.textContaining('Aether MASQUE [h2] failed'),
          findsOneWidget,
        );
        expect(find.byType(Icon), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('Socks5HealthProber extends deadline once when TCP is open, never when closed', () async {
      // 1. Port closed: must fail quickly without +5000ms grace extension.
      final tempServer = await ServerSocket.bind('127.0.0.1', 0);
      final closedPort = tempServer.port;
      await tempServer.close();

      final closedSw = Stopwatch()..start();
      final closedResult = await Socks5HealthProber.waitForSocks5Ready(
        socksPort: closedPort,
        timeoutMs: 350,
        perAttemptTimeoutMs: 300,
        tcpGraceExtensionMs: 5000,
        probeUrls: const <String>['http://example.invalid/generate_204'],
      );
      closedSw.stop();
      expect(closedResult, isNull);
      expect(closedSw.elapsedMilliseconds, lessThan(1500));

      // 2. Port open: attempt 1 fails with 503 after timeoutMs elapses;
      // grace extension grants +5000ms once and attempt 2 succeeds with 204.
      var socksHandshakeCount = 0;
      final mockSocks = await ServerSocket.bind('127.0.0.1', 0);
      addTearDown(() => mockSocks.close());

      final sub = mockSocks.listen((client) {
        final buffer = <int>[];
        var stage = 0;
        var currentAttempt = 0;
        client.listen((chunk) async {
          buffer.addAll(chunk);
          if (stage == 0 && buffer.length >= 3) {
            buffer.clear();
            stage = 1;
            client.add(const <int>[0x05, 0x00]);
          } else if (stage == 1 && buffer.length >= 7) {
            final domainLen = buffer[4];
            if (buffer.length >= 5 + domainLen + 2) {
              buffer.clear();
              stage = 2;
              socksHandshakeCount++;
              currentAttempt = socksHandshakeCount;
              client.add(const <int>[
                0x05,
                0x00,
                0x00,
                0x01,
                127,
                0,
                0,
                1,
                0,
                80,
              ]);
            }
          } else if (stage == 2 &&
              utf8.decode(buffer, allowMalformed: true).contains('\r\n\r\n')) {
            buffer.clear();
            stage = 3;
            if (currentAttempt == 1) {
              // Hold past initial timeoutMs (300ms) so deadline expires once.
              await Future<void>.delayed(const Duration(milliseconds: 450));
              try {
                client.add(
                  ascii.encode(
                    'HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n',
                  ),
                );
                await client.close();
              } on Object {
                // Probe timed out on client side.
              }
            } else {
              client.add(
                ascii.encode(
                  'HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n',
                ),
              );
              await client.close();
            }
          }
        });
      });
      addTearDown(() => sub.cancel());

      final openLatency = await Socks5HealthProber.waitForSocks5Ready(
        socksPort: mockSocks.port,
        timeoutMs: 300,
        perAttemptTimeoutMs: 500,
        tcpGraceExtensionMs: 5000,
        probeUrls: const <String>['http://example.invalid/generate_204'],
      );
      expect(openLatency, isNotNull);
      expect(socksHandshakeCount, greaterThanOrEqualTo(2));

      // 3. Port open but tunnel keeps returning 503: extends at most ONCE
      // and then returns null once timeoutMs + tcpGraceExtensionMs elapses.
      final always503 = await ServerSocket.bind('127.0.0.1', 0);
      addTearDown(() => always503.close());
      final sub503 = always503.listen((client) {
        final buffer = <int>[];
        var stage = 0;
        client.listen((chunk) async {
          buffer.addAll(chunk);
          if (stage == 0 && buffer.length >= 3) {
            buffer.clear();
            stage = 1;
            client.add(const <int>[0x05, 0x00]);
          } else if (stage == 1 && buffer.length >= 7) {
            final domainLen = buffer[4];
            if (buffer.length >= 5 + domainLen + 2) {
              buffer.clear();
              stage = 2;
              client.add(const <int>[
                0x05,
                0x00,
                0x00,
                0x01,
                127,
                0,
                0,
                1,
                0,
                80,
              ]);
            }
          } else if (stage == 2 &&
              utf8.decode(buffer, allowMalformed: true).contains('\r\n\r\n')) {
            buffer.clear();
            stage = 3;
            client.add(
              ascii.encode(
                'HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n',
              ),
            );
            await client.close();
          }
        });
      });
      addTearDown(() => sub503.cancel());

      final failSw = Stopwatch()..start();
      final failResult = await Socks5HealthProber.waitForSocks5Ready(
        socksPort: always503.port,
        timeoutMs: 250,
        perAttemptTimeoutMs: 200,
        tcpGraceExtensionMs: 400,
        probeUrls: const <String>['http://example.invalid/generate_204'],
      );
      failSw.stop();
      expect(failResult, isNull);
      expect(failSw.elapsedMilliseconds, greaterThanOrEqualTo(550));
      expect(failSw.elapsedMilliseconds, lessThan(1800));
    });

    test(
        'VpnController hydrates active Android service status (with connectedSinceEpochMs & ports) on startup and resume without reconnecting or playing chime, and resets to idle if externally stopped',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'vpn.disclosureAccepted': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final vpnBridge = _FakeAndroidVpnBridge();
      final audioBridge = _RecordingAudioBridge();
      addTearDown(vpnBridge.dispose);

      final pastConnectedSince = DateTime.now()
          .subtract(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      vpnBridge.liveStatus = AndroidVpnStatusEvent(
        status: 'connected',
        engineKey: 'aether_masque',
        transportLabel: 'Aether MASQUE H2',
        latencyMs: 38,
        connectedSinceEpochMs: pastConnectedSince,
        clashApiPort: 18292,
        loopbackProxyPort: 18195,
      );

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          platformAudioBridgeProvider.overrideWithValue(audioBridge),
          androidVpnBridgeProvider.overrideWithValue(vpnBridge),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);
      container.read(vpnControllerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final hydrated = container.read(vpnControllerProvider);
      expect(hydrated.isConnected, isTrue);
      expect(hydrated.activeTransport, 'Aether MASQUE H2');
      expect(hydrated.latencyMs, 38);
      expect(
        hydrated.connectedAt,
        DateTime.fromMillisecondsSinceEpoch(pastConnectedSince),
      );
      expect(container.read(activeClashApiPortProvider), 18292);
      expect(container.read(activeLoopbackProxyPortProvider), 18195);
      expect(vpnBridge.connectCalls, isEmpty);
      expect(audioBridge.played, isEmpty);

      // Disconnect after cold hydration still calls native AzadiVpnService disconnect.
      await ctrl.disconnect();
      expect(vpnBridge.disconnectCalls, 1);
      expect(container.read(vpnControllerProvider).isIdle, isTrue);

      // Foreground resume hydration restores active tunnel and detects external OS stop.
      vpnBridge.liveStatus = AndroidVpnStatusEvent(
        status: 'connected',
        engineKey: 'global_reality',
        transportLabel: 'VLESS + Reality',
        latencyMs: 61,
        connectedSinceEpochMs: pastConnectedSince,
      );
      await ctrl.syncNativeStatus();
      final resumedState = container.read(vpnControllerProvider);
      expect(resumedState.isConnected, isTrue);
      expect(resumedState.activeTransport, 'VLESS + Reality');
      expect(resumedState.latencyMs, 61);
      expect(audioBridge.played, [AzadiSoundEffect.disconnected]);

      vpnBridge.liveStatus = const AndroidVpnStatusEvent(status: 'idle');
      await ctrl.syncNativeStatus();
      expect(container.read(vpnControllerProvider).isIdle, isTrue);
    });
  });
}
