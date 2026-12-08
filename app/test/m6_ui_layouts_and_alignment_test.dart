import 'dart:async';
import 'dart:math' as math;

import 'package:azadi_vpn/app.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/constants/brand_constants.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/remote_config/update_service.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/telemetry/live_traffic_monitor.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/stage1_relays.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/platform/windows/windows_apps_scanner.dart';
import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/ui/desktop/desktop_about_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_home_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_logs_screen.dart';
import 'package:azadi_vpn/ui/desktop/desktop_tray_popover.dart';
import 'package:azadi_vpn/ui/icons/azadi_icon.dart';
import 'package:azadi_vpn/ui/icons/azadi_icons.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_servers_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_settings_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_shell.dart';
import 'package:azadi_vpn/ui/screens/splash_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_dialogs.dart';
import 'package:azadi_vpn/ui/shared/azadi_formatters.dart';
import 'package:azadi_vpn/ui/shared/azadi_tower_painter.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/shared/country_flag_icon.dart';
import 'package:azadi_vpn/ui/shared/split_tunneling_dialog.dart';
import 'package:azadi_vpn/ui/shared/vpn_routing_ui_helpers.dart';
import 'package:azadi_vpn/ui/theme/azadi_colors.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:azadi_vpn/ui/theme/azadi_typography.dart';
import 'package:azadi_vpn/ui/widgets/connect_button/azadi_connect_button.dart';
import 'package:azadi_vpn/ui/widgets/debug/m2_debug_controller_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> isOsAudioAllowed() async => true;

  @override
  Future<bool> play(AzadiSoundEffect effect) async => true;

  @override
  Future<void> dispose() async {}
}

class _FakeDesktopWindowBridge extends PlatformWindowBridge {
  bool trayPopoverEntered = false;
  bool mainWindowEntered = false;

  @override
  Future<void> enterTrayPopover() async {
    trayPopoverEntered = true;
    await super.enterTrayPopover();
  }

  @override
  Future<void> enterMainWindow() async {
    mainWindowEntered = true;
    await super.enterMainWindow();
  }
}

class _RecordingAndroidVpnBridge extends AndroidVpnBridge {
  bool openedSettings = false;
  int moveTaskToBackCalls = 0;

  @override
  Future<void> openAndroidVpnSettings() async {
    openedSettings = true;
  }

  @override
  Future<bool> moveTaskToBack({bool nonRoot = true}) async {
    moveTaskToBackCalls++;
    return true;
  }
}

class _FakeHydratableConnectedVpnAdapter
    implements VpnEngineAdapter, StatusHydratableAdapter {
  VpnEngineStatusUpdate? hydratedStatus;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus() async => hydratedStatus;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    onProgress?.call('Aether MASQUE');
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE',
      latencyMs: 42,
    );
  }

  @override
  Future<void> disconnect() async {}
}

class _FakeAndroidLifecycleWatchdogAdapter
    implements
        VpnEngineAdapter,
        StatusHydratableAdapter,
        SmartReconnectCapableAdapter {
  VpnEngineStatusUpdate? hydratedStatus;
  int healthCheckCalls = 0;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<VpnEngineStatusUpdate?> fetchCurrentStatus() async => hydratedStatus;

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async {
    healthCheckCalls++;
    return true;
  }

  @override
  void prepareGatewayRescan() {}

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE',
      latencyMs: 38,
    );
  }

  @override
  Future<void> disconnect() async {}
}

class _FakeConnectedVpnAdapter implements VpnEngineAdapter {
  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    onProgress?.call('Aether MASQUE');
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE',
      latencyMs: 42,
    );
  }

  @override
  Future<void> disconnect() async {}
}

