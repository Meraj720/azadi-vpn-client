import 'dart:math' as math;

import 'package:azadi_vpn/app.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/constants/brand_constants.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/vpn/singbox_config_builder.dart';
import 'package:azadi_vpn/core/vpn/stage1_relays.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_routing_options.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/ui/desktop/desktop_tray_popover.dart';
import 'package:azadi_vpn/ui/icons/azadi_icon.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_servers_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_settings_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_shell.dart';
import 'package:azadi_vpn/ui/shared/azadi_dialogs.dart';
import 'package:azadi_vpn/ui/shared/azadi_formatters.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/shared/country_flag_icon.dart';
import 'package:azadi_vpn/ui/theme/azadi_colors.dart';
import 'package:azadi_vpn/ui/theme/azadi_typography.dart';
import 'package:azadi_vpn/ui/widgets/debug/m2_debug_controller_bar.dart';
import 'package:flutter/foundation.dart';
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

  @override
  Future<void> openAndroidVpnSettings() async {
    openedSettings = true;
  }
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
      expect(resolved.countryCode, 'cf');
      expect(resolved.pingMs, 39);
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
      expect(find.text('--.--.--.--'), findsOneWidget);

      // Desktop second Quick Toggle is real Auto-Connect (updates settings).
      expect(find.text('Smart Route'), findsOneWidget);
      expect(find.text('Auto-Connect'), findsOneWidget);
      expect(find.byTooltip('Rescan Gateway'), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is AzadiSwitchPill && w.semanticLabel == 'Auto-Connect',
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(SettingsRepository(prefs).load().autoConnectOnLaunch, isTrue);

      // Connect via Squircle ConnectButton -> enters Connected + Stage 1 label.
      await tester.tap(find.bySemanticsLabel('Connect to Azadi VPN'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Protected & Encrypted'), findsOneWidget);
      expect(find.text('Aether MASQUE'), findsWidgets);

      // Switch to Servers tab: simplified 2-mode Free Plan (Turbo vs Global)
      // + Pro Locations (Coming Soon); legacy route/protocol/Psiphon clutter hidden.
      await tester.tap(find.text('Servers').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Turbo (Anti-Filter)'), findsOneWidget);
      expect(find.text('Global (Anti-Sanction & AI)'), findsOneWidget);
      expect(find.text('Pro Locations'), findsOneWidget);
      expect(find.text('Coming Soon'), findsOneWidget);
      expect(find.text('Germany'), findsOneWidget);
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

      // Selecting Global (Anti-Sanction & AI) sets globalReality (sing-box VLESS+Reality).
      await tester.tap(find.text('Global (Anti-Sanction & AI)'));
      await tester.pump(const Duration(milliseconds: 100));
      final globalLoaded = SettingsRepository(prefs).load();
      expect(globalLoaded.isGlobalAntiSanction, isTrue);
      expect(globalLoaded.routeMode, AzadiRouteMode.globalReality);

      // Tapping a Pro country shows Coming Soon notice without overwriting active plan.
      await tester.tap(find.text('Germany'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.textContaining('Germany (Pro) is coming soon'),
        findsOneWidget,
      );
      expect(SettingsRepository(prefs).load().isGlobalAntiSanction, isTrue);

      // Switching back to Turbo restores direct fast MASQUE mode.
      await tester.tap(find.text('Turbo (Anti-Filter)'));
      await tester.pump(const Duration(milliseconds: 100));
      final turboLoaded = SettingsRepository(prefs).load();
      expect(turboLoaded.isGlobalAntiSanction, isFalse);
      expect(turboLoaded.routeMode, AzadiRouteMode.autoDirect);

      // Switch to Settings tab: collapsed Advanced Anti-Censorship, no duplicate Preferred Transport, Split Tunneling hidden.
      await tester.tap(find.text('Settings').first);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Split Tunneling'), findsNothing);
      expect(find.text('Preferred Transport'), findsNothing);
      expect(find.text('Advanced Anti-Censorship'), findsOneWidget);
      expect(find.text('DPI Noise Profile'), findsNothing);
      expect(find.text('Close Button Behavior'), findsOneWidget);
      expect(find.text('Invite Friends'), findsOneWidget);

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

      // Toggle real Tray Popover surface (372x560 style) via header button.
      await tester.tap(find.byTooltip('System Tray Popover'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(windowBridge.trayPopoverEntered, isTrue);
      expect(find.byType(DesktopTrayPopoverWindow), findsOneWidget);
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
      await tester.tap(find.text('Always-on VPN'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(androidBridge.openedSettings, isTrue);

      // Bottom nav Servers tab
      await tester.tap(find.text('Servers'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(MobileServersScreen), findsOneWidget);
      expect(find.text('Custom'), findsNothing);

      // Bottom nav Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(MobileSettingsScreen), findsOneWidget);
      expect(find.text('Split Tunneling'), findsNothing);

      // Opens Bottom Sheet picker for Language
      await tester.tap(find.text('Language'));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('English (Inter • LTR)'), findsOneWidget);
    });

    testWidgets(
      'CountryFlagIcon paints vector flags for all 13 countries and falls back cleanly for auto',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: Wrap(
                spacing: 8,
                children: [
                  for (final code in CountryFlagIcon.supportedIsoCodes)
                    CountryFlagIcon(countryCode: code, size: 20),
                  const CountryFlagIcon(countryCode: 'auto', size: 20),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(Icon), findsNothing);
        expect(find.byType(CountryFlagIcon), findsNWidgets(14));
        expect(find.byType(AzadiIcon), findsOneWidget);
        expect(
          find.byType(CustomPaint),
          findsAtLeastNWidgets(CountryFlagIcon.supportedIsoCodes.length),
        );
      },
    );

    testWidgets(
      'AzadiRelaySelectorCard renders CountryFlagIcon when connected exit country code is provided',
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
                pingMs: 36,
                isFa: false,
                onTap: _noop,
              ),
            ),
          ),
        );

        expect(find.byType(Icon), findsNothing);
        expect(find.byType(CountryFlagIcon), findsOneWidget);
      },
    );
  });
}

void _noop() {}
