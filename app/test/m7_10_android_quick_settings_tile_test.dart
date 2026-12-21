import 'dart:async';
import 'dart:io';

import 'package:azadi_vpn/app.dart';
import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/update_service.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/ui/mobile/mobile_settings_screen.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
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

class _FakeQuickTileAndroidBridge extends AndroidVpnBridge {
  _FakeQuickTileAndroidBridge({
    this.supported = true,
    this.canRequestAdd = true,
    this.isAdded = false,
    this.addResult = AndroidQuickSettingsTileAddResult.added,
  });

  bool supported;
  bool canRequestAdd;
  bool isAdded;
  AndroidQuickSettingsTileAddResult addResult;
  int statusCalls = 0;
  int requestAddCalls = 0;

  final StreamController<AndroidVpnStatusEvent> _statusController =
      StreamController<AndroidVpnStatusEvent>.broadcast();

  void emitRawEvent(AndroidVpnStatusEvent event) {
    _statusController.add(event);
  }

  @override
  Stream<AndroidVpnStatusEvent> get statusEvents => _statusController.stream;

  @override
  Future<AndroidVpnStatusEvent?> getVpnStatus() async => null;

  @override
  Future<AndroidQuickSettingsTileStatus> getQuickSettingsTileStatus() async {
    statusCalls++;
    return AndroidQuickSettingsTileStatus(
      supported: supported,
      canRequestAdd: canRequestAdd,
      isAdded: isAdded,
    );
  }

  @override
  Future<AndroidQuickSettingsTileAddResult>
      requestAddQuickSettingsTile() async {
    requestAddCalls++;
    if (addResult == AndroidQuickSettingsTileAddResult.added ||
        addResult == AndroidQuickSettingsTileAddResult.alreadyAdded) {
      isAdded = true;
    }
    return addResult;
  }

  Future<void> dispose() async {
    await _statusController.close();
  }
}

class _InstantSuccessVpnAdapter implements VpnEngineAdapter {
  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates =>
      const Stream<VpnEngineStatusUpdate>.empty();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE',
      latencyMs: 42,
    );
  }

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {}
}