double _relativeLuminance(Color c) {
  double linearize(double channel) {
    return channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(c.r);
  final g = linearize(c.g);
  final b = linearize(c.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color fg, Color bg) {
  final l1 = _relativeLuminance(fg);
  final l2 = _relativeLuminance(bg);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M6 Core Helpers, Contrast, Formatting & Scrubbed Logs', () {
    test('WCAG 2.1 AAA CTA contrast, tabular figures & Persian digits', () {
      expect(
        _contrastRatio(
          AzadiPaletteExtension.dark.onCta,
          AzadiPaletteExtension.dark.ctaBackground,
        ),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        _contrastRatio(
          AzadiPaletteExtension.light.onCta,
          AzadiPaletteExtension.light.ctaBackground,
        ),
        greaterThanOrEqualTo(5.2),
      );

      expect(
        AzadiFormatters.localizeDigits('01:23:45', isFa: true),
        '۰۱:۲۳:۴۵',
      );
      expect(
        AzadiFormatters.formatSpeedBytesPerSec(
          1835008,
          isFa: false,
          connected: true,
        ),
        '1.75 MB/s',
      );
      expect(
        AzadiFormatters.formatSpeedBytesPerSec(
          430080,
          isFa: true,
          connected: true,
        ),
        '۴۲۰ KB/s',
      );
      expect(
        AzadiFormatters.formatSpeedBytesPerSec(
          2500000,
          isFa: false,
          connected: false,
        ),
        '-- MB/s',
      );

      final tabular = AzadiTypography.tabularMetricsStyle();
      expect(tabular.fontFeatures, contains(const FontFeature.tabularFigures()));

      final groups = Stage1RelaysNotifier().buildGroups(
        remoteConfig: RemoteConfigPayload.defaults(),
      );
      final resolved = resolveActiveRelayDisplay(
        preferredRelayId: 'auto',
        groups: groups,
        pingsMs: const <String, int>{'aether_masque': 41},
        isFa: false,
        liveLatencyMs: 39,
        vpnStatus: VpnConnectionStatus.connected,
        activeTransport: 'Aether MASQUE (TUN)',
      );
      expect(resolved.title, 'Aether MASQUE (H3 / H2)');
      expect(resolved.countryCode, 'turbo');
      expect(resolved.pingMs, 39);

      // Zero hardcoded initial ping (`46 ms` removed) -> neutral `-- ms` until probed.
      expect(const RelaysUiState().pingsMs, isEmpty);
      expect(AzadiFormatters.formatPingMs(null, isFa: false), '-- ms');
      final idleUnprobed = resolveActiveRelayDisplay(
        preferredRelayId: 'auto',
        groups: groups,
        pingsMs: const <String, int>{},
        isFa: false,
      );
      expect(idleUnprobed.pingMs, isNull);

      // Realistic VPN ping color thresholds (<=400ms green, 401-800ms amber, >800ms red).
      expect(
        AzadiFormatters.latencyColor(400, AzadiPaletteExtension.dark),
        AzadiColors.statusConnected,
      );
      expect(
        AzadiFormatters.latencyColor(401, AzadiPaletteExtension.dark),
        AzadiColors.statusConnecting,
      );
      expect(
        AzadiFormatters.latencyColor(800, AzadiPaletteExtension.dark),
        AzadiColors.statusConnecting,
      );
      expect(
        AzadiFormatters.latencyColor(801, AzadiPaletteExtension.dark),
        AzadiColors.statusError,
      );
      expect(
        AzadiFormatters.latencyColor(400, AzadiPaletteExtension.light),
        const Color(0xFF047857),
      );
      expect(
        AzadiFormatters.latencyColor(650, AzadiPaletteExtension.light),
        const Color(0xFFB45309),
      );
      expect(
        AzadiFormatters.latencyColor(850, AzadiPaletteExtension.light),
        const Color(0xFFB91C1C),
      );
    });

    test('Stage1RelaysNotifier measures Turbo & Global TCP RTT cleanly and resets missing Global to -- ms',
        () async {
      final probedTargets = <String>[];
      final containerWithGlobal = ProviderContainer(
        overrides: [
          stage1TcpPingProbeProvider.overrideWithValue((host, port, _) async {
            probedTargets.add('$host:$port');
            if (host == '203.0.113.50' && port == 8443) return 77;
            return 34;
          }),
        ],
      );
      addTearDown(containerWithGlobal.dispose);

      final configWithGlobal = RemoteConfigPayload.tryParse(<String, Object?>{
        'schema_version': 1,
        'vpn_routing': <String, Object?>{
          'clean_warp_endpoints': <String>['162.159.193.1:443'],
          'global_nodes': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'vps-de-1',
              'country': 'DE',
              'server': '203.0.113.50',
              'server_port': 8443,
              'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
              'flow': 'xtls-rprx-vision',
              'sni': 'www.microsoft.com',
              'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
            },
          ],
        },
      })!;

      await containerWithGlobal
          .read(stage1RelaysProvider.notifier)
          .runPingTests(remoteConfig: configWithGlobal);
      final afterGlobal = containerWithGlobal.read(stage1RelaysProvider);
      expect(probedTargets, contains('162.159.193.1:443'));
      expect(probedTargets, contains('203.0.113.50:8443'));
      expect(afterGlobal.pingsMs['aether_masque'], 34);
      expect(afterGlobal.pingsMs['global_reality'], 77);

      // When Global node is removed from config, global_reality clears back to null (`-- ms`).
      await containerWithGlobal
          .read(stage1RelaysProvider.notifier)
          .runPingTests(remoteConfig: RemoteConfigPayload.defaults());
      expect(
        containerWithGlobal.read(stage1RelaysProvider).pingsMs['global_reality'],
        isNull,
      );
    });

    test('InMemoryLogStore scrubs client IPs and destination domains cleanly',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final store = container.read(inMemoryLogStoreProvider.notifier);
      store.clear();
      store.add(
        level: AzadiLogLevel.info,
        module: 'Tunnel',
        message:
            'Connected from 203.0.113.45 to https://secret.example.org/watch?v=1',
      );
      store.add(
        level: AzadiLogLevel.warn,
        module: 'DNS',
        message: 'Resolved host blocked-news.ir over client 2001:db8::1',
      );

      final entries = container.read(inMemoryLogStoreProvider).entries;
      expect(entries, hasLength(2));
      for (final e in entries) {
        expect(e.message, isNot(contains('203.0.113.45')));
        expect(e.message, isNot(contains('secret.example.org')));
        expect(e.message, isNot(contains('2001:db8::1')));
        expect(e.message, anyOf(contains('<IP>'), contains('<URL>')));
      }
    });

    test('sing-box builder configures custom DNS and Clash loopback controller',
        () {
      final map = SingBoxConfigBuilder.buildMap(
        const SingBoxConfigInput(
          socksPort: 10809,
          smartRouteEnabled: false,
          geoipIrRulePath: '',
          geositeIrRulePath: '',
          dnsServer: '9.9.9.9',
          clashApiPort: 18290,
        ),
      );
      final exp = map['experimental'] as Map<String, dynamic>;
      final clash = exp['clash_api'] as Map<String, dynamic>;
      expect(clash['external_controller'], '127.0.0.1:18290');
      final dns = map['dns'] as Map<String, dynamic>;
      final servers = dns['servers'] as List<dynamic>;
      final remote = servers.first as Map<String, dynamic>;
      expect(remote['server'], '9.9.9.9');
    });
  });

  group('M6 Desktop Suite (1140x740, 5 Tabs, Tray Popover & Stage 1 Rules)', () {
    testWidgets(
        'renders 5 clean tabs without Routing, switches views, opens Tray Popover, and rejects dummy strings',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.binding.setSurfaceSize(const Size(1060, 700));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'en',
        'appearance.themeMode': 'dark',
      });
      final prefs = await SharedPreferences.getInstance();
      final windowBridge = _FakeDesktopWindowBridge();
      addTearDown(windowBridge.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            windowBridgeProvider.overrideWithValue(windowBridge),
            vpnEngineAdapterProvider.overrideWithValue(
              _FakeConnectedVpnAdapter(),
            ),
          ],
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Zero Material Icons anywhere in M6 Desktop tree.
      expect(find.byType(Icon), findsNothing);
      // M2DebugControllerBar collapsed by default behind DEBUG dock.
      expect(find.byType(AzadiDebugOverlayDock), findsOneWidget);
      expect(find.byType(M2DebugControllerBar), findsNothing);

      // 5 Sidebar Tabs only (no standalone Routing in v1.0).
      expect(find.text('Home'), findsWidgets);
      expect(find.text('Servers'), findsWidgets);
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('Logs'), findsWidgets);
      expect(find.text('About'), findsWidgets);
      expect(find.text('Routing'), findsNothing);
      expect(find.text('Free Plan'), findsOneWidget);
      expect(find.text('Pro coming soon'), findsOneWidget);

      // Idle IP displays strictly masked --.--.--.-- (never ISP IP).
      // Idle ping displays -- ms cleanly (never fake 46 ms), and Rescan is not on Home.
      expect(find.text('--.--.--.--'), findsOneWidget);
      expect(find.text('-- ms'), findsOneWidget);
      expect(find.text('46 ms'), findsNothing);

      // Desktop second Quick Toggle is real Kill Switch (updates settings).
      expect(find.text('Smart Route'), findsOneWidget);
      expect(find.text('Kill Switch'), findsOneWidget);
      expect(find.text('Block traffic if tunnel drops'), findsOneWidget);
      expect(find.text('Auto-Connect'), findsNothing);
      expect(find.byTooltip('Rescan Gateway'), findsNothing);
      expect(find.text('Rescan Gateway'), findsNothing);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is AzadiSwitchPill && w.semanticLabel == 'Kill Switch',
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(SettingsRepository(prefs).load().killSwitchEnabled, isTrue);

      // Connect via Squircle ConnectButton -> enters Connected + Stage 1 label.
      await tester.tap(find.bySemanticsLabel('Connect to Azadi VPN'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Protected & Encrypted'), findsOneWidget);
      final connectedHeadline = tester.widget<Text>(
        find.text('Protected & Encrypted'),
      );
      expect(
        connectedHeadline.style?.color,
        AzadiPaletteExtension.dark.textMain,
      );
      expect(find.text('Aether MASQUE'), findsWidgets);

      // Switch to Servers tab: Stitch v2 4-tab layout defaulting to Free (Smart Connect + Turbo + Global)
      await tester.tap(find.text('Servers').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('Pro'), findsOneWidget);
      expect(find.text('Test Ping'), findsOneWidget);
      final tabContainer = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(AzadiServersFilterTabBar),
              matching: find.byType(Container),
            )
            .first,
      );
      final tabDeco = tabContainer.decoration! as BoxDecoration;
      expect(
        tabDeco.color?.toARGB32(),
        AzadiPaletteExtension.dark.cardSurface.toARGB32(),
      );
      expect(tabDeco.borderRadius, BorderRadius.circular(12));
      final pingText = tester.widget<Text>(find.text('Test Ping'));
      expect(
        pingText.style?.color?.toARGB32(),
        AzadiPaletteExtension.dark.textSub.toARGB32(),
      );
      final searchRect = tester.getRect(find.byType(AzadiServersSearchField));
      final tabsRect = tester.getRect(find.byType(AzadiServersFilterTabBar));
      final pingRect = tester.getRect(find.byType(AzadiServersTestPingButton));
      expect(searchRect.height, 40.0);
      expect(tabsRect.height, 40.0);
      expect(pingRect.height, 40.0);
      expect(searchRect.top, pingRect.top);
      expect(searchRect.bottom, pingRect.bottom);
      final searchIconRect = tester.getRect(
        find.descendant(
          of: find.byType(AzadiServersSearchField),
          matching: find.byWidgetPredicate(
            (w) => w is AzadiIcon && w.iconId == AzadiIconId.search,
          ),
        ),
      );
      final searchHintRect = tester.getRect(
        find.descendant(
          of: find.byType(AzadiServersSearchField),
          matching: find.text('Search country or city...'),
        ),
      );
      expect(
        (searchHintRect.center.dy - searchIconRect.center.dy).abs(),
        lessThanOrEqualTo(1.5),
      );
      expect(find.text('Smart Connect'), findsOneWidget);
      expect(find.text('Recommended'), findsOneWidget);
      expect(find.text('Turbo'), findsOneWidget);
      expect(find.text('Max Speed'), findsOneWidget);
      expect(find.text('Global'), findsOneWidget);
      expect(find.text('Global Exit'), findsOneWidget);
      expect(find.text('Unlock Pro Features'), findsOneWidget);
      expect(find.text('Upgrade to Pro'), findsOneWidget);
      expect(find.text('-- ms'), findsWidgets);
      expect(find.text('42 ms'), findsNothing);
      expect(find.text('44 ms'), findsNothing);
      expect(find.text('78 ms'), findsNothing);
      expect(find.text('Connection Mode'), findsNothing);
      expect(find.text('Aether Protocol'), findsNothing);
      expect(find.text('Aether (Direct)'), findsNothing);
      expect(find.text('Psiphon Only'), findsNothing);
      expect(find.text('Exit Location'), findsNothing);
      expect(find.text('Custom'), findsNothing);
      expect(find.text('Add Custom Config'), findsNothing);
      expect(find.text('Cloudflare WARP Network'), findsNothing);
      expect(find.text('Psiphon Global Network'), findsNothing);
      expect(find.text('Tor Only'), findsNothing);

      // Selecting Global sets globalReality (sing-box VLESS+Reality).
      await tester.tap(find.text('Global'));
      await tester.pump(const Duration(milliseconds: 250));
      final globalLoaded = SettingsRepository(prefs).load();
      expect(globalLoaded.isGlobalAntiSanction, isTrue);
      expect(globalLoaded.routeMode, AzadiRouteMode.globalReality);

      // Tapping Pro tab switches to Pro Locations (1:1 flags + Coming Soon); tapping Germany shows notice without overwriting active plan.
      await tester.tap(find.text('Pro'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Pro Locations'), findsOneWidget);
      expect(find.text('Coming Soon'), findsOneWidget);
      expect(find.text('Germany'), findsOneWidget);
      await tester.tap(find.text('Germany'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.textContaining('Germany (Pro) is coming soon'),
        findsOneWidget,
      );
      expect(SettingsRepository(prefs).load().isGlobalAntiSanction, isTrue);

      // Favorites tab shows clean Stage 1 empty state and returns to Free tab via CTA.
      await tester.tap(find.text('Favorites'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('No favorite servers yet'), findsOneWidget);
      await tester.tap(find.text('View Free Modes'));
      await tester.pump(const Duration(milliseconds: 150));

      // Switching back to Turbo restores direct fast MASQUE mode.
      await tester.tap(find.text('Turbo'));
      await tester.pump(const Duration(milliseconds: 250));
      final turboLoaded = SettingsRepository(prefs).load();
      expect(turboLoaded.isGlobalAntiSanction, isFalse);
      expect(turboLoaded.routeMode, AzadiRouteMode.autoDirect);

      // Switch to Settings tab: collapsed Advanced Anti-Censorship (single chevron), Split Tunneling row present under Smart Route.
      await tester.tap(find.text('Settings').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Split Tunneling'), findsOneWidget);
      expect(find.text('Off'), findsWidgets);
      expect(find.text('Preferred Transport'), findsNothing);
      expect(find.text('GENERAL'), findsOneWidget);
      expect(find.text('CONNECTION'), findsOneWidget);
      expect(find.text('NETWORK'), findsOneWidget);
      expect(find.text('SUPPORT, PRIVACY & ABOUT'), findsOneWidget);
      expect(find.text('Advanced Anti-Censorship'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AzadiAntiCensorshipSettingsCard),
          matching: find.byWidgetPredicate(
            (w) => w is AzadiIcon && w.iconId == AzadiIconId.chevronForward,
          ),
        ),
        findsOneWidget,
      );
      expect(
        AzadiPaletteExtension.light.softHover.toARGB32(),
        AzadiColors.marble200.withValues(alpha: 0.65).toARGB32(),
      );
      expect(
        AzadiPaletteExtension.light.softHoverRest.toARGB32(),
        AzadiColors.marble200.withValues(alpha: 0.0).toARGB32(),
      );
      expect(
        AzadiPaletteExtension.light.cardSurfaceHover.a,
        1.0,
      );
      expect(find.text('DPI Noise Profile'), findsNothing);
      expect(find.text('Rescan Gateway'), findsNothing);
      expect(find.text('System'), findsWidgets);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('فارسی'), findsOneWidget);
      expect(find.text('Close Button Behavior'), findsOneWidget);
      expect(find.text('Check for Updates'), findsOneWidget);
      expect(find.text('Check'), findsOneWidget);
      expect(find.text('Report an Issue'), findsOneWidget);
      expect(find.text('Invite Friends'), findsOneWidget);
      expect(find.text('About Azadi VPN'), findsOneWidget);

      // Expanding Advanced Anti-Censorship reveals Rescan Gateway enabled on Turbo connected.
      await tester.tap(find.text('Advanced Anti-Censorship'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Rescan Gateway'), findsOneWidget);
      expect(find.text('Rescan'), findsOneWidget);
      expect(find.text('Custom TUN MTU'), findsOneWidget);
      expect(find.text('1360'), findsNothing);
      expect(find.text('IPv4'), findsOneWidget);
      expect(find.text('Dual'), findsOneWidget);
      expect(find.text('IPv6'), findsOneWidget);
      final antiCensorDivider = tester.widget<Divider>(
        find
            .descendant(
              of: find.byType(AzadiAntiCensorshipSettingsCard),
              matching: find.byType(Divider),
            )
            .first,
      );
      expect(antiCensorDivider.thickness, 1);
      expect(
        antiCensorDivider.color?.toARGB32(),
        AzadiPaletteExtension.dark.borderStrong.withValues(alpha: 0.60).toARGB32(),
      );
      final appearanceSeg = tester.widget<AzadiSegmentedControl<ThemeMode>>(
        find.byType(AzadiSegmentedControl<ThemeMode>),
      );
      final languageSeg = tester.widget<AzadiSegmentedControl<String>>(
        find.byType(AzadiSegmentedControl<String>),
      );
      final winModeSeg =
          tester.widget<AzadiSegmentedControl<WindowsConnectionMode>>(
        find.byType(AzadiSegmentedControl<WindowsConnectionMode>),
      );
      expect(appearanceSeg.height, 38);
      expect(languageSeg.height, 38);
      expect(winModeSeg.height, 38);
      expect(appearanceSeg.options.last.value, ThemeMode.system);
      expect(languageSeg.options.last.value, 'system');
      expect(find.text('Smart Route'), findsOneWidget);
      expect(
        find.text(
          'Keep local network (LAN) and regional domestic traffic direct outside the tunnel',
        ),
        findsOneWidget,
      );

      // Click desktop Close (`×`) with default `askEveryTime`: opens Close Confirmation modal.
      await tester.tap(find.byTooltip('Close'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Close Azadi VPN?'), findsOneWidget);
      expect(find.text('Minimize to System Tray'), findsOneWidget);
      expect(find.text('Recommended'), findsOneWidget);
      expect(find.text('Quit Azadi VPN completely'), findsOneWidget);
      expect(find.text('Remember my choice and don\'t ask again'), findsOneWidget);
      expect(find.textContaining('Frankfurt'), findsNothing);

      // Select Quit option -> CTA switches from Minimize to Tray -> Quit Azadi VPN
      await tester.tap(find.text('Quit Azadi VPN completely'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Quit Azadi VPN'), findsOneWidget);

      // Cancel closes modal cleanly without exiting.
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Close Azadi VPN?'), findsNothing);

      // Switch to Logs tab: memory-only Stage 1 log store without %APPDATA%.
      await tester.tap(find.text('Logs').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.textContaining('xray-core.log'), findsNothing);
      expect(find.text('Session Events'), findsOneWidget);
      expect(find.text('Stream Status'), findsOneWidget);

      // Switch to About tab: strict Stage 1 metadata (no Xray / Psiphon / v1.4.2 / azadivpn.org).
      await tester.tap(find.text('About').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('v${BrandConstants.appVersion}'), findsWidgets);
      expect(find.textContaining('sing-box'), findsWidgets);
      expect(find.textContaining('VLESS Reality'), findsWidgets);
      expect(find.textContaining('AGPL-3.0'), findsWidgets);
      expect(find.textContaining('Xray'), findsNothing);
      expect(find.textContaining('Psiphon'), findsNothing);
      expect(find.textContaining('Frankfurt #04'), findsNothing);
      expect(find.textContaining('v1.4.2'), findsNothing);
      expect(find.textContaining('azadivpn.org'), findsNothing);
      expect(find.textContaining('No-Logs Audited'), findsNothing);

      // Verify Report an Issue button opens Zero-IP modal cleanly on About tab too.
      expect(find.text('Report an Issue'), findsOneWidget);
      await tester.tap(find.text('Report an Issue'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        find.text('Attach scrubbed diagnostics log (No IP / No domains)'),
        findsOneWidget,
      );
      expect(find.text('Send Report'), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
      await tester.tap(find.text('Cancel').last);
      await tester.pump(const Duration(milliseconds: 200));

      // Toggle real Tray Popover surface (372x560 style) via header button.
      await tester.tap(find.byTooltip('System Tray Popover'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(windowBridge.trayPopoverEntered, isTrue);
      expect(find.byType(DesktopTrayPopoverWindow), findsOneWidget);
    });

    testWidgets(
        'Persian Desktop Home renders کیل سوئیچ, exact 24px bottom padding in 1140x740, Vazirmatn tabular timer, and textMain connected headline',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.binding.setSurfaceSize(const Size(1140, 740));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'fa',
        'appearance.themeMode': 'dark',
      });
      final prefs = await SharedPreferences.getInstance();
      final windowBridge = _FakeDesktopWindowBridge();
      addTearDown(windowBridge.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            windowBridgeProvider.overrideWithValue(windowBridge),
            vpnEngineAdapterProvider.overrideWithValue(
              _FakeConnectedVpnAdapter(),
            ),
          ],
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('کیل سوئیچ'), findsOneWidget);
      expect(find.text('مسدودسازی اینترنت در قطع ناگهانی'), findsOneWidget);

      final homeRect = tester.getRect(find.byType(DesktopHomeScreen));
      final dockRect = tester.getRect(
        find.byKey(const Key('desktop_home_bottom_dock')),
      );
      expect(homeRect.bottom - dockRect.bottom, closeTo(24.0, 0.5));

      await tester.tap(find.bySemanticsLabel('اتصال به Azadi VPN'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('اتصال امن برقرار است'), findsOneWidget);
      final faHeadline = tester.widget<Text>(
        find.text('اتصال امن برقرار است'),
      );
      expect(faHeadline.style?.color, AzadiPaletteExtension.dark.textMain);

      final timerText = tester.widget<Text>(
        find.descendant(
          of: find.byType(DesktopHomeScreen),
          matching: find.text('۰۰:۰۰:۰۰'),
        ),
      );
      expect(timerText.style?.fontFamily, 'Vazirmatn');
      expect(
        timerText.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    testWidgets(
        'Persian Light DesktopLogsScreen aligns RTL header/row columns 1:1, uses #FFFFFF table body, fills height, and switches 0-warn badge color',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'fa',
        'appearance.themeMode': 'light',
      });
      final prefs = await SharedPreferences.getInstance();
      final windowBridge = _FakeDesktopWindowBridge();
      addTearDown(windowBridge.dispose);

      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider
              .overrideWithValue(SettingsRepository(prefs)),
          platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
          windowBridgeProvider.overrideWithValue(windowBridge),
        ],
      );
      addTearDown(container.dispose);

      container.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.info,
            module: 'core',
            message: 'Test info message without warnings',
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // Navigate to Logs tab in Persian sidebar
      await tester.tap(find.text('گزارش‌ها').first);
      await tester.pump(const Duration(milliseconds: 150));

      expect(tester.takeException(), isNull);
      expect(find.byType(Icon), findsNothing);
      expect(find.byType(DesktopLogsScreen), findsOneWidget);

      // 1) RTL Header <-> Row exact X alignment
      final rows = container.read(inMemoryLogStoreProvider).entries;
      final testRow = rows.firstWhere(
        (r) => r.message == 'Test info message without warnings',
      );
      expect(
        tester.getTopLeft(find.text('زمان')).dx,
        closeTo(
          tester.getTopLeft(find.text(testRow.formattedTime).first).dx,
          0.5,
        ),
      );
      expect(
        tester.getTopLeft(find.text('ماژول')).dx,
        closeTo(tester.getTopLeft(find.text(testRow.module).first).dx, 0.5),
      );
      expect(
        tester.getTopLeft(find.text('رویداد (پاک‌سازی‌شده از IP و دامنه)')).dx,
        closeTo(tester.getTopLeft(find.text(testRow.message)).dx, 0.5),
      );

      // 2) Toolbar widgets exact 40px height
      expect(
        tester.getSize(find.byType(AzadiServersSearchField)).height,
        40.0,
      );
      final copyBtn = find.ancestor(
        of: find.text('کپی'),
        matching: find.byType(AnimatedContainer),
      );
      final clearBtn = find.ancestor(
        of: find.text('پاک‌کردن'),
        matching: find.byType(AnimatedContainer),
      );
      expect(tester.getSize(copyBtn.first).height, 40.0);
      expect(tester.getSize(clearBtn.first).height, 40.0);

      // 3) Full-height table reaching 24px bottom padding
      final screenRect = tester.getRect(find.byType(DesktopLogsScreen));
      final footerRect = tester.getRect(
        find.text('فقط درون‌حافظه • بدون ذخیره روی دیسک • Zero-Logs'),
      );
      expect(screenRect.bottom - footerRect.bottom, lessThan(42.0));

      // 4) Warn badge is neutral when warnCount == 0, amber when > 0
      final zeroWarnText = tester.widget<Text>(find.text('۰ هشدار'));
      expect(zeroWarnText.style?.color, AzadiPaletteExtension.light.textSub);

      container.read(inMemoryLogStoreProvider.notifier).add(
            level: AzadiLogLevel.warn,
            module: 'probe',
            message: 'Simulated warn entry',
          );
      await tester.pump(const Duration(milliseconds: 100));
      final oneWarnText = tester.widget<Text>(find.text('۱ هشدار'));
      expect(oneWarnText.style?.color, const Color(0xFF92400E));
    });
  });

  group('M6 Android Mobile Suite (3 Tabs, Bottom Sheets, Kill Switch)', () {
    testWidgets(
        'renders 3-tab Android layout, disclosure + Always-on VPN shortcut, hides Custom & Split Tunneling',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'en',
        'appearance.themeMode': 'light',
      });
      final prefs = await SharedPreferences.getInstance();
      final androidBridge = _RecordingAndroidVpnBridge();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            androidVpnBridgeProvider.overrideWithValue(androidBridge),
          ],
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byType(MobileShell), findsOneWidget);
      expect(find.byType(MobileHomeScreen), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
      expect(find.text('Routing'), findsNothing);
      expect(find.text('Logs'), findsNothing);

      // Mobile Home quick toggle #2 launches Android OS Always-on VPN settings.
      await tester.tap(find.text('Kill Switch'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(androidBridge.openedSettings, isTrue);

      // Bottom nav Servers tab defaults to Free tab (Smart Connect + Turbo + Global)
      await tester.tap(find.text('Servers'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(MobileServersScreen), findsOneWidget);
      expect(find.text('Smart Connect'), findsOneWidget);
      expect(find.text('Turbo'), findsOneWidget);
      expect(find.text('Global'), findsOneWidget);
      expect(find.text('Custom'), findsNothing);
      expect(find.byType(Icon), findsNothing);

      // Bottom nav Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(MobileSettingsScreen), findsOneWidget);
      expect(find.text('Split Tunneling'), findsOneWidget);

      // Opens Bottom Sheet picker for Language
      await tester.tap(find.text('Language'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('English interface'), findsOneWidget);
    });

    testWidgets(
      'MobileHomeScreen & MobileShell match Stitch EN Dark (430x932) & FA Light (360x780) without InkWell or overflow, and Android Splash starts visible',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        // 1. Android 1.7s Splash starts seamlessly (icon visible at 0ms) & finishes cleanly.
        await tester.binding.setSurfaceSize(const Size(360, 780));
        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.skipSplashScreen': false,
          'appearance.localeCode': 'fa',
          'appearance.themeMode': 'light',
          'vpn.disclosureAccepted': true,
        });
        final prefsFa = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefsFa)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              androidVpnBridgeProvider
                  .overrideWithValue(_RecordingAndroidVpnBridge()),
              vpnEngineAdapterProvider.overrideWithValue(
                _FakeConnectedVpnAdapter(),
              ),
            ],
            child: const AzadiApp(),
          ),
        );
        await tester.pump();
        expect(find.byType(AzadiSplashOverlay), findsOneWidget);
        expect(find.text('آماده‌سازی هسته امن...'), findsOneWidget);
        // Complete 1700ms splash + 450ms fade handoff
        await tester.pump(const Duration(milliseconds: 1750));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(AzadiSplashOverlay), findsNothing);
        expect(find.byType(MobileHomeScreen), findsOneWidget);

        // Zero Material InkWell / Icons.* inside MobileHomeScreen & MobileShell bottom nav on FA Light compact (360x780)
        expect(
          find.descendant(
            of: find.byType(MobileHomeScreen),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.text('خانه'),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
        expect(find.byType(Icon), findsNothing);
        expect(find.text('مسیریابی هوشمند'), findsOneWidget);
        expect(find.text('کیل سوئیچ'), findsOneWidget);
        expect(find.text('خودکار: Turbo به Global'), findsOneWidget);

        // Transparent AzadiWordmarkPainter (153x24) in borderless header
        final wordmark = find.byKey(const Key('mobile_home_brand_wordmark'));
        expect(wordmark, findsOneWidget);
        expect(tester.getSize(wordmark).height, closeTo(24.0, 2.0));

        // SystemUiOverlayStyle synced to Light theme
        final lightAnnotated = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.descendant(
            of: find.byType(MobileShell),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ).first,
        );
        expect(lightAnnotated.value.statusBarColor, Colors.transparent);
        expect(lightAnnotated.value.statusBarIconBrightness, Brightness.dark);
        expect(
          lightAnnotated.value.systemNavigationBarColor,
          AzadiPaletteExtension.light.canvasDeep,
        );
        expect(
          lightAnnotated.value.systemNavigationBarIconBrightness,
          Brightness.dark,
        );

        // RTL IP alignment: value stays right next to "آدرس IP" on the right
        final faIpLabelRect = tester.getRect(find.text('آدرس IP'));
        final faIpValueRect = tester.getRect(find.text('--.--.--.--'));
        expect(
          (faIpLabelRect.left - faIpValueRect.right).abs(),
          lessThan(20.0),
        );

        // Connect in FA Light -> Persian "اتصال امن برقرار است" + tabular timer + shield
        await tester.tap(find.bySemanticsLabel('اتصال به Azadi VPN'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('اتصال امن برقرار است'), findsOneWidget);

        // 2. EN Dark at 430x932 -> "Protected & Encrypted" with white textMain + zero InkWell
        await tester.binding.setSurfaceSize(const Size(430, 932));
        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.skipSplashScreen': true,
          'appearance.localeCode': 'en',
          'appearance.themeMode': 'dark',
          'vpn.disclosureAccepted': true,
        });
        final prefsEn = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('m6_mobile_en_dark'),
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefsEn)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              androidVpnBridgeProvider
                  .overrideWithValue(_RecordingAndroidVpnBridge()),
              vpnEngineAdapterProvider.overrideWithValue(
                _FakeConnectedVpnAdapter(),
              ),
            ],
            child: const AzadiApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('Tap Azadi to Connect'), findsOneWidget);
        expect(find.text('Auto: Turbo → Global'), findsOneWidget);

        // SystemUiOverlayStyle synced to Dark theme
        final darkAnnotated = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.descendant(
            of: find.byType(MobileShell),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          ).first,
        );
        expect(darkAnnotated.value.statusBarColor, Colors.transparent);
        expect(darkAnnotated.value.statusBarIconBrightness, Brightness.light);
        expect(
          darkAnnotated.value.systemNavigationBarColor,
          AzadiPaletteExtension.dark.canvasDeep,
        );
        expect(
          darkAnnotated.value.systemNavigationBarIconBrightness,
          Brightness.light,
        );

        await tester.tap(find.bySemanticsLabel('Connect to Azadi VPN'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Protected & Encrypted'), findsOneWidget);
        final headline = tester.widget<Text>(
          find.text('Protected & Encrypted'),
        );
        expect(headline.style?.color, AzadiPaletteExtension.dark.textMain);
        expect(
          find.descendant(
            of: find.byType(MobileHomeScreen),
            matching: find.byType(InkWell),
          ),
          findsNothing,
        );
        expect(find.byType(Icon), findsNothing);
      },
    );

    testWidgets(
      'MobileServersScreen, MobileSettingsScreen & SplitTunnelingDialog match Stitch EN Dark (430x932) & FA Light (360x780) without InkWell, OutlinedButton or overflow',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        for (final variant in <({
          String locale,
          String themeMode,
          Size size,
        })>[
          (locale: 'fa', themeMode: 'light', size: const Size(360, 780)),
          (locale: 'en', themeMode: 'dark', size: const Size(430, 932)),
        ]) {
          final isFa = variant.locale == 'fa';
          await tester.binding.setSurfaceSize(variant.size);
          SharedPreferences.setMockInitialValues(<String, Object>{
            'appearance.skipSplashScreen': true,
            'appearance.localeCode': variant.locale,
            'appearance.themeMode': variant.themeMode,
            'vpn.disclosureAccepted': true,
          });
          final prefs = await SharedPreferences.getInstance();

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<String>('m6_3b_${variant.locale}_${variant.themeMode}'),
              overrides: [
                settingsRepositoryProvider
                    .overrideWithValue(SettingsRepository(prefs)),
                platformAudioBridgeProvider
                    .overrideWithValue(_SilentAudioBridge()),
                androidVpnBridgeProvider
                    .overrideWithValue(_RecordingAndroidVpnBridge()),
                vpnEngineAdapterProvider.overrideWithValue(
                  _FakeConnectedVpnAdapter(),
                ),
              ],
              child: const AzadiApp(),
            ),
          );
          await tester.pump(const Duration(milliseconds: 150));

          // 1. Navigate to Servers tab -> Free default, Pro, Favorites
          await tester.tap(find.text(isFa ? 'سرورها' : 'Servers'));
          await tester.pump(const Duration(milliseconds: 150));
          expect(find.byType(MobileServersScreen), findsOneWidget);
          expect(
            find.text(isFa ? 'اتصال هوشمند' : 'Smart Connect'),
            findsOneWidget,
          );
          expect(find.text('Turbo'), findsOneWidget);
          expect(find.text('Global'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(MobileServersScreen),
              matching: find.byType(InkWell),
            ),
            findsNothing,
          );
          expect(find.byType(OutlinedButton), findsNothing);
          expect(find.byType(Icon), findsNothing);
          expect(tester.takeException(), isNull);

          // Check Favorites empty state uses AzadiHoverRegion (not OutlinedButton)
          await tester.tap(find.text(isFa ? 'علاقه‌مندی' : 'Favorites'));
          await tester.pump(const Duration(milliseconds: 150));
          expect(find.byType(OutlinedButton), findsNothing);
          expect(
            find.descendant(
              of: find.byType(MobileServersScreen),
              matching: find.byType(InkWell),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);

          // Check Pro tab country tiles (1:1 flags + zero overflow at 360px)
          await tester.tap(find.text(isFa ? 'پرو' : 'Pro'));
          await tester.pump(const Duration(milliseconds: 150));
          expect(find.byType(CountryFlagIcon), findsWidgets);
          expect(tester.takeException(), isNull);

          // 2. Navigate to Settings tab -> single-line Stitch picker rows + Bottom Sheets, zero InkWell/OutlinedButton
          await tester.tap(find.text(isFa ? 'تنظیمات' : 'Settings'));
          await tester.pump(const Duration(milliseconds: 150));
          expect(find.byType(MobileSettingsScreen), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(MobileSettingsScreen),
              matching: find.byType(AzadiSegmentedControl<ThemeMode>),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byType(MobileSettingsScreen),
              matching: find.byType(AzadiSegmentedControl<String>),
            ),
            findsNothing,
          );
          expect(find.text(isFa ? 'ظاهر' : 'Appearance'), findsOneWidget);
          expect(find.text(isFa ? 'زبان' : 'Language'), findsOneWidget);
          expect(find.text(isFa ? 'روشن' : 'Dark'), findsOneWidget);
          expect(find.text(isFa ? 'فارسی' : 'English'), findsOneWidget);
          expect(find.text('Color theme mode'), findsNothing);
          expect(find.text('App locale & RTL/LTR'), findsNothing);
          if (isFa) {
            expect(find.text('اتصال همیشگی و کیل سوئیچ'), findsOneWidget);
          }
          expect(find.byType(OutlinedButton), findsNothing);
          expect(find.byType(Icon), findsNothing);
          expect(
            find.descendant(
              of: find.byType(MobileSettingsScreen),
              matching: find.byType(InkWell),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);

          // Appearance picker Bottom Sheet -> opens with 3 options, applies selection and closes
          await tester.tap(find.text(isFa ? 'ظاهر' : 'Appearance'));
          await tester.pumpAndSettle(const Duration(milliseconds: 150));
          expect(find.text(isFa ? 'سیستم' : 'System'), findsOneWidget);
          expect(
            find.text(isFa ? 'تیره (سرمه‌ای شب)' : 'Dark (Midnight Lapis)'),
            findsOneWidget,
          );
          expect(
            find.text(isFa ? 'روشن (مرمر جوشقان)' : 'Light (Joshaghan Marble)'),
            findsOneWidget,
          );
          await tester.tap(
            find.text(isFa ? 'تیره (سرمه‌ای شب)' : 'Light (Joshaghan Marble)'),
          );
          await tester.pumpAndSettle(const Duration(milliseconds: 150));
          expect(find.text(isFa ? 'سیستم' : 'System'), findsNothing);
          expect(find.text(isFa ? 'تیره' : 'Light'), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Language picker Bottom Sheet -> opens with 3 options (System/EN/FA), switches & closes
          await tester.tap(find.text(isFa ? 'زبان' : 'Language'));
          await tester.pumpAndSettle(const Duration(milliseconds: 150));
          expect(find.text(isFa ? 'سیستم' : 'System'), findsOneWidget);
          expect(
            find.text(isFa ? 'هماهنگ با زبان دستگاه' : 'Follow device language'),
            findsOneWidget,
          );
          expect(
            find.text(isFa ? 'رابط کاربری انگلیسی' : 'English interface'),
            findsOneWidget,
          );
          expect(find.text(isFa ? 'زبان فارسی' : 'Persian'), findsOneWidget);
          expect(find.text('English (Inter • LTR)'), findsNothing);
          expect(find.text('فارسی (IRANYekan • RTL)'), findsNothing);
          await tester.tap(
            find.text(isFa ? 'زبان فارسی' : 'English interface'),
          );
          await tester.pumpAndSettle(const Duration(milliseconds: 150));
          expect(
            find.text(isFa ? 'زبان فارسی' : 'English interface'),
            findsNothing,
          );
          expect(tester.takeException(), isNull);

          // 3. Open Split Tunneling full-screen mobile page -> back header, status badge, mode cards, footer
          final splitRow = find.text(
            isFa ? 'تونل تقسیم‌شده (Split Tunneling)' : 'Split Tunneling',
          );
          final settingsScrollable = find.descendant(
            of: find.byType(MobileSettingsScreen),
            matching: find.byType(Scrollable),
          ).first;
          await tester.scrollUntilVisible(
            splitRow,
            220,
            scrollable: settingsScrollable,
          );
          await tester.ensureVisible(splitRow);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(splitRow);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byType(SplitTunnelingDialog), findsOneWidget);
          expect(find.byType(Dialog), findsNothing);
          expect(find.byType(OutlinedButton), findsNothing);
          expect(find.byType(Icon), findsNothing);
          expect(
            find.descendant(
              of: find.byType(SplitTunnelingDialog),
              matching: find.byType(InkWell),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byType(SplitTunnelingDialog),
              matching: find.text(isFa ? 'تونل تقسیم‌شده' : 'Split Tunneling'),
            ),
            findsOneWidget,
          );
          expect(
            find.text(isFa ? 'اپ‌های سیستمی (۰)' : 'Show system apps (0)'),
            findsOneWidget,
          );
          expect(
            find.text(isFa ? 'پین در بالا' : 'Pinned at top'),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byType(SplitTunnelingDialog),
              matching: find.text(isFa ? 'خاموش' : 'Off'),
            ),
            findsOneWidget,
          );
          expect(
            find.text(isFa ? 'ذخیره تغییرات' : 'Save Changes'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);

          // Enable master switch -> header pill becomes Active / فعال, then check Domains & IPs tab
          await tester.tap(
            find.descendant(
              of: find.byType(SplitTunnelingDialog),
              matching: find.byType(AzadiSwitchPill),
            ).first,
          );
          await tester.pump(const Duration(milliseconds: 150));
          expect(
            find.descendant(
              of: find.byType(SplitTunnelingDialog),
              matching: find.text(isFa ? 'فعال' : 'Active'),
            ),
            findsOneWidget,
          );

          await tester.tap(
            find.text(isFa ? 'دامنه‌ها و آی‌پی‌ها' : 'Domains & IPs'),
          );
          await tester.pump(const Duration(milliseconds: 150));
          expect(
            find.text(
              isFa
                  ? 'استثنا کردن شبکه محلی (LAN)'
                  : 'Exclude Local Network (LAN)',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'MobileShell PopScope pops sub-routes first, returns Servers/Settings to Home, calls moveTaskToBack on Home, and AzadiApp hydrates on AppLifecycleState.resumed',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        await tester.binding.setSurfaceSize(const Size(390, 844));
        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.skipSplashScreen': true,
          'appearance.localeCode': 'en',
          'appearance.themeMode': 'dark',
          'vpn.disclosureAccepted': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final bridge = _RecordingAndroidVpnBridge();
        final adapter = _FakeHydratableConnectedVpnAdapter();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              androidVpnBridgeProvider.overrideWithValue(bridge),
              vpnEngineAdapterProvider.overrideWithValue(adapter),
            ],
            child: const AzadiApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(MobileHomeScreen), findsOneWidget);
        expect(find.text('Tap Azadi to Connect'), findsOneWidget);

        // 1. Open Settings -> push Split Tunneling -> Back pops Split Tunneling first
        await tester.tap(find.text('Settings'));
        await tester.pump(const Duration(milliseconds: 150));
        final splitRow = find.text('Split Tunneling');
        final settingsScrollable = find.descendant(
          of: find.byType(MobileSettingsScreen),
          matching: find.byType(Scrollable),
        ).first;
        await tester.scrollUntilVisible(
          splitRow,
          220,
          scrollable: settingsScrollable,
        );
        await tester.ensureVisible(splitRow);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(splitRow);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SplitTunnelingDialog), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(SplitTunnelingDialog), findsNothing);
        expect(find.byType(MobileSettingsScreen), findsOneWidget);
        expect(bridge.moveTaskToBackCalls, 0);

        // 2. Back on Settings -> returns to Home without moveTaskToBack
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(MobileHomeScreen), findsOneWidget);
        expect(bridge.moveTaskToBackCalls, 0);

        // 3. Back on Servers -> returns to Home without moveTaskToBack
        await tester.tap(find.text('Servers'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(MobileServersScreen), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(MobileHomeScreen), findsOneWidget);
        expect(bridge.moveTaskToBackCalls, 0);

        // 4. Back on Home -> calls moveTaskToBack(true) and preserves UI
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(bridge.moveTaskToBackCalls, 1);
        expect(find.byType(MobileHomeScreen), findsOneWidget);

        // 5. Resuming app hydrates active native VPN state + connectedSince timer
        adapter.hydratedStatus = VpnEngineStatusUpdate(
          status: VpnConnectionStatus.connected,
          activeTransport: 'Aether MASQUE H2',
          latencyMs: 44,
          connectedSinceEpochMs: DateTime.now()
              .subtract(const Duration(minutes: 3, seconds: 10))
              .millisecondsSinceEpoch,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Protected & Encrypted'), findsOneWidget);
      },
    );

    testWidgets(
      'Android background pauses MobileHomeScreen 1s clock and VpnController 25s health watchdog, resuming cleanly on foreground while leaving Windows untouched',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        await tester.binding.setSurfaceSize(const Size(390, 844));
        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.skipSplashScreen': true,
          'appearance.localeCode': 'en',
          'appearance.themeMode': 'dark',
          'vpn.disclosureAccepted': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final adapter = _FakeAndroidLifecycleWatchdogAdapter();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              vpnEngineAdapterProvider.overrideWithValue(adapter),
            ],
            child: const AzadiApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        final vpnNotifier = container.read(vpnControllerProvider.notifier);
        await vpnNotifier.handlePrimaryTap();
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(vpnControllerProvider).isConnected, isTrue);
        expect(vpnNotifier.isHealthWatchdogActiveForTesting, isTrue);
        expect(
          (tester.state(find.byType(MobileHomeScreen)) as dynamic)
              .isSessionClockActiveForTesting,
          isTrue,
        );

        // Backgrounding on Android pauses both the 1s clock and 25s health watchdog.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(windowVisibilityProvider), isFalse);
        expect(vpnNotifier.isHealthWatchdogActiveForTesting, isFalse);
        expect(
          (tester.state(find.byType(MobileHomeScreen)) as dynamic)
              .isSessionClockActiveForTesting,
          isFalse,
        );

        final checksBeforeSleep = adapter.healthCheckCalls;
        await tester.pump(const Duration(seconds: 26));
        expect(adapter.healthCheckCalls, checksBeforeSleep);

        // Returning to foreground resumes both timers and triggers a lightweight check.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(windowVisibilityProvider), isTrue);
        expect(vpnNotifier.isHealthWatchdogActiveForTesting, isTrue);
        expect(
          (tester.state(find.byType(MobileHomeScreen)) as dynamic)
              .isSessionClockActiveForTesting,
          isTrue,
        );
        expect(adapter.healthCheckCalls, greaterThan(checksBeforeSleep));

        await vpnNotifier.disconnect();
        await tester.pump(const Duration(milliseconds: 50));

        // Verify Windows keeps its 25s health watchdog running even when hidden to tray.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(1140, 740));
        final winBridge = _FakeDesktopWindowBridge();
        addTearDown(winBridge.dispose);
        final winAdapter = _FakeAndroidLifecycleWatchdogAdapter();

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey<String>('windows-watchdog-scope'),
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              windowBridgeProvider.overrideWithValue(winBridge),
              vpnEngineAdapterProvider.overrideWithValue(winAdapter),
            ],
            child: const AzadiApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final winContainer = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        final winVpn = winContainer.read(vpnControllerProvider.notifier);
        await winVpn.handlePrimaryTap();
        await tester.pump(const Duration(milliseconds: 50));
        expect(winVpn.isHealthWatchdogActiveForTesting, isTrue);

        unawaited(winBridge.hideToTray());
        await tester.pump(const Duration(milliseconds: 50));
        expect(winContainer.read(windowVisibilityProvider), isFalse);
        expect(winVpn.isHealthWatchdogActiveForTesting, isTrue);
      },
    );

    testWidgets(
      'CountryFlagIcon paints UI-harmonized 1:1 rounded-square vector flags for all 40 VPS countries and falls back cleanly',
      (tester) async {
        const expected40 = <String>[
          'IR', 'DE', 'NL', 'US', 'GB', 'FR', 'FI', 'CA', 'CH', 'SG',
          'JP', 'AT', 'PL', 'TR', 'AE', 'SE', 'NO', 'DK', 'ES', 'IT',
          'PT', 'BE', 'IE', 'LU', 'CZ', 'HU', 'RO', 'BG', 'GR', 'UA',
          'RU', 'HK', 'KR', 'TW', 'AU', 'NZ', 'BR', 'MX', 'IN', 'ZA',
        ];
        expect(CountryFlagIcon.supportedIsoCodes.length, 40);
        expect(
          CountryFlagIcon.supportedIsoCodes.containsAll(expected40),
          isTrue,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark().copyWith(
              extensions: const [AzadiPaletteExtension.dark],
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final code in expected40)
                      CountryFlagIcon(countryCode: code, size: 20),
                    const CountryFlagIcon(countryCode: 'auto', size: 20),
                    const CountryFlagIcon(countryCode: 'XX', size: 20),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.byType(Icon), findsNothing);
        expect(find.byType(CountryFlagIcon), findsNWidgets(42));
        expect(find.byType(AzadiIcon), findsNWidgets(2));
        expect(find.byType(CustomPaint), findsAtLeastNWidgets(40));
        expect(tester.getSize(find.byType(CountryFlagIcon).first), const Size(20, 20));

        // Verify neutral `-- ms` capsule & 1:1 flag render cleanly in Light theme too.
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: const [AzadiPaletteExtension.light],
            ),
            home: const Scaffold(
              body: Column(
                children: [
                  CountryFlagIcon(countryCode: 'ZA', size: 24),
                  AzadiLatencyCapsule(pingMs: null, isFa: false),
                ],
              ),
            ),
          ),
        );
        expect(find.text('-- ms'), findsOneWidget);
        expect(find.byType(CountryFlagIcon), findsOneWidget);
        expect(tester.getSize(find.byType(CountryFlagIcon)), const Size(24, 24));
      },
    );

    testWidgets(
      'AzadiRelaySelectorCard renders full-bleed 38x38 CountryFlagIcon when connected exit country code is provided',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: const [AzadiPaletteExtension.light],
            ),
            home: const Scaffold(
              body: AzadiRelaySelectorCard(
                title: 'Smart Connect',
                subtitle: 'Aether MASQUE',
                countryCode: 'DE',
                pingMs: 240,
                isFa: false,
                onTap: _noop,
              ),
            ),
          ),
        );

        expect(find.byType(Icon), findsNothing);
        expect(find.byType(CountryFlagIcon), findsOneWidget);
        expect(tester.getSize(find.byType(CountryFlagIcon)), const Size(38, 38));
        final flagWidget = tester.widget<CountryFlagIcon>(
          find.byType(CountryFlagIcon),
        );
        expect(flagWidget.borderRadius, 10);
      },
    );

    testWidgets(
      'SplitTunnelingDialog configures Apps, Domains & IPs, validates inputs, persists & triggers soft reconnect',
      (tester) async {
        tester.view.physicalSize = const Size(1140, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final adapter = _FakeConnectedVpnAdapter();
        final windowBridge = _FakeDesktopWindowBridge();
        addTearDown(windowBridge.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(
                SettingsRepository(prefs),
              ),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              windowBridgeProvider.overrideWithValue(windowBridge),
              vpnEngineAdapterProvider.overrideWithValue(adapter),
              windowsAppsScannerProvider.overrideWithValue(
                const _FakeWindowsAppsScanner(),
              ),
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
              home: const Scaffold(
                body: SplitTunnelingDialog(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        expect(find.byType(Icon), findsNothing);
        expect(find.text('Split Tunneling'), findsOneWidget);
        expect(find.text('Google Chrome'), findsOneWidget);
        expect(find.text('chrome.exe'), findsOneWidget);
        expect(find.text('Running'), findsOneWidget);
        expect(find.text('Paused'), findsOneWidget);
        // Real extracted Windows app icon (`Image` for chrome.exe) without custom brand SVGs.
        expect(find.byType(Image), findsAtLeastNWidgets(1));

        // Background services hidden by default while paused; count reads (2).
        expect(find.text('Show background services (2)'), findsOneWidget);
        expect(find.text('svchost.exe'), findsNothing);
        expect(find.text('AdskAccessService.exe'), findsNothing);

        // Enable Split Tunneling first (rules workspace is disabled while paused)
        await tester.tap(
          find.byWidgetPredicate(
            (w) =>
                w is AzadiSwitchPill &&
                w.semanticLabel == 'Enable Split Tunneling',
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Active'), findsOneWidget);

        // Toggle Show background services (2) -> background services appear.
        await tester.tap(find.text('Show background services (2)'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('svchost.exe'), findsOneWidget);
        expect(find.text('AdskAccessService.exe'), findsOneWidget);
        expect(find.text('Service'), findsNWidgets(2));

        // Hide background services again.
        await tester.tap(find.text('Show background services (2)'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('svchost.exe'), findsNothing);

        await tester.tap(find.text('Only Selected'));
        await tester.pump(const Duration(milliseconds: 100));

        // Selecting Telegram (T) pins it ABOVE Google Chrome (G) at the top.
        await tester.tap(find.text('Telegram Desktop'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.getTopLeft(find.text('Telegram Desktop')).dy,
          lessThan(tester.getTopLeft(find.text('Google Chrome')).dy),
        );

        // Clear selected unchecks apps.
        await tester.tap(find.text('Clear selected'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.getTopLeft(find.text('Google Chrome')).dy,
          lessThan(tester.getTopLeft(find.text('Telegram Desktop')).dy),
        );

        // Select Chrome from scanned list + manually add spotify.exe
        await tester.tap(find.text('Google Chrome'));
        await tester.tap(find.text('Add .exe'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'e.g. chrome.exe',
          ),
          'badfile.txt',
        );
        await tester.tap(find.text('Add Rule'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          find.textContaining('Enter a valid executable ending in .exe'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'e.g. chrome.exe',
          ),
          'spotify.exe',
        );
        await tester.tap(find.text('Add Rule'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('spotify.exe'), findsOneWidget);
        expect(find.text('Custom'), findsOneWidget);

        // Switch to Domains & IPs tab, verify Exclude LAN toggle, add & delete rules
        await tester.tap(find.text('Domains & IPs'));
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text('Exclude Local Network (LAN)'), findsOneWidget);

        await tester.tap(
          find.byWidgetPredicate(
            (w) =>
                w is AzadiSwitchPill &&
                w.semanticLabel == 'Exclude Local Network (LAN)',
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final domainIpField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText?.contains('192.168.1.0/24') ?? false),
        );
        await tester.enterText(domainIpField, 'not valid');
        await tester.tap(find.text('Add Rule'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining('Enter a valid domain'), findsOneWidget);

        await tester.enterText(domainIpField, 'example.com');
        await tester.tap(find.text('Add Rule'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.enterText(domainIpField, '192.168.1.50');
        await tester.tap(find.text('Add Rule'));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.enterText(domainIpField, '10.0.0.0/8');
        await tester.tap(find.text('Add Rule'));
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('example.com'), findsOneWidget);
        expect(find.text('192.168.1.50'), findsOneWidget);
        expect(find.text('10.0.0.0/8'), findsOneWidget);

        // Delete 192.168.1.50 (last close icon belongs to the bottom rule row)
        await tester.tap(
          find
              .byWidgetPredicate(
                (w) => w is AzadiIcon && w.iconId == AzadiIconId.close,
              )
              .last,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('192.168.1.50'), findsNothing);

        // Save -> persists all 6 fields cleanly including excludeLan: false
        await tester.tap(find.text('Save Changes'));
        await tester.pump(const Duration(milliseconds: 150));

        final saved = SettingsRepository(prefs).load();
        expect(saved.splitTunnelingEnabled, isTrue);
        expect(saved.splitTunnelingMode, 'only');
        expect(saved.splitTunnelingApps, containsAll(['chrome.exe', 'spotify.exe']));
        expect(saved.splitTunnelingDomains, ['example.com']);
        expect(saved.splitTunnelingIps, ['10.0.0.0/8']);
        expect(saved.splitTunnelingExcludeLan, isFalse);
      },
    );

    testWidgets(
      'SplitTunnelingDialog compact Light theme renders cleanly at 390x844 mobile viewport',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider.overrideWithValue(
                SettingsRepository(prefs),
              ),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              windowsAppsScannerProvider.overrideWithValue(
                const _FakeWindowsAppsScanner(),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('fa'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.light,
                locale: const Locale('fa'),
              ),
              home: const Scaffold(
                body: SplitTunnelingDialog(compact: true),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.takeException(), isNull);
        expect(find.byType(Icon), findsNothing);
        expect(find.text('ذخیره تغییرات'), findsOneWidget);
      },
    );

    testWidgets(
      'DesktopAboutScreen live Check for Updates & Copy Diagnostics transitions, locks duplicate clicks, and runs Windows update',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final fakeRemote = _FakeAboutRemoteConfigController();
        final fakeUpdater = _FakeAboutUpdateService();
        String? clipboardWritten;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardWritten = (call.arguments as Map?)?['text']?.toString();
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              remoteConfigProvider.overrideWith(() => fakeRemote),
              updateServiceProvider.overrideWithValue(fakeUpdater),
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
              home: const Scaffold(body: DesktopAboutScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        // Verify Stitch uppercase section headings & no capsule 999 / Material buttons
        expect(find.text('BUILD & ENVIRONMENT'), findsOneWidget);
        expect(find.text('PRIVACY & SECURITY'), findsOneWidget);
        expect(find.text('COMMUNITY & RESOURCES'), findsOneWidget);
        expect(find.text('OPEN-SOURCE ACKNOWLEDGMENTS'), findsOneWidget);
        expect(find.byType(FilledButton), findsNothing);
        expect(find.byType(OutlinedButton), findsNothing);
        expect(find.byType(Icon), findsNothing);

        // Header hero logo geometry: 72x72 supersampled AzadiStaticLogoPainter aligned with text block
        final aboutLogoFinder = find.byKey(const Key('about_hero_logo'));
        expect(aboutLogoFinder, findsOneWidget);
        expect(tester.getSize(aboutLogoFinder), const Size(72, 72));
        final aboutLogoPaint = tester.widget<CustomPaint>(
          find.descendant(
            of: aboutLogoFinder,
            matching: find.byType(CustomPaint),
          ),
        );
        expect(aboutLogoPaint.painter, isA<AzadiStaticLogoPainter>());

        // Header button geometry: 40px height, 12px radius
        final checkBtnFinder = find.ancestor(
          of: find.text('Check for Updates'),
          matching: find.byType(AnimatedContainer),
        );
        expect(tester.getSize(checkBtnFinder.first).height, 40);
        final checkDeco = tester
            .widget<AnimatedContainer>(checkBtnFinder.first)
            .decoration! as BoxDecoration;
        expect(checkDeco.borderRadius, BorderRadius.circular(12));

        // 1. Tap Copy Diagnostics -> clipboard + 2s Copied! state -> reverts
        await tester.tap(find.text('Copy Diagnostics'));
        await tester.pump(const Duration(milliseconds: 100));
        expect(clipboardWritten, contains('Azadi VPN v1.0.0'));
        expect(find.text('Copied!'), findsOneWidget);
        expect(find.text('Copy Diagnostics'), findsNothing);

        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Copy Diagnostics'), findsOneWidget);
        expect(find.text('Copied!'), findsNothing);

        // 2. Tap Check for Updates -> immediately Checking... + 14px spinner & click lock
        final firstCompleter = Completer<bool>();
        fakeRemote.nextRefreshCompleter = firstCompleter;
        await tester.tap(find.text('Check for Updates'));
        await tester.pump();
        expect(find.text('Checking...'), findsNWidgets(2));
        final checkingBtnContainer = find
            .ancestor(
              of: find.text('Checking...').last,
              matching: find.byType(AnimatedContainer),
            )
            .first;
        final checkingSpinnerBox = tester.widget<SizedBox>(
          find
              .ancestor(
                of: find.descendant(
                  of: checkingBtnContainer,
                  matching: find.byType(CircularProgressIndicator),
                ),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        expect(checkingSpinnerBox.width, 14);
        expect(checkingSpinnerBox.height, 14);
        expect(fakeRemote.refreshCalls, 1);

        // Clicking again while Checking... must remain locked
        await tester.tap(find.text('Checking...').last, warnIfMissed: false);
        await tester.pump();
        expect(fakeRemote.refreshCalls, 1);

        // Complete as up-to-date -> inline Up to date button + pill feedback, reverts after 2.5s
        firstCompleter.complete(true);
        await tester.pump();
        expect(find.text('Up to date'), findsNWidgets(2));
        await tester.pump(const Duration(milliseconds: 2600));
        expect(find.text('Check for Updates'), findsOneWidget);
        expect(find.text('Up to date'), findsOneWidget);

        // 3. Network error -> Offline • Retry on pill and button
        final failCompleter = Completer<bool>();
        fakeRemote.nextRefreshCompleter = failCompleter;
        await tester.tap(find.text('Check for Updates'));
        await tester.pump();
        failCompleter.complete(false);
        await tester.pump();
        expect(find.text('Offline • Retry'), findsNWidgets(2));

        // 4. Retry finds new version 1.2.0 -> Update to v1.2.0 + clicking triggers Windows updater
        final updateCompleter = Completer<bool>();
        fakeRemote.nextRefreshCompleter = updateCompleter;
        fakeRemote.payloadOnNextSuccess = const RemoteConfigPayload(
          appVersion: RemoteAppVersionConfig(
            windows: RemotePlatformVersionInfo(latestVersion: '1.2.0'),
          ),
        );
        await tester.tap(find.text('Offline • Retry').last);
        await tester.pump();
        updateCompleter.complete(true);
        await tester.pump();
        expect(find.text('Update to v1.2.0'), findsOneWidget);
        expect(find.text('Update v1.2.0'), findsOneWidget);

        await tester.tap(find.text('Update to v1.2.0'));
        await tester.pump();
        expect(fakeUpdater.launchedVersion, '1.2.0');
      },
    );

    testWidgets(
      'Persian Light DesktopAboutScreen uses Stitch branding/version, clean BiDi subtitle, and localized live states',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final fakeRemote = _FakeAboutRemoteConfigController();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              remoteConfigProvider.overrideWith(() => fakeRemote),
              updateServiceProvider
                  .overrideWithValue(_FakeAboutUpdateService()),
            ],
            child: MaterialApp(
              locale: const Locale('fa'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.light,
                locale: const Locale('fa'),
              ),
              home: const Scaffold(body: DesktopAboutScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        expect(find.text('آزادی وی‌پی‌ان'), findsOneWidget);
        final faAboutLogoFinder = find.byKey(const Key('about_hero_logo'));
        expect(faAboutLogoFinder, findsOneWidget);
        expect(tester.getSize(faAboutLogoFinder), const Size(72, 72));
        expect(find.text('نسخه ۱.۰.۰'), findsOneWidget);
        expect(find.text('۱.۰.۰'), findsOneWidget);
        expect(find.text('به‌روز است'), findsOneWidget);
        expect(find.text('حمایت از آزادی وی‌پی‌ان'), findsOneWidget);
        expect(
          find.text('ارسال پیام به پشتیبانی با لاگ پاک‌سازی‌شده و بدون ثبت IP'),
          findsOneWidget,
        );
        expect(find.textContaining('(Zero-IP)'), findsNothing);
        expect(find.textContaining('(Donate)'), findsNothing);
        expect(find.byType(Icon), findsNothing);

        await tester.tap(find.text('کپی اطلاعات عیب‌یابی'));
        await tester.pump();
        expect(find.text('کپی شد'), findsOneWidget);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('کپی اطلاعات عیب‌یابی'), findsOneWidget);

        final completer = Completer<bool>();
        fakeRemote.nextRefreshCompleter = completer;
        await tester.tap(find.text('بررسی بروزرسانی'));
        await tester.pump();
        expect(find.text('در حال بررسی...'), findsNWidgets(2));
        completer.complete(false);
        await tester.pump();
        expect(find.text('خطا • تلاش مجدد'), findsNWidgets(2));
      },
    );

    testWidgets(
      'Persian Light DesktopTrayPopoverWindow (372x480) uses borderStrong dividers, right-aligned IP+label with left Copy button, zero Smart Route/Connect truncation, Connected green shield, 1:1 DE flag, red Quit, and zero dead footer void',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(372, 480));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.localeCode': 'fa',
          'appearance.themeMode': 'light',
        });
        final prefs = await SharedPreferences.getInstance();
        final fakeRemote = _FakeAboutRemoteConfigController();
        final windowBridge = _FakeDesktopWindowBridge();
        addTearDown(windowBridge.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
              windowBridgeProvider.overrideWithValue(windowBridge),
              remoteConfigProvider.overrideWith(() => fakeRemote),
              vpnEngineAdapterProvider.overrideWithValue(
                _FakeConnectedVpnAdapter(),
              ),
              liveTrafficMonitorProvider.overrideWith(
                () => _FakeTrayTrafficMonitor(
                  const LiveTelemetryState(
                    downBytesPerSec: 4200000,
                    upBytesPerSec: 1800000,
                    exitIp: '185.214.248.194',
                    exitCountryCode: 'DE',
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('fa'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.light,
                locale: const Locale('fa'),
              ),
              home: DesktopTrayPopoverWindow(
                onOpenSettingsInMainWindow: _noop,
                onQuitRequested: () async {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        // 0. Header uses theme-aware Light AzadiWordmarkPainter aligned on RTL start (right)
        expect(find.text('Azadi VPN'), findsNothing);
        final faWordmarkFinder =
            find.byKey(const Key('tray_popover_brand_wordmark'));
        final faLogoFinder = find.byKey(const Key('tray_popover_brand_logo'));
        expect(faWordmarkFinder, findsOneWidget);
        expect(faLogoFinder, findsOneWidget);
        final faWordmarkPaint = tester.widget<CustomPaint>(faWordmarkFinder);
        final faWordmarkPainter =
            faWordmarkPaint.painter! as AzadiWordmarkPainter;
        expect(faWordmarkPainter.isLight, isTrue);
        final faLogoRect = tester.getRect(faLogoFinder);
        final faWordmarkRect = tester.getRect(faWordmarkFinder);
        final faSettingsBtnRect =
            tester.getRect(find.byTooltip('تنظیمات'));
        expect(faLogoRect.right, lessThan(faWordmarkRect.left));
        expect(
          (faLogoRect.center.dy - faWordmarkRect.center.dy).abs(),
          lessThan(1.0),
        );
        expect(faSettingsBtnRect.right, lessThan(faLogoRect.left));
        expect(faWordmarkRect.right, greaterThan(330.0));

        // 1. Short complete Persian Smart Connect subtitle & full Smart Route text (FittedBox, zero ellipsis)
        expect(find.text('خودکار: Turbo به Global'), findsOneWidget);
        expect(find.text('مسیریابی هوشمند'), findsOneWidget);
        final smartRouteText = tester.widget<Text>(find.text('مسیریابی هوشمند'));
        expect(smartRouteText.overflow, isNot(TextOverflow.ellipsis));

        // Disconnected placeholder IP (`--.--.--.--`) never truncates and sits right next to `آی‌پی`
        final placeholderIpText = tester.widget<Text>(find.text('--.--.--.--'));
        expect(placeholderIpText.overflow, isNot(TextOverflow.ellipsis));
        expect(placeholderIpText.softWrap, isFalse);
        final placeholderLabelRect = tester.getRect(find.text('آی‌پی'));
        final placeholderIpRect = tester.getRect(find.text('--.--.--.--'));
        final placeholderCopyRect = tester.getRect(find.byTooltip('کپی آی‌پی'));
        expect(placeholderIpRect.right, lessThan(placeholderLabelRect.left));
        expect(
          placeholderLabelRect.left - placeholderIpRect.right,
          lessThanOrEqualTo(10.0),
        );
        expect(placeholderCopyRect.right, lessThan(placeholderIpRect.left));

        // 2. Connect via AzadiConnectButton -> Connected green shield + palette.textMain + 1:1 DE flag
        final idleScaleFinder = find.descendant(
          of: find.byType(AzadiConnectButton),
          matching: find.byType(AnimatedScale),
        );
        expect(
          find.descendant(
            of: idleScaleFinder,
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byType(AzadiConnectButton));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 950));
        expect(find.text('متصل و امن'), findsOneWidget);
        final connectedHeadline = tester.widget<Text>(find.text('متصل و امن'));
        expect(
          connectedHeadline.style?.color,
          AzadiPaletteExtension.light.textMain,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is AzadiIcon &&
                w.iconId == AzadiIconId.shieldProtected &&
                w.color ==
                    AzadiFormatters.statusAccent(
                      VpnConnectionStatus.connected,
                      AzadiPaletteExtension.light,
                    ),
          ),
          findsOneWidget,
        );
        final flagFinder = find.byType(CountryFlagIcon);
        expect(flagFinder, findsOneWidget);
        expect(tester.widget<CountryFlagIcon>(flagFinder).countryCode, 'DE');
        expect(tester.getSize(flagFinder), const Size(32, 32));

        // 3. RTL IP row alignment: label (`آی‌پی`) & localized IP sit adjacent on right; Copy icon on far left
        final ipLabelRect = tester.getRect(find.text('آی‌پی'));
        final ipValueRect = tester.getRect(find.text('۱۸۵.۲۱۴.۲۴۸.۱۹۴'));
        final copyBtnRect = tester.getRect(find.byTooltip('کپی آی‌پی'));
        expect(ipValueRect.right, lessThan(ipLabelRect.left));
        expect(ipLabelRect.left - ipValueRect.right, lessThanOrEqualTo(10.0));
        expect(copyBtnRect.right, lessThan(ipValueRect.left));

        // 4. Light theme soft dividers (`borderStrong` @ 0.60, not dark black `borderSubtle`)
        //    and continuous 15.5px rounded 1.5px inside-stroke outer shell
        final shellClip = tester.widget<ClipRRect>(
          find.ancestor(
            of: find.byKey(const Key('tray_popover_shell')),
            matching: find.byType(ClipRRect),
          ),
        );
        expect(
          shellClip.borderRadius,
          const BorderRadius.all(Radius.circular(15.5)),
        );
        final shellContainer = tester.widget<Container>(
          find.byKey(const Key('tray_popover_shell')),
        );
        final shellFg = shellContainer.foregroundDecoration! as BoxDecoration;
        expect(
          shellFg.borderRadius,
          const BorderRadius.all(Radius.circular(15.5)),
        );
        final shellBorder = shellFg.border! as Border;
        expect(shellBorder.top.width, 1.5);
        expect(shellBorder.top.strokeAlign, BorderSide.strokeAlignInside);
        expect(
          shellBorder.top.color.toARGB32(),
          AzadiPaletteExtension.light.borderStrong.toARGB32(),
        );

        final connectScaleFinder = find.descendant(
          of: find.byType(AzadiConnectButton),
          matching: find.byType(AnimatedScale),
        );
        final connectScale = tester.widget<AnimatedScale>(connectScaleFinder);
        expect(connectScale.filterQuality, FilterQuality.medium);
        expect(connectScale.curve, Curves.easeOutCubic);
        expect(
          find.descendant(
            of: connectScaleFinder,
            matching: find.byType(RepaintBoundary),
          ),
          findsOneWidget,
        );

        final footerContainer = tester.widget<Container>(
          find.byKey(const Key('tray_popover_footer')),
        );
        final footerDeco = footerContainer.decoration! as BoxDecoration;
        expect(
          footerDeco.border!.top.color.toARGB32(),
          AzadiPaletteExtension.light.borderStrong
              .withValues(alpha: 0.60)
              .toARGB32(),
        );

        // 5. Tight vertical balance at 372x480 (no ~80px empty gap above footer),
        //    Mode Switcher & Smart Route/Kill Switch cards match exact 44px height & red Quit preserved
        final modeBarSize =
            tester.getSize(find.byKey(const Key('tray_popover_mode_bar')));
        final smartRouteCardSize = tester.getSize(
          find
              .ancestor(
                of: find.text('مسیریابی هوشمند'),
                matching: find.byType(AzadiSurfaceCard),
              )
              .first,
        );
        final killSwitchCardSize = tester.getSize(
          find
              .ancestor(
                of: find.text('کیل سوئیچ'),
                matching: find.byType(AzadiSurfaceCard),
              )
              .first,
        );
        expect(modeBarSize.height, 44.0);
        expect(smartRouteCardSize.height, 44.0);
        expect(killSwitchCardSize.height, 44.0);

        final smartRouteRect = tester.getRect(find.text('مسیریابی هوشمند'));
        final quitRect = tester.getRect(find.text('خروج از آزادی وی‌پی‌ان'));
        expect(quitRect.top - smartRouteRect.bottom, lessThan(48.0));

        final quitText =
            tester.widget<Text>(find.text('خروج از آزادی وی‌پی‌ان'));
        expect(quitText.style?.color, AzadiColors.statusError);

        // 6. Zero Material Icons or InkWell ink splashes
        expect(find.byType(Icon), findsNothing);
        expect(find.byType(InkWell), findsNothing);
      },
    );

    testWidgets(
      'English Dark DesktopTrayPopoverWindow (372x480) shows short Auto: Turbo -> Global subtitle and red Quit without overflow',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(372, 480));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.localeCode': 'en',
          'appearance.themeMode': 'dark',
        });
        final prefs = await SharedPreferences.getInstance();
        final fakeRemote = _FakeAboutRemoteConfigController();
        final windowBridge = _FakeDesktopWindowBridge();
        addTearDown(windowBridge.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
              windowBridgeProvider.overrideWithValue(windowBridge),
              remoteConfigProvider.overrideWith(() => fakeRemote),
              liveTrafficMonitorProvider.overrideWith(
                () => _FakeTrayTrafficMonitor(const LiveTelemetryState()),
              ),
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
              home: DesktopTrayPopoverWindow(
                onOpenSettingsInMainWindow: _noop,
                onQuitRequested: () async {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        expect(tester.takeException(), isNull);
        expect(find.text('Azadi VPN'), findsNothing);
        final enWordmarkFinder =
            find.byKey(const Key('tray_popover_brand_wordmark'));
        final enLogoFinder = find.byKey(const Key('tray_popover_brand_logo'));
        expect(enWordmarkFinder, findsOneWidget);
        expect(enLogoFinder, findsOneWidget);
        final enWordmarkPaint = tester.widget<CustomPaint>(enWordmarkFinder);
        final enWordmarkPainter =
            enWordmarkPaint.painter! as AzadiWordmarkPainter;
        expect(enWordmarkPainter.isLight, isFalse);
        final enLogoRect = tester.getRect(enLogoFinder);
        final enWordmarkRect = tester.getRect(enWordmarkFinder);
        final enSettingsBtnRect = tester.getRect(find.byTooltip('Settings'));
        expect(enLogoRect.right, lessThan(enWordmarkRect.left));
        expect(
          (enLogoRect.center.dy - enWordmarkRect.center.dy).abs(),
          lessThan(1.0),
        );
        expect(enWordmarkRect.right, lessThan(enSettingsBtnRect.left));
        expect(enLogoRect.left, lessThan(30.0));

        expect(find.text('Auto: Turbo → Global'), findsOneWidget);
        expect(find.text('Smart Route'), findsOneWidget);
        expect(find.text('Kill Switch'), findsOneWidget);
        expect(
          tester.getSize(find.byKey(const Key('tray_popover_mode_bar'))).height,
          44.0,
        );
        expect(
          tester
              .getSize(
                find
                    .ancestor(
                      of: find.text('Smart Route'),
                      matching: find.byType(AzadiSurfaceCard),
                    )
                    .first,
              )
              .height,
          44.0,
        );
        final quitText = tester.widget<Text>(find.text('Quit Azadi VPN'));
        expect(quitText.style?.color, AzadiColors.statusError);
        expect(find.byType(Icon), findsNothing);
        expect(find.byType(InkWell), findsNothing);
      },
    );

    testWidgets(
      'AzadiApp TickerMode and LiveTrafficMonitor / Popover clock pause when hidden in System Tray',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(1140, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        SharedPreferences.setMockInitialValues(<String, Object>{
          'appearance.skipSplashScreen': true,
          'appearance.localeCode': 'en',
          'appearance.themeMode': 'dark',
        });
        final prefs = await SharedPreferences.getInstance();
        final fakeRemote = _FakeAboutRemoteConfigController();
        final windowBridge = _FakeDesktopWindowBridge();
        addTearDown(windowBridge.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
              windowBridgeProvider.overrideWithValue(windowBridge),
              remoteConfigProvider.overrideWith(() => fakeRemote),
              vpnEngineAdapterProvider.overrideWithValue(
                _FakeConnectedVpnAdapter(),
              ),
            ],
            child: const AzadiApp(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // 1. AzadiApp wraps MaterialApp in TickerMode driven by windowVisibilityProvider.
        TickerMode readAppTickerMode() {
          return tester
              .widgetList<TickerMode>(
                find.descendant(
                  of: find.byType(AzadiApp),
                  matching: find.byType(TickerMode),
                ),
              )
              .firstWhere(
                (tm) => tm.child is MaterialApp,
              );
        }

        expect(readAppTickerMode().enabled, isTrue);

        // Connect VPN and verify LiveTrafficMonitor is actively polling while visible.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        container
            .read(vpnControllerProvider.notifier)
            .debugSetState(VpnConnectionStatus.connected);
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          container.read(liveTrafficMonitorProvider.notifier).isTelemetryPollingActive,
          isTrue,
        );

        // Hide to tray -> TickerMode disables and telemetry polling pauses immediately.
        unawaited(windowBridge.hideToTray());
        await tester.pump(const Duration(milliseconds: 50));
        expect(readAppTickerMode().enabled, isFalse);
        expect(
          container.read(liveTrafficMonitorProvider.notifier).isTelemetryPollingActive,
          isFalse,
        );
        expect(PaintingBinding.instance.imageCache.currentSize, 0);

        // Show window again -> TickerMode and telemetry polling resume cleanly.
        unawaited(windowBridge.showWindow());
        await tester.pump(const Duration(milliseconds: 50));
        expect(readAppTickerMode().enabled, isTrue);
        expect(
          container.read(liveTrafficMonitorProvider.notifier).isTelemetryPollingActive,
          isTrue,
        );
      },
    );
  });
}

class _FakeTrayTrafficMonitor extends LiveTrafficMonitorNotifier {
  _FakeTrayTrafficMonitor(this.fixedState);

  final LiveTelemetryState fixedState;

  @override
  LiveTelemetryState build() => fixedState;
}

class _FakeAboutRemoteConfigController extends RemoteConfigController {
  Completer<bool>? nextRefreshCompleter;
  RemoteConfigPayload? payloadOnNextSuccess;
  int refreshCalls = 0;

  @override
  RemoteConfigState build() =>
      RemoteConfigState(config: RemoteConfigPayload.defaults());

  @override
  Future<bool> refresh() async {
    refreshCalls++;
    final completer = nextRefreshCompleter;
    final ok = completer != null ? await completer.future : true;
    if (ok && payloadOnNextSuccess != null) {
      state = state.copyWith(config: payloadOnNextSuccess);
    }
    return ok;
  }
}

class _FakeAboutUpdateService extends UpdateService {
  String? launchedVersion;

  @override
  Future<WindowsUpdateExecutionResult> downloadVerifyAndRunWindowsUpdate({
    required RemotePlatformVersionInfo windowsInfo,
    void Function(double progress)? onProgress,
  }) async {
    launchedVersion = windowsInfo.latestVersion;
    return const WindowsUpdateExecutionResult(ok: true);
  }
}

class _FakeWindowsAppsScanner extends WindowsAppsScanner {
  const _FakeWindowsAppsScanner();

  @override
  Future<List<WindowsInstalledApp>> scanInstalledAndRunningApps({
    bool forceRefresh = false,
  }) async =>
      const <WindowsInstalledApp>[
        WindowsInstalledApp(
          exeName: 'chrome.exe',
          displayName: 'Google Chrome',
          isRunning: true,
          exePath: r'C:\Fake\chrome.exe',
        ),
        WindowsInstalledApp(
          exeName: 'telegram.exe',
          displayName: 'Telegram Desktop',
          isRunning: false,
        ),
        WindowsInstalledApp(
          exeName: 'svchost.exe',
          displayName: 'Svchost',
          isRunning: true,
          isBackgroundService: true,
        ),
        WindowsInstalledApp(
          exeName: 'AdskAccessService.exe',
          displayName: 'AdskAccessService',
          isRunning: true,
          isBackgroundService: true,
        ),
      ];

  @override
  Future<Map<String, Uint8List>> loadAppIconsPng(
    Map<String, String> exeNameToPath,
  ) async {
    if (!exeNameToPath.containsKey('chrome.exe')) {
      return const <String, Uint8List>{};
    }
    final png = WindowsAppsScanner.encodeRgbaToPng(
      Uint8List.fromList(List<int>.filled(16, 255)),
      2,
      2,
    );
    return <String, Uint8List>{'chrome.exe': png};
  }
}

void _noop() {}
