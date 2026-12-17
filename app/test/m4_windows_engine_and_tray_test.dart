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
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/telemetry/live_traffic_monitor.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/geo_rules_updater_service.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/platform/windows/socks5_health_prober.dart';
import 'package:azadi_vpn/platform/windows/windows_process_and_port_helper.dart';
import 'package:azadi_vpn/platform/windows/windows_tray_service.dart';
import 'package:azadi_vpn/ui/desktop/desktop_settings_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> isOsAudioAllowed() async => false;

  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _FakeAudioService extends AzadiAudioService {
  _FakeAudioService() : super(_NoopAudioBridge());

  @override
  Future<bool> play(
    AzadiSoundEffect effect, {
    required AppSettings settings,
  }) async =>
      false;
}

class _FakeWindowBridge extends PlatformWindowBridge {
  _FakeWindowBridge({bool initialLightTaskbar = false})
      : _light = initialLightTaskbar;

  bool _light;
  bool launchOnStartupValue = false;
  bool lastSilentInTrayValue = true;
  final StreamController<bool> _ctrl = StreamController<bool>.broadcast();

  @override
  Stream<bool> get taskbarLightChanges => _ctrl.stream;

  @override
  Future<bool> isTaskbarLightTheme() async => _light;

  @override
  Future<bool> getLaunchOnStartup() async => launchOnStartupValue;

  @override
  Future<bool> setLaunchOnStartup(
    bool enabled, {
    bool silentInTray = true,
  }) async {
    launchOnStartupValue = enabled;
    lastSilentInTrayValue = silentInTray;
    return true;
  }

  void emitTaskbarLight(bool isLight) {
    _light = isLight;
    _ctrl.add(isLight);
  }

  @override
  void dispose() {
    _ctrl.close();
  }
}

