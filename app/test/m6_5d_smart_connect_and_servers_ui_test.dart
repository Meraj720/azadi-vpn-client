import 'dart:async';
import 'dart:convert';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/smart_connect_engine.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/ui/desktop/desktop_home_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_servers_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_servers_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _ControlledWarpAdapter implements VpnEngineAdapter {
  final StreamController<VpnEngineStatusUpdate> controller =
      StreamController<VpnEngineStatusUpdate>.broadcast();
  Completer<VpnConnectResult>? pendingConnect;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => controller.stream;

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    pendingConnect = Completer<VpnConnectResult>();
    return pendingConnect!.future;
  }

  @override
  Future<void> cancelConnect() async {
    if (pendingConnect != null && !pendingConnect!.isCompleted) {
      pendingConnect!.completeError(
        const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'cancelled',
        ),
      );
    }
  }

  @override
  Future<void> disconnect() async {}
}

RemoteConfigPayload _sampleV2Config({
  List<String> priority = const <String>['warp', 'global_reality', 'global_cdn'],
}) {
  return RemoteConfigPayload(
    schemaVersion: 2,
    revision: 2026121305,
    smartConnectPriority: priority,
    globalSubset: const <GlobalSubsetNode>[
      GlobalSubsetNode(
        id: 'eu-reality-1',
        tier: 'free',
        transport: 'vless_reality',
        weight: 80,
        host: '203.0.113.10',
        port: 443,
        uuid: '11111111-1111-4111-8111-111111111111',
        flow: 'xtls-rprx-vision',
        sni: 'www.cloudflare.com',
        publicKey: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        shortId: '01ab23cd',
        utls: 'chrome',
      ),
      GlobalSubsetNode(
        id: 'cdn-edge-1',
        tier: 'free',
        transport: 'vless_xhttp_cdn',
        weight: 20,
        host: 'cdn-edge.example.net',
        port: 443,
        uuid: '11111111-1111-4111-8111-111111111111',
        sni: 'cdn-edge.example.net',
        path: '/v2-stream',
        ech: true,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase M6.5-D — Smart Connect State Machine, Servers IA & Live WARP Pill', () {
    test('computes local Zero-PII SHA-256 network keys and remembers per-network winner in SettingsRepository', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final store = SmartConnectMemoryStore(repository: repo);

      final wifiKey = await SmartConnectEngine.computeLocalNetworkKey(
        interfaceType: 'wifi',
        localNetworkIdentifier: 'Office-Secret-SSID',
      );
      final lteKey = await SmartConnectEngine.computeLocalNetworkKey(
        interfaceType: 'cellular',
        localNetworkIdentifier: 'MCI-432-11',
      );

      // Pure 64-char SHA-256 hex digest with zero raw SSID/carrier leaks
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(wifiKey), isTrue);
      expect(wifiKey.contains('Office'), isFalse);
      expect(lteKey.contains('MCI'), isFalse);
      expect(wifiKey, isNot(lteKey));

      final engine = SmartConnectEngine(memoryStore: store);
      final nodes = _sampleV2Config()
          .globalSubset
          .map((n) => n.toEmergencyRescueNode())
          .whereType<EmergencyRescueNode>()
          .toList();

      // Without cached winner: obeys remote smart_connect_priority ['warp', 'global_reality', 'global_cdn']
      final coldPlan = await engine.buildExecutionPlan(
        remoteConfig: _sampleV2Config(),
        settings: const AppSettings(),
        globalNodes: nodes,
        hasWarmWarpCache: false,
        overrideNetworkKey: wifiKey,
      );
      expect(
        coldPlan.steps.map((s) => s.transport),
        <SmartConnectTransport>[
          SmartConnectTransport.warp,
          SmartConnectTransport.globalReality,
          SmartConnectTransport.globalCdn,
        ],
      );
      // Cold-start WARP receives 20s exception; Global tiers receive 4.5s cutoff
      expect(coldPlan.steps[0].isColdStartWarp, isTrue);
      expect(coldPlan.steps[0].timeoutMs, 20000);
      expect(coldPlan.steps[1].timeoutMs, 4500);
      expect(coldPlan.steps[2].timeoutMs, 4500);

      // Warm WARP switches to 4.5s cutoff budget too
      final warmPlan = await engine.buildExecutionPlan(
        remoteConfig: _sampleV2Config(),
        settings: const AppSettings(),
        globalNodes: nodes,
        hasWarmWarpCache: true,
        overrideNetworkKey: wifiKey,
      );
      expect(warmPlan.steps[0].isColdStartWarp, isFalse);
      expect(warmPlan.steps[0].timeoutMs, 4500);

      // Persist winning transport for Wi-Fi network without affecting LTE network
      await engine.recordWinningTransport(
        networkKey: wifiKey,
        transport: SmartConnectTransport.globalReality,
      );

      final wifiCachedPlan = await engine.buildExecutionPlan(
        remoteConfig: _sampleV2Config(),
        settings: const AppSettings(),
        globalNodes: nodes,
        hasWarmWarpCache: true,
        overrideNetworkKey: wifiKey,
      );
      expect(wifiCachedPlan.cachedWinner, SmartConnectTransport.globalReality);
      expect(
        wifiCachedPlan.steps.first.transport,
        SmartConnectTransport.globalReality,
      );

      final ltePlan = await engine.buildExecutionPlan(
        remoteConfig: _sampleV2Config(),
        settings: const AppSettings(),
        globalNodes: nodes,
        hasWarmWarpCache: true,
        overrideNetworkKey: lteKey,
      );
      expect(ltePlan.cachedWinner, isNull);
      expect(ltePlan.steps.first.transport, SmartConnectTransport.warp);
    });

    test('honors remote smart_connect_priority order, enforces fast cutoff cascade, and keeps .ir Smart Route', () async {
      final config = _sampleV2Config(
        priority: const <String>['global_cdn', 'global_reality', 'warp'],
      );
      final routing = EffectiveRemoteRouting.resolve(
        settings: const AppSettings(routeMode: AzadiRouteMode.smartConnect),
        remoteConfig: config,
      );
      final plan = await EffectiveRemoteRouting.resolveSmartConnectPlan(
        settings: const AppSettings(routeMode: AzadiRouteMode.smartConnect),
        remoteConfig: config,
        routing: routing,
        runFastProbe: false,
      );

      expect(
        plan.steps.map((s) => s.transport),
        <SmartConnectTransport>[
          SmartConnectTransport.globalCdn,
          SmartConnectTransport.globalReality,
          SmartConnectTransport.warp,
        ],
      );
      expect(plan.orderedGlobalNodes.first.isVlessCdn, isTrue);

      // Test fast-cutoff cascade timeout -> advances to next path & records winner
      final customTimedPlan = SmartConnectPlan(
        networkKey: plan.networkKey,
        steps: const <SmartConnectStep>[
          SmartConnectStep(
            transport: SmartConnectTransport.globalCdn,
            engine: VpnCoreEngine.globalReality,
            timeoutMs: 60,
          ),
          SmartConnectStep(
            transport: SmartConnectTransport.globalReality,
            engine: VpnCoreEngine.globalReality,
            timeoutMs: 500,
          ),
        ],
        priorityKeys: const <String>['global_reality'],
        orderedGlobalNodes: plan.orderedGlobalNodes,
      );

      final engine = SmartConnectEngine();
      final tried = <SmartConnectTransport>[];
      final winner = await engine.runFastCutoffCascade<String>(
        plan: customTimedPlan,
        attemptStep: (step) async {
          tried.add(step.transport);
          if (step.transport == SmartConnectTransport.globalCdn) {
            await Future<void>.delayed(const Duration(seconds: 2));
            return 'too-late';
          }
          return 'ok-reality';
        },
      );

      expect(tried, <SmartConnectTransport>[
        SmartConnectTransport.globalCdn,
        SmartConnectTransport.globalReality,
      ]);
      expect(winner, 'ok-reality');
      expect(
        engine.memoryStore.getWinner(plan.networkKey),
        SmartConnectTransport.globalReality,
      );

      // Verify Smart Route .ir bypass remains intact in CoreOrchestrator cascade
      final orchestrator = CoreOrchestrator();
      final builtConfigs = <Map<String, Object?>>[];
      await orchestrator.connectWithFallback(
        androidSdkInt: 34,
        smartRouteEnabled: true,
        geoipIrRulePath: '/rules/geoip-ir.srs',
        geositeIrRulePath: '/rules/geosite-ir.srs',
        emergencyNodes: const <EmergencyRescueNode>[],
        globalNodes: plan.orderedGlobalNodes,
        customPriorityKeys: plan.priorityKeys,
        smartConnectPlan: plan,
        startTransport: ({
          required engine,
          required singboxConfigJson,
          required hevSocks5Yaml,
          required socksPort,
          required mtu,
          required connectTimeoutMs,
        }) async {
          builtConfigs.add(
            jsonDecode(singboxConfigJson) as Map<String, Object?>,
          );
          return CoreAttemptOutcome(
            engine: engine,
            transportLabel: 'Smart Connected',
            latencyMs: 55,
          );
        },
      );
      final routeRules = (builtConfigs.single['route'] as Map)['rules'] as List;
      expect(
        routeRules.any(
          (r) =>
              (r as Map)['domain_suffix'] is List &&
              (r['domain_suffix'] as List).contains('.ir'),
        ),
        isTrue,
      );
    });

    testWidgets('Servers screen renders Smart Connect, WARP & Global cards + collapsible Pro Countries Accordion (EN & FA, Desktop & Mobile)', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      for (final isDesktop in <bool>[true, false]) {
        for (final localeCode in <String>['en', 'fa']) {
          await tester.binding.setSurfaceSize(
            isDesktop ? const Size(1100, 760) : const Size(390, 844),
          );
          await prefs.setString('appearance.localeCode', localeCode);

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('home-scope-$isDesktop'),
              overrides: [
                settingsRepositoryProvider.overrideWithValue(
                  SettingsRepository(prefs),
                ),
              ],
              child: MaterialApp(
                locale: Locale(localeCode),
                localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                theme: AzadiTheme.build(
                  brightness: Brightness.dark,
                  locale: Locale(localeCode),
                ),
                home: Scaffold(
                  key: ValueKey('servers-$isDesktop-$localeCode'),
                  body: isDesktop
                      ? DesktopServersScreen(key: ValueKey('srv-body-$isDesktop-$localeCode'))
                      : MobileServersScreen(key: ValueKey('srv-body-$isDesktop-$localeCode')),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // 3 Pinned Primary Cards
          expect(
            find.text(localeCode == 'fa' ? 'اتصال هوشمند' : 'Smart Connect'),
            findsOneWidget,
          );
          expect(
            find.text(
              localeCode == 'fa'
                  ? 'سریع‌ترین مسیر خودکار'
                  : 'Fastest automatic path',
            ),
            findsOneWidget,
          );
          expect(find.text('WARP'), findsOneWidget);
          expect(
            find.text(
              localeCode == 'fa'
                  ? 'نامحدود • بدون محدودیت سرعت'
                  : 'Unlimited • No Speed Limit',
            ),
            findsOneWidget,
          );
          expect(find.byType(AzadiWarpEmblemIcon), findsOneWidget);
          expect(find.text('Global'), findsOneWidget);
          expect(
            find.text(
              localeCode == 'fa'
                  ? 'ضدتحریم • توزیع بار خودکار'
                  : 'Anti-Sanctions • Auto-Balanced',
            ),
            findsOneWidget,
          );

          // Pro Countries Accordion collapsed by default on Free tab
          final proHeader = find.text(
            localeCode == 'fa' ? 'کشورهای Pro' : 'Pro Countries',
          );
          expect(proHeader, findsOneWidget);
          expect(
            find.text(localeCode == 'fa' ? 'آلمان' : 'Germany'),
            findsNothing,
          );

          // Expanding Pro Countries Accordion shows grouped flags & lock badges cleanly
          await tester.ensureVisible(proHeader);
          await tester.tap(proHeader);
          await tester.pumpAndSettle();

          expect(
            find.text(localeCode == 'fa' ? 'اروپا' : 'EUROPE'),
            findsOneWidget,
          );
          expect(
            find.text(localeCode == 'fa' ? 'آمریکا و آسیا' : 'AMERICAS & ASIA'),
            findsOneWidget,
          );
          final germanyTile = find.text(localeCode == 'fa' ? 'آلمان' : 'Germany');
          expect(germanyTile, findsOneWidget);

          await tester.ensureVisible(germanyTile);
          await tester.tap(germanyTile);
          await tester.pump();
          expect(
            find.textContaining(localeCode == 'fa' ? 'آلمان (Pro)' : 'Germany (Pro)'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
      await tester.binding.setSurfaceSize(null);
    });

    Future<void> verifyHomeLiveWarpPill(
      WidgetTester tester, {
      required bool isDesktop,
    }) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _ControlledWarpAdapter();
      addTearDown(adapter.controller.close);
      await tester.binding.setSurfaceSize(
        isDesktop ? const Size(1100, 740) : const Size(360, 780),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              SettingsRepository(prefs),
            ),
            audioServiceProvider.overrideWithValue(
              AzadiAudioService(_NoopAudioBridge()),
            ),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AzadiTheme.build(
              brightness: Brightness.dark,
              locale: const Locale('en'),
            ),
            home: Scaffold(
              body: isDesktop
                  ? DesktopHomeScreen(onOpenServers: () {})
                  : MobileHomeScreen(onOpenServers: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(
          find.byType(isDesktop ? DesktopHomeScreen : MobileHomeScreen),
        ),
      );
      unawaited(container.read(vpnControllerProvider.notifier).handlePrimaryTap());
      await tester.pump();
      expect(container.read(vpnControllerProvider).isConnecting, isTrue);

      adapter.controller.add(
        const VpnEngineStatusUpdate(
          status: VpnConnectionStatus.connecting,
          activeTransport: 'Aether MASQUE',
          warpStage: WarpConnectionStage.scanningEndpoints,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(
        container.read(vpnControllerProvider).warpStage,
        WarpConnectionStage.scanningEndpoints,
      );
      expect(find.byKey(const Key('warp_live_stage_pill')), findsOneWidget);
      expect(find.text('WARP is finding the best path...'), findsOneWidget);

      adapter.controller.add(
        const VpnEngineStatusUpdate(
          status: VpnConnectionStatus.connecting,
          activeTransport: 'Aether MASQUE',
          warpStage: WarpConnectionStage.quickReconnecting,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('WARP quick-reconnecting (~3s)...'), findsOneWidget);

      adapter.pendingConnect?.complete(
        const VpnConnectResult(
          transportLabel: 'Aether MASQUE',
          latencyMs: 42,
          warpStage: WarpConnectionStage.connected,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('warp_live_stage_pill')), findsNothing);
      expect(tester.takeException(), isNull);
    }

    testWidgets(
      'DesktopHomeScreen displays live AzadiWarpStatusPill for scanningEndpoints and quickReconnecting without overflow',
      (tester) => verifyHomeLiveWarpPill(tester, isDesktop: true),
    );

    testWidgets(
      'MobileHomeScreen displays live AzadiWarpStatusPill for scanningEndpoints and quickReconnecting without overflow',
      (tester) => verifyHomeLiveWarpPill(tester, isDesktop: false),
    );
  });
}