void main() {
  group('Android Quick Settings Tile — Settings & Bridge', () {
    test('SettingsRepository persists quickSettingsTilePromptShown cleanly',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);

      expect(repo.load().quickSettingsTilePromptShown, isFalse);

      await repo.saveQuickSettingsTilePromptShown(true);
      expect(repo.load().quickSettingsTilePromptShown, isTrue);

      await repo.saveQuickSettingsTilePromptShown(false);
      expect(repo.load().quickSettingsTilePromptShown, isFalse);
    });

    test(
        'AndroidVpnEngineAdapter forwards tile_connect_request without emitting bogus idle state',
        () async {
      final fakeBridge = _FakeQuickTileAndroidBridge();
      addTearDown(fakeBridge.dispose);

      var tileRequests = 0;
      final adapter = AndroidVpnEngineAdapter(
        bridge: fakeBridge,
        readSettings: () => const AppSettings(),
        onTileConnectRequested: () => tileRequests++,
      );

      final received = <VpnEngineStatusUpdate>[];
      final sub = adapter.statusUpdates.listen(received.add);
      addTearDown(sub.cancel);

      fakeBridge.emitRawEvent(
        const AndroidVpnStatusEvent(status: 'tile_connect_request'),
      );
      fakeBridge.emitRawEvent(
        const AndroidVpnStatusEvent(status: 'connected', latencyMs: 55),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(tileRequests, 1);
      expect(received, hasLength(1));
      expect(received.single.status, VpnConnectionStatus.connected);
    });
  });

  group('Android Quick Settings Tile — Post-First-Connect Prompt & Settings UI',
      () {
    Future<void> pumpAndroidApp(
      WidgetTester tester, {
      required _FakeQuickTileAndroidBridge bridge,
      required SettingsRepository repo,
    }) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
      });

      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            androidVpnBridgeProvider.overrideWithValue(bridge),
            vpnEngineAdapterProvider.overrideWithValue(
              _InstantSuccessVpnAdapter(),
            ),
            appBuildFlavorInfoProvider.overrideWith((ref) async => false),
          ],
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets(
        'Prompts once in Persian after first successful connection, invokes requestAddQuickSettingsTile on accept, and never prompts again',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'fa',
        'vpn.disclosureAccepted': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final bridge = _FakeQuickTileAndroidBridge(
        supported: true,
        canRequestAdd: true,
        isAdded: false,
        addResult: AndroidQuickSettingsTileAddResult.added,
      );
      addTearDown(bridge.dispose);

      await pumpAndroidApp(tester, bridge: bridge, repo: repo);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AzadiApp)),
      );
      await container.read(vpnControllerProvider.notifier).connectIfIdle();
      await tester.pump(const Duration(milliseconds: 150));
      expect(container.read(vpnControllerProvider).isConnected, isTrue);

      // Advance past the 650ms post-connect prompt delay.
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('quick_settings_tile_prompt_dialog')),
        findsOneWidget,
      );
      expect(
        find.text(
          'بدون باز کردن برنامه، مستقیماً از پنل تنظیمات سریع گوشی به VPN متصل شوید یا آن را قطع کنید.',
        ),
        findsOneWidget,
      );
      expect(repo.load().quickSettingsTilePromptShown, isTrue);

      // Accept -> invokes Android 13+ requestAddTileService bridge call.
      await tester.tap(
        find.byKey(const Key('quick_settings_tile_prompt_accept')),
      );
      await tester.pumpAndSettle();

      expect(bridge.requestAddCalls, 1);
      expect(
        find.text('آیکون Azadi VPN به پنل تنظیمات سریع اضافه شد'),
        findsOneWidget,
      );

      // Disconnect & reconnect -> prompt must NEVER appear a second time.
      await container.read(vpnControllerProvider.notifier).disconnect();
      await tester.pump(const Duration(milliseconds: 100));
      await container.read(vpnControllerProvider.notifier).connectIfIdle();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('quick_settings_tile_prompt_dialog')),
        findsNothing,
      );
    });

    testWidgets(
        'Declining post-first-connect prompt persists dismissal and skips native add call',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'en',
        'vpn.disclosureAccepted': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final bridge = _FakeQuickTileAndroidBridge(
        supported: true,
        canRequestAdd: true,
        isAdded: false,
      );
      addTearDown(bridge.dispose);

      await pumpAndroidApp(tester, bridge: bridge, repo: repo);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AzadiApp)),
      );
      await container.read(vpnControllerProvider.notifier).connectIfIdle();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('quick_settings_tile_prompt_dialog')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('quick_settings_tile_prompt_later')),
      );
      await tester.pumpAndSettle();

      expect(bridge.requestAddCalls, 0);
      expect(repo.load().quickSettingsTilePromptShown, isTrue);
    });

    testWidgets(
        'Silently skips post-first-connect prompt when tile is already added',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.skipSplashScreen': true,
        'appearance.localeCode': 'en',
        'vpn.disclosureAccepted': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final bridge = _FakeQuickTileAndroidBridge(
        supported: true,
        canRequestAdd: true,
        isAdded: true,
      );
      addTearDown(bridge.dispose);

      await pumpAndroidApp(tester, bridge: bridge, repo: repo);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(AzadiApp)),
      );
      await container.read(vpnControllerProvider.notifier).connectIfIdle();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('quick_settings_tile_prompt_dialog')),
        findsNothing,
      );
      expect(bridge.statusCalls, greaterThanOrEqualTo(1));
      expect(repo.load().quickSettingsTilePromptShown, isTrue);
    });

    testWidgets(
        'MobileSettingsScreen shows Quick Settings Tile row, updates Add -> Added, and shows manual guide on API < 33',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
      });
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      SharedPreferences.setMockInitialValues(<String, Object>{
        'appearance.localeCode': 'fa',
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final bridge = _FakeQuickTileAndroidBridge(
        supported: true,
        canRequestAdd: true,
        isAdded: false,
        addResult: AndroidQuickSettingsTileAddResult.added,
      );
      addTearDown(bridge.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(repo),
            platformAudioBridgeProvider.overrideWithValue(_SilentAudioBridge()),
            androidVpnBridgeProvider.overrideWithValue(bridge),
          ],
          child: MaterialApp(
            theme: AzadiTheme.build(
              brightness: Brightness.dark,
              locale: const Locale('fa'),
            ),
            locale: const Locale('fa'),
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: MobileSettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Zero InkWell policy check.
      expect(find.byType(InkWell), findsNothing);

      final tileRow = find.byKey(const Key('mobile_settings_quick_tile_row'));
      await tester.scrollUntilVisible(tileRow, 200);
      expect(tileRow, findsOneWidget);
      expect(find.text('کاشی تنظیمات سریع'), findsOneWidget);
      expect(find.text('افزودن'), findsOneWidget);

      await tester.tap(tileRow);
      await tester.pumpAndSettle();

      expect(bridge.requestAddCalls, 1);
      expect(find.text('اضافه‌شده'), findsOneWidget);

      // Now simulate Android 8-12 manual fallback on tap.
      bridge.addResult = AndroidQuickSettingsTileAddResult.manualRequired;
      await tester.tap(tileRow);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('quick_settings_tile_manual_guide_dialog')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('quick_settings_tile_manual_got_it')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('quick_settings_tile_manual_guide_dialog')),
        findsNothing,
      );
    });
  });

  group('Android Quick Settings Tile — Native Manifest & Kotlin Contracts', () {
    test(
        'AndroidManifest registers AzadiQuickSettingsTileService with BIND_QUICK_SETTINGS_TILE, ACTIVE_TILE, and Play compliance',
        () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

      expect(
        manifest,
        contains('me.azadivpn.app.vpn.AzadiQuickSettingsTileService'),
      );
      expect(
        manifest,
        contains('android.permission.BIND_QUICK_SETTINGS_TILE'),
      );
      expect(
        manifest,
        contains('android.service.quicksettings.action.QS_TILE'),
      );
      expect(
        manifest,
        contains('android.service.quicksettings.ACTIVE_TILE'),
      );
      expect(
        manifest,
        contains('android.service.quicksettings.TOGGLEABLE_TILE'),
      );
      expect(manifest, contains('@drawable/ic_stat_azadi_vpn'));
      expect(manifest, isNot(contains('WAKE_LOCK')));
      expect(manifest, isNot(contains('REQUEST_INSTALL_PACKAGES')));
    });

    test(
        'Kotlin TileService, AzadiVpnService, and VpnBridgeHandler satisfy lock-screen, API 33/34, and headless FGS contracts',
        () {
      final tileKt = File(
        'android/app/src/main/kotlin/me/azadivpn/app/vpn/AzadiQuickSettingsTileService.kt',
      ).readAsStringSync();
      final vpnKt = File(
        'android/app/src/main/kotlin/me/azadivpn/app/vpn/AzadiVpnService.kt',
      ).readAsStringSync();
      final bridgeKt = File(
        'android/app/src/main/kotlin/me/azadivpn/app/vpn/VpnBridgeHandler.kt',
      ).readAsStringSync();

      // Lock-screen security, API 34 PendingIntent, immediate FGS start, zero WakeLock.
      expect(tileKt, contains('unlockAndRun'));
      expect(tileKt, contains('Build.VERSION_CODES.UPSIDE_DOWN_CAKE'));
      expect(tileKt, contains('PendingIntent.getActivity'));
      expect(tileKt, contains('AzadiVpnService.ACTION_TILE_CONNECT'));
      expect(tileKt, contains('requestListeningState'));
      expect(tileKt, isNot(contains('WakeLock')));

      // Immediate foreground promotion on ACTION_TILE_CONNECT + atomic payload persistence.
      expect(vpnKt, contains('ACTION_TILE_CONNECT'));
      expect(vpnKt, contains('quick_tile_last_payload.json'));
      expect(vpnKt, contains('promoteForegroundNotification'));
      expect(vpnKt, contains('notifyQuickSettingsTile'));
      expect(vpnKt, contains('startHeadlessFromTile'));

      // Android 13+ StatusBarManager.requestAddTileService bridge.
      expect(bridgeKt, contains('getQuickSettingsTileStatus'));
      expect(bridgeKt, contains('requestAddQuickSettingsTile'));
      expect(bridgeKt, contains('requestAddTileService'));
      expect(bridgeKt, contains('Build.VERSION_CODES.TIRAMISU'));
    });
  });
}