void main() {
  group('Windows 8-Icon System Tray Matrix', () {
    test('maps all 4 VPN states x 2 taskbar themes to existing PNG and ICO files',
        () {
      final seenPng = <String>{};
      final seenIco = <String>{};

      for (final isLight in <bool>[false, true]) {
        for (final status in VpnConnectionStatus.values) {
          final pngPath = AzadiTrayVisuals.resolvePngAsset(
            status: status,
            isTaskbarLight: isLight,
          );
          final icoPath = AzadiTrayVisuals.resolveIcoAsset(
            status: status,
            isTaskbarLight: isLight,
          );

          expect(seenPng.add(pngPath), isTrue);
          expect(seenIco.add(icoPath), isTrue);
          expect(File(pngPath).existsSync(), isTrue, reason: 'Missing $pngPath');
          expect(File(icoPath).existsSync(), isTrue, reason: 'Missing $icoPath');
          expect(File(pngPath).lengthSync(), greaterThan(500));
          expect(File(icoPath).lengthSync(), greaterThan(1000));
        }
      }
      expect(seenPng.length, 8);
      expect(seenIco.length, 8);
    });

    test('WindowsTrayService switches all 8 icons live on taskbar theme change',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final bridge = _FakeWindowBridge(initialLightTaskbar: false);
      final tray = WindowsTrayService(
        windowBridge: bridge,
        onPrimaryAction: () async {},
        onSelectMode: (_) async {},
        onQuitRequested: () async {},
      );

      await tray.initialize(
        initialVpnState: const VpnSessionState(),
        initialSettings: const AppSettings(),
      );
      expect(tray.currentIconAsset, 'assets/tray/png/tray_idle.png');

      await tray.updateState(
        vpnState: const VpnSessionState(status: VpnConnectionStatus.connected),
        settings: const AppSettings(),
      );
      expect(tray.currentIconAsset, 'assets/tray/png/tray_connected.png');

      bridge.emitTaskbarLight(true);
      await Future<void>.delayed(Duration.zero);
      expect(tray.currentIconAsset, 'assets/tray/png/tray_light_connected.png');

      await tray.updateState(
        vpnState: const VpnSessionState(status: VpnConnectionStatus.connecting),
        settings: const AppSettings(),
      );
      expect(tray.currentIconAsset, 'assets/tray/png/tray_light_connecting.png');

      await tray.updateState(
        vpnState: const VpnSessionState(status: VpnConnectionStatus.error),
        settings: const AppSettings(),
      );
      expect(tray.currentIconAsset, 'assets/tray/png/tray_light_error.png');

      await tray.dispose();
      bridge.dispose();
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('Windows SingBoxConfigBuilder Modes & CoreOrchestrator', () {
    test('builds TUN, System Proxy, and Local Proxy sing-box configs cleanly',
        () {
      const bypass = <String>[
        'aether.exe',
        'sing-box.exe',
        'AzadiVpnService.exe',
      ];

      final tunMap = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: 18190,
          smartRouteEnabled: true,
          geoipIrRulePath: r'C:\AzadiVPN\data\rules\geoip-ir.srs',
          geositeIrRulePath: r'C:\AzadiVPN\data\rules\geosite-ir.srs',
          mtu: 1280,
          inboundMode: SingBoxInboundMode.tun,
          tunInterfaceName: 'AzadiVPN',
          strictRoute: true,
          processNamesBypass: bypass,
        ),
      );

      final tunInbound =
          (tunMap['inbounds'] as List<Object?>).single as Map<String, Object?>;
      expect(tunInbound['type'], 'tun');
      expect(tunInbound['interface_name'], 'AzadiVPN');
      expect(tunInbound['strict_route'], isTrue);

      final routeRules =
          ((tunMap['route'] as Map<String, Object?>)['rules'] as List<Object?>)
              .cast<Map<String, Object?>>();
      final procBypassRule = routeRules.firstWhere(
        (r) => r.containsKey('process_name'),
      );
      expect(procBypassRule['process_name'], bypass);
      expect(procBypassRule['outbound'], 'direct');

      final sysProxyJson = SingBoxConfigBuilder.buildJson(
        const SingBoxConfigInput(
          socksPort: 18190,
          smartRouteEnabled: true,
          geoipIrRulePath: r'C:\AzadiVPN\data\rules\geoip-ir.srs',
          geositeIrRulePath: r'C:\AzadiVPN\data\rules\geosite-ir.srs',
          inboundMode: SingBoxInboundMode.systemProxy,
          localProxyPort: EndpointConstants.windowsMixedProxyPort,
        ),
      );
      final sysMap = jsonDecode(sysProxyJson) as Map<String, Object?>;
      final sysIn =
          (sysMap['inbounds'] as List<Object?>).single as Map<String, Object?>;
      expect(sysIn['type'], 'mixed');
      expect(sysIn['listen'], '127.0.0.1');
      expect(sysIn['listen_port'], 10808);
      expect(sysIn['set_system_proxy'], isTrue);

      final localMap = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: 18200,
          smartRouteEnabled: false,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          inboundMode: SingBoxInboundMode.localProxy,
          localProxyPort: 10808,
        ),
      );
      final localIn =
          (localMap['inbounds'] as List<Object?>).single as Map<String, Object?>;
      expect(localIn['type'], 'mixed');
      expect(localIn['set_system_proxy'], isFalse);
    });

    test('CoreOrchestrator includes all Windows engines cleanly', () {
      final orch = CoreOrchestrator();
      final fullChain = orch.buildEligibleChain(
        androidSdkInt: 0,
        emergencyNodes: const <EmergencyRescueNode>[
          EmergencyRescueNode(
            id: 'res-1',
            outboundConfig: <String, Object?>{
              'type': 'vless',
              'server': '198.51.100.10',
              'server_port': 443,
            },
          ),
        ],
      );
      expect(
        fullChain,
        <VpnCoreEngine>[
          VpnCoreEngine.aetherMasque,
          VpnCoreEngine.aetherWireGuard,
          VpnCoreEngine.emergencyNodes,
        ],
      );

      final withoutEmergency = orch.buildEligibleChain(
        androidSdkInt: 0,
        emergencyNodes: const <EmergencyRescueNode>[],
      );
      expect(
        withoutEmergency,
        <VpnCoreEngine>[
          VpnCoreEngine.aetherMasque,
          VpnCoreEngine.aetherWireGuard,
        ],
      );
    });
  });

  group('Windows Settings Persistence & UI', () {
    test('persists WindowsConnectionMode, launchOnStartup, and autoConnect',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final initial = repo.load();
      expect(initial.windowsConnectionMode, WindowsConnectionMode.tun);
      expect(initial.launchOnStartup, isFalse);
      expect(initial.autoConnectOnLaunch, isFalse);
      expect(initial.killSwitchEnabled, isFalse);

      await repo.saveWindowsConnectionMode(WindowsConnectionMode.systemProxy);
      await repo.saveLaunchOnStartup(true);
      await repo.saveAutoConnectOnLaunch(true);
      await repo.saveKillSwitchEnabled(true);

      final reloaded = repo.load();
      expect(reloaded.windowsConnectionMode, WindowsConnectionMode.systemProxy);
      expect(reloaded.launchOnStartup, isTrue);
      expect(reloaded.autoConnectOnLaunch, isTrue);
      expect(reloaded.killSwitchEnabled, isTrue);

      await repo.saveWindowsConnectionMode(WindowsConnectionMode.localProxy);
      expect(repo.load().windowsConnectionMode, WindowsConnectionMode.localProxy);
    });

    testWidgets(
        'DesktopSettingsScreen renders Windows mode chips, service row, and startup toggles without overflow',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final bridge = _FakeWindowBridge();

      await tester.binding.setSurfaceSize(const Size(1024, 720));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            audioServiceProvider.overrideWithValue(_FakeAudioService()),
            windowBridgeProvider.overrideWithValue(bridge),
            vpnEngineAdapterProvider
                .overrideWithValue(const UnconfiguredVpnEngineAdapter()),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(settingsProvider);
              return MaterialApp(
                locale: s.locale,
                theme: AzadiTheme.build(
                    brightness: Brightness.dark, locale: s.locale),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                home: const Scaffold(body: DesktopSettingsScreen()),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('System Proxy'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('System Proxy'));
      await tester.pumpAndSettle();
      expect(find.text('System Proxy'), findsOneWidget);
      expect(find.text('Local Proxy (:10808)'), findsOneWidget);

      await tester.tap(find.text('System Proxy'));
      await tester.pumpAndSettle();
      expect(repo.load().windowsConnectionMode, WindowsConnectionMode.systemProxy);

      await tester.scrollUntilVisible(
        find.text('Launch on Windows Startup'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Launch on Windows Startup'));
      await tester.pumpAndSettle();
      expect(find.text('Launch on Windows Startup'), findsOneWidget);
      expect(find.text('Auto-Connect on Launch'), findsOneWidget);

      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is AzadiSwitchPill &&
              w.semanticLabel == 'Launch on Windows Startup',
        ),
      );
      await tester.pumpAndSettle();
      expect(bridge.launchOnStartupValue, isTrue);
      expect(bridge.lastSilentInTrayValue, isTrue);
      expect(repo.load().launchOnStartup, isTrue);
      expect(repo.load().windowsStartupMode, WindowsStartupMode.silentInTray);

      await tester.ensureVisible(find.text('Open Window'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Window'));
      await tester.pumpAndSettle();
      expect(bridge.launchOnStartupValue, isTrue);
      expect(bridge.lastSilentInTrayValue, isFalse);
      expect(repo.load().windowsStartupMode, WindowsStartupMode.openWindow);

      bridge.dispose();
      await tester.binding.setSurfaceSize(null);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('Priority 1 SOCKS5 Prober & Controller Guard', () {
    test('Socks5HealthProber validates RFC1928 ATYP=0x03 HTTP 204 cleanly',
        () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      unawaited(server.forEach((client) async {
        final req = <int>[];
        await for (final chunk in client) {
          req.addAll(chunk);
          if (req.length >= 3 && client.remotePort > 0) {
            // 1. Greeting [5, 1, 0] -> [5, 0]
            if (req.length == 3 && req[0] == 5 && req[1] == 1) {
              client.add(const <int>[0x05, 0x00]);
              await client.flush();
              req.clear();
            } else if (req.length >= 7 &&
                req[0] == 5 &&
                req[1] == 1 &&
                req[3] == 3) {
              final hostLen = req[4];
              if (req.length >= 5 + hostLen + 2) {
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
                await client.flush();
                req.clear();
              }
            } else if (latin1
                .decode(req, allowInvalid: true)
                .contains('\r\n\r\n')) {
              client.write(
                'HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n',
              );
              await client.flush();
              await client.close();
              break;
            }
          }
        }
      }));

      final latency = await Socks5HealthProber.probeViaSocks5(
        socksPort: server.port,
        probeUrls: const <String>['http://cp.cloudflare.com/generate_204'],
        timeoutMs: 3000,
      );
      expect(latency, isNotNull);
      expect(latency, greaterThanOrEqualTo(1));
    });

    test('WindowsProcessAndPortHelper falls back when preferred port is busy',
        () async {
      final occupied = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(occupied.close);

      final resolved =
          await WindowsProcessAndPortHelper.findAvailableLoopbackPort(
        occupied.port,
      );
      expect(resolved, isNot(equals(occupied.port)));
      expect(resolved, inInclusiveRange(1024, 65535));
    });

    test(
        'SingBoxConfigBuilder supports mixed stack, direct udp dns without empty detour, and deferred system proxy',
        () {
      final map = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: 18190,
          smartRouteEnabled: true,
          geoipIrRulePath: r'C:\AzadiVPN\data\rules\geoip-ir.srs',
          geositeIrRulePath: r'C:\AzadiVPN\data\rules\geosite-ir.srs',
          inboundMode: SingBoxInboundMode.tun,
          tunStack: 'mixed',
          strictRoute: true,
        ),
      );
      final tunIn =
          (map['inbounds'] as List<Object?>).single as Map<String, Object?>;
      expect(tunIn['stack'], 'mixed');
      expect(tunIn['auto_route'], isTrue);
      expect(tunIn['strict_route'], isTrue);

      final dns = map['dns'] as Map<String, Object?>;
      final dnsServers =
          (dns['servers'] as List<Object?>).cast<Map<String, Object?>>();
      final directDns = dnsServers.firstWhere((s) => s['tag'] == 'dns-direct');
      expect(directDns['type'], 'udp');
      expect(directDns['server'], '185.51.200.2');
      expect(directDns.containsKey('detour'), isFalse);

      final route = map['route'] as Map<String, Object?>;
      expect(route['auto_detect_interface'], isTrue);
      final routeRules =
          (route['rules'] as List<Object?>).cast<Map<String, Object?>>();
      expect(routeRules.first['action'], 'sniff');
      expect(
        routeRules.any((r) =>
            r['domain_suffix'] is List &&
            (r['domain_suffix'] as List).contains('.ir') &&
            r['outbound'] == 'direct'),
        isTrue,
      );

      final dnsRules =
          (dns['rules'] as List<Object?>).cast<Map<String, Object?>>();
      expect(
        dnsRules.any((r) =>
            r['domain_suffix'] is List &&
            (r['domain_suffix'] as List).contains('.ir')),
        isTrue,
      );

      final smartNoSrs = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: 18190,
          smartRouteEnabled: true,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
        ),
      );
      final smartNoSrsRules = ((smartNoSrs['route']
              as Map<String, Object?>)['rules'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(
        smartNoSrsRules.any((r) =>
            r['domain_suffix'] is List &&
            (r['domain_suffix'] as List).contains('.ir') &&
            r['outbound'] == 'direct'),
        isTrue,
      );

      final sysDeferred = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: 18190,
          smartRouteEnabled: false,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          inboundMode: SingBoxInboundMode.systemProxy,
          manageSystemProxyInSingBox: false,
        ),
      );
      final sysIn =
          (sysDeferred['inbounds'] as List<Object?>).single as Map<String, Object?>;
      expect(sysIn['set_system_proxy'], isFalse);
    });

    test('VpnController never lets unexpected VpnErrorCode.none reset to IDLE',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(_FailingNoneAdapter()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
      final state = container.read(vpnControllerProvider);
      expect(state.status, VpnConnectionStatus.error);
      expect(state.errorCode, VpnErrorCode.handshakeTimeout);
    });

    test(
        'VpnController updates connected latency via warm probe without replaying transition',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(repo),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(_WarmLatencyAdapter()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(vpnControllerProvider.notifier).handlePrimaryTap();
      final initialState = container.read(vpnControllerProvider);
      expect(initialState.status, VpnConnectionStatus.connected);
      // Cold handshake spike (2400ms) is never displayed; warm 1-RTT replaces immediately.
      expect(initialState.latencyMs, isNot(2400));
      final initialSeq = initialState.transitionSeq;

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final updatedState = container.read(vpnControllerProvider);
      expect(updatedState.latencyMs, 42);
      expect(updatedState.isRefreshingLatency, isFalse);
      expect(updatedState.transitionSeq, initialSeq);
    });

    test('persists Step 2 route, protocol, country, and anti-censorship settings',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      await repo.saveRouteMode(AzadiRouteMode.globalReality);
      await repo.saveAetherProtocol(AetherProtocol.masqueAuto);
      await repo.saveExitCountryCode('de');
      await repo.saveAetherScanMode(AetherScanMode.verified);
      await repo.saveDpiNoise(DpiNoiseProfile.gfw);
      await repo.saveTlsFragmentEnabled(true);
      await repo.saveTlsFragmentSize('10-20');
      await repo.saveTlsFragmentDelay('3-8');
      await repo.saveEchEnabled(true);
      await repo.saveIpPreference(AetherIpPreference.both);
      await repo.saveCustomMtu(1400);
      await repo.saveUpstreamProxyUrl('socks5://127.0.0.1:1080');
      await repo.saveLastSuccessfulMasqueVariant('h2');

      final loaded = repo.load();
      expect(loaded.routeMode, AzadiRouteMode.globalReality);
      expect(loaded.isGlobalAntiSanction, isTrue);
      expect(loaded.aetherProtocol, AetherProtocol.masqueAuto);
      expect(loaded.exitCountryCode, 'DE');
      expect(loaded.aetherScanMode, AetherScanMode.verified);
      expect(loaded.dpiNoise, DpiNoiseProfile.gfw);
      expect(loaded.tlsFragmentEnabled, isTrue);
      expect(loaded.tlsFragmentSize, '10-20');
      expect(loaded.tlsFragmentDelay, '3-8');
      expect(loaded.echEnabled, isTrue);
      expect(loaded.ipPreference, AetherIpPreference.both);
      expect(loaded.customMtu, 1400);
      expect(loaded.upstreamProxyUrl, 'socks5://127.0.0.1:1080');
      expect(loaded.lastSuccessfulMasqueVariant, 'h2');
      expect(AzadiRouteMode.values.length, 3);
      expect(AzadiRouteMode.fromStorageKey('psiphon_only'), AzadiRouteMode.smartConnect);
      expect(AzadiRouteMode.fromStorageKey('auto_direct'), AzadiRouteMode.autoDirect);
      expect(AetherProtocol.fromStorageKey('gool_classic'), AetherProtocol.gool);

      expect(
        VpnOptionValidators.sanitizeUpstreamProxyUrl('bad://1.2.3.4'),
        isEmpty,
      );
      expect(
        VpnOptionValidators.sanitizeFragmentSpec('abc;rm -rf', fallback: '8-16'),
        '8-16',
      );
      expect(AzadiCountries.normalizeCode('xx'), 'auto');
      expect(AzadiCountries.normalizeCode('!ir'), '!IR');
      expect(AzadiCountries.byCode('DE').badge, 'DE');
      expect(AzadiCountries.proLocations.length, 8);
    });

    test(
        'Smart Reconnect triggers after 2 failed health ticks, honors 3-attempt cap, and rescanGateway forces rescan',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _SmartReconnectAdapter();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(adapter),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);
      await ctrl.handlePrimaryTap();
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 1);

      // Single failed probe must NOT disconnect or reconnect.
      adapter.healthResult = false;
      await ctrl.runHealthCheckTickForTesting();
      expect(adapter.connectCalls, 1);
      expect(container.read(vpnControllerProvider).isConnected, isTrue);

      // Second consecutive failure triggers Smart Reconnect (#1).
      adapter.healthResult = false;
      await ctrl.runHealthCheckTickForTesting();
      expect(adapter.connectCalls, 2);
      expect(container.read(vpnControllerProvider).isConnected, isTrue);

      // Manual rescanGateway clears quick-reconnect hint & reconnects cleanly.
      await ctrl.rescanGateway();
      expect(adapter.rescanPreparedCount, 1);
      expect(adapter.connectCalls, 3);
      expect(container.read(vpnControllerProvider).isConnected, isTrue);

      // exhaust 3 auto-reconnect attempts -> halts in error state (no loop).
      for (var cycle = 0; cycle < 3; cycle++) {
        adapter.healthResult = false;
        await ctrl.runHealthCheckTickForTesting();
        await ctrl.runHealthCheckTickForTesting();
      }
      adapter.healthResult = false;
      await ctrl.runHealthCheckTickForTesting();
      await ctrl.runHealthCheckTickForTesting();
      expect(container.read(vpnControllerProvider).isError, isTrue);
      await ctrl.handlePrimaryTap();
      await ctrl.disconnect();
    });

    test(
        'switchFreeRouteMode persists silently in Idle and auto-reconnects when Connected',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _SmartReconnectAdapter();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(adapter),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);

      // Default mode is Smart Connect; switching to Turbo while Idle persists without connecting.
      expect(container.read(settingsProvider).routeMode, AzadiRouteMode.smartConnect);
      await ctrl.switchFreeRouteMode(AzadiRouteMode.autoDirect);
      expect(container.read(settingsProvider).routeMode, AzadiRouteMode.autoDirect);
      expect(container.read(vpnControllerProvider).isIdle, isTrue);
      expect(adapter.connectCalls, 0);

      // Connect, then switch to Global -> disconnects and reconnects automatically.
      await ctrl.handlePrimaryTap();
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 1);

      await ctrl.switchFreeRouteMode(AzadiRouteMode.globalReality);
      expect(container.read(settingsProvider).routeMode, AzadiRouteMode.globalReality);
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 2);
      expect(
        container.read(inMemoryLogStoreProvider).entries.any(
              (entry) => entry.message.contains(
                'Switching Free Plan mode to Global — reconnecting...',
              ),
            ),
        isTrue,
      );
      await ctrl.disconnect();
    });

    test(
        'switchWindowsConnectionMode persists silently in Idle/Error and auto-reconnects when Connected',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _SmartReconnectAdapter();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(adapter),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);

      // 1. In Idle state: changing Windows mode ONLY persists setting (zero connect calls).
      await ctrl.switchWindowsConnectionMode(WindowsConnectionMode.localProxy);
      expect(
        container.read(settingsProvider).windowsConnectionMode,
        WindowsConnectionMode.localProxy,
      );
      expect(container.read(vpnControllerProvider).isIdle, isTrue);
      expect(adapter.connectCalls, 0);

      // 2. While Connected: switching to System Proxy disconnects and reconnects cleanly + logs action.
      await ctrl.handlePrimaryTap();
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 1);

      await ctrl.switchWindowsConnectionMode(WindowsConnectionMode.systemProxy);
      expect(
        container.read(settingsProvider).windowsConnectionMode,
        WindowsConnectionMode.systemProxy,
      );
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 2);
      expect(
        container.read(inMemoryLogStoreProvider).entries.any(
              (entry) => entry.message.contains(
                'Switching Windows mode to System Proxy — reconnecting...',
              ),
            ),
        isTrue,
      );
      await ctrl.disconnect();
    });

    test(
        'switchFreeRouteMode persists silently in Idle and auto-reconnects when Connected',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _SmartReconnectAdapter();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(adapter),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);

      // Default mode is Smart Connect; switching to Turbo while Idle persists without connecting.
      expect(container.read(settingsProvider).routeMode, AzadiRouteMode.smartConnect);
      await ctrl.switchFreeRouteMode(AzadiRouteMode.autoDirect);
      expect(container.read(settingsProvider).routeMode, AzadiRouteMode.autoDirect);
      expect(container.read(vpnControllerProvider).isIdle, isTrue);
      expect(adapter.connectCalls, 0);

      // Connect, then switch to Global -> disconnects and reconnects automatically.
      await ctrl.handlePrimaryTap();
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 1);

      await ctrl.switchFreeRouteMode(AzadiRouteMode.globalReality);
      expect(container.read(settingsProvider).routeMode, AzadiRouteMode.globalReality);
      expect(container.read(vpnControllerProvider).isConnected, isTrue);
      expect(adapter.connectCalls, 2);
      expect(
        container.read(inMemoryLogStoreProvider).entries.any(
              (entry) => entry.message.contains(
                'Switching Free Plan mode to Global — reconnecting...',
              ),
            ),
        isTrue,
      );
      await ctrl.disconnect();
    });

    test('LiveTrafficMonitor extracts exit IP + country code and rejects invalid loc',
        () {
      final trace = LiveTrafficMonitorNotifier.extractTraceIpAndCountry(
        'fl=123\nip=198.51.100.42\nloc=de\nwarp=on\n',
      );
      expect(trace.ip, '198.51.100.42');
      expect(trace.countryCode, 'DE');

      final maskedTrace = LiveTrafficMonitorNotifier.extractTraceIpAndCountry(
        'ip=203.0.113.9\nloc=XX\n',
      );
      expect(maskedTrace.ip, '203.0.113.9');
      expect(maskedTrace.countryCode, isNull);
    });

    test(
        'GeoRulesUpdaterService commits valid SRS atomically, honors 7-day cadence, and protects prior rules on error',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final tempRulesDir =
          await Directory.systemTemp.createTemp('azadi_geo_rules_test_');
      addTearDown(() async {
        if (tempRulesDir.existsSync()) {
          await tempRulesDir.delete(recursive: true);
        }
      });

      Uint8List makeValidSrs(int fillByte) {
        final data = Uint8List(512)..fillRange(4, 512, fillByte);
        data[0] = 0x53; // S
        data[1] = 0x52; // R
        data[2] = 0x53; // S
        data[3] = 0x01; // version 1
        return data;
      }

      var now = DateTime.utc(2026, 12, 3, 12, 0);
      var failWithHtml = false;
      final updater = GeoRulesUpdaterService(
        prefs: prefs,
        rulesDirResolver: () async => tempRulesDir,
        clock: () => now,
        clientFactory: () => MockClient((req) async {
          if (failWithHtml) {
            return http.Response('<html>error</html>', 200);
          }
          if (req.url.path.contains('geoip')) {
            return http.Response.bytes(makeValidSrs(0x11), 200);
          }
          return http.Response.bytes(makeValidSrs(0x22), 200);
        }),
      );

      // Must NOT run when VPN is disconnected.
      expect(await updater.updateIfDue(isVpnConnected: false), isFalse);

      // First connected run updates atomically and leaves no .tmp artifacts.
      expect(await updater.updateIfDue(isVpnConnected: true), isTrue);
      final geoipFile = File('${tempRulesDir.path}/geoip-ir.srs');
      final geositeFile = File('${tempRulesDir.path}/geosite-ir.srs');
      expect(GeoRulesUpdaterService.isValidSrsFile(geoipFile), isTrue);
      expect(GeoRulesUpdaterService.isValidSrsFile(geositeFile), isTrue);
      expect(File('${geoipFile.path}.tmp').existsSync(), isFalse);

      // Skips updates inside 7-day cadence window.
      now = now.add(const Duration(days: 3));
      expect(await updater.updateIfDue(isVpnConnected: true), isFalse);

      // Corrupt download after 7 days must NOT overwrite valid files.
      now = now.add(const Duration(days: 5));
      failWithHtml = true;
      expect(await updater.updateIfDue(isVpnConnected: true), isFalse);
      expect(GeoRulesUpdaterService.isValidSrsFile(geoipFile), isTrue);
      expect(geoipFile.readAsBytesSync()[4], 0x11);
    });

    test(
        'VpnController preserves Kill Switch during Smart Reconnect and releases on Disconnect or toggle off',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'vpn.killSwitchEnabled': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final ksAdapter = _KillSwitchRecordingAdapter();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          audioServiceProvider.overrideWithValue(_FakeAudioService()),
          vpnEngineAdapterProvider.overrideWithValue(ksAdapter),
        ],
      );
      addTearDown(container.dispose);

      final ctrl = container.read(vpnControllerProvider.notifier);
      await ctrl.handlePrimaryTap();
      expect(container.read(vpnControllerProvider).isConnected, isTrue);

      // Core process drop triggers Smart Reconnect -> calls disconnectForReconnect()
      // (NOT full disconnect()), preserving the WFP Kill Switch block.
      ksAdapter.emitStatus(
        const VpnEngineStatusUpdate(
          status: VpnConnectionStatus.error,
          errorCode: VpnErrorCode.handshakeTimeout,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ksAdapter.disconnectForReconnectCalls, 1);
      expect(ksAdapter.fullDisconnectCalls, 0);
      expect(ksAdapter.connectCalls, 2);

      // Turning Kill Switch OFF forwards setKillSwitchEnabled(false) to release block.
      await container
          .read(settingsProvider.notifier)
          .setKillSwitchEnabled(false);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ksAdapter.killSwitchUpdates, <bool>[false]);

      // Intentional user Disconnect calls full disconnect() to clear routes/WFP.
      await ctrl.disconnect();
      expect(ksAdapter.fullDisconnectCalls, 1);
    });
  });
}

