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
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/platform/windows/socks5_health_prober.dart';
import 'package:azadi_vpn/platform/windows/windows_tray_service.dart';
import 'package:azadi_vpn/ui/desktop/desktop_settings_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
        'psiphon-tunnel-core.exe',
        'lyrebird.exe',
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
      final withPsiphon = orch.buildEligibleChain(
        androidSdkInt: 0,
        hasPsiphonCredentials: true,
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
        withPsiphon,
        <VpnCoreEngine>[
          VpnCoreEngine.aetherMasque,
          VpnCoreEngine.aetherWireGuard,
          VpnCoreEngine.psiphon,
          VpnCoreEngine.tor,
          VpnCoreEngine.emergencyNodes,
        ],
      );

      final withoutCreds = orch.buildEligibleChain(
        androidSdkInt: 0,
        hasPsiphonCredentials: false,
        emergencyNodes: const <EmergencyRescueNode>[],
      );
      expect(
        withoutCreds,
        <VpnCoreEngine>[
          VpnCoreEngine.aetherMasque,
          VpnCoreEngine.aetherWireGuard,
          VpnCoreEngine.tor,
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

      await repo.saveWindowsConnectionMode(WindowsConnectionMode.systemProxy);
      await repo.saveLaunchOnStartup(true);
      await repo.saveAutoConnectOnLaunch(true);

      final reloaded = repo.load();
      expect(reloaded.windowsConnectionMode, WindowsConnectionMode.systemProxy);
      expect(reloaded.launchOnStartup, isTrue);
      expect(reloaded.autoConnectOnLaunch, isTrue);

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
  });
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