class _WarmLatencyAdapter
    implements VpnEngineAdapter, LiveLatencyMeasurableAdapter {
  final StreamController<VpnEngineStatusUpdate> _ctrl =
      StreamController<VpnEngineStatusUpdate>.broadcast();

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _ctrl.stream;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE (TUN)',
      latencyMs: 2400,
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<int?> measureLiveLatencyMs() async => 42;
}

class _FailingNoneAdapter implements VpnEngineAdapter {
  final StreamController<VpnEngineStatusUpdate> _ctrl =
      StreamController<VpnEngineStatusUpdate>.broadcast();

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _ctrl.stream;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    throw const VpnOrchestrationAbortException(
      errorCode: VpnErrorCode.none,
      reason: 'Simulated unexpected none abort without cancel',
    );
  }

  @override
  Future<void> disconnect() async {}
}

class _SmartReconnectAdapter
    implements VpnEngineAdapter, SmartReconnectCapableAdapter {
  final StreamController<VpnEngineStatusUpdate> _ctrl =
      StreamController<VpnEngineStatusUpdate>.broadcast();
  int connectCalls = 0;
  int rescanPreparedCount = 0;
  bool healthResult = true;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _ctrl.stream;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    connectCalls++;
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE (TUN)',
      latencyMs: 55,
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async {
    return healthResult;
  }

  @override
  void prepareGatewayRescan() {
    rescanPreparedCount++;
  }
}

class _KillSwitchRecordingAdapter
    implements
        VpnEngineAdapter,
        SmartReconnectCapableAdapter,
        KillSwitchCapableAdapter {
  final StreamController<VpnEngineStatusUpdate> _ctrl =
      StreamController<VpnEngineStatusUpdate>.broadcast();
  int connectCalls = 0;
  int disconnectForReconnectCalls = 0;
  int fullDisconnectCalls = 0;
  final List<bool> killSwitchUpdates = <bool>[];

  void emitStatus(VpnEngineStatusUpdate update) => _ctrl.add(update);

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _ctrl.stream;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    connectCalls++;
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE (TUN)',
      latencyMs: 55,
    );
  }

  @override
  Future<void> disconnect() async {
    fullDisconnectCalls++;
  }

  @override
  Future<void> disconnectForReconnect() async {
    disconnectForReconnectCalls++;
  }

  @override
  Future<void> setKillSwitchEnabled(bool enabled) async {
    killSwitchUpdates.add(enabled);
  }

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async =>
      true;

  @override
  void prepareGatewayRescan() {}
}
