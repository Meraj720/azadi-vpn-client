import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/announcement_service.dart';
import 'package:azadi_vpn/core/remote_config/ed25519_verifier.dart';
import 'package:azadi_vpn/core/remote_config/last_valid_config_store.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/remote_config/update_service.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/platform/window/window_bridge.dart';
import 'package:azadi_vpn/ui/desktop/desktop_about_screen.dart';
import 'package:azadi_vpn/ui/mobile/mobile_settings_screen.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:azadi_vpn/ui/widgets/remote/support_report_dialog.dart';
import 'package:azadi_vpn/app.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentAudioBridge extends PlatformAudioBridge {
  @override
  Future<bool> play(AzadiSoundEffect effect) async => false;

  @override
  Future<void> dispose() async {}
}

class _FakeV2HttpClient extends http.BaseClient {
  _FakeV2HttpClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final resp = await _handler(request);
    return http.StreamedResponse(
      Stream<List<int>>.value(resp.bodyBytes),
      resp.statusCode,
      headers: resp.headers,
      request: request,
    );
  }
}

class _ControllableRemoteConfigController extends RemoteConfigController {
  @override
  RemoteConfigState build() {
    return RemoteConfigState(
      config: RemoteConfigPayload.defaults(),
      source: RemoteConfigSource.verifiedCache,
      activeChannel: RemoteConfigChannel.localSignedCache,
    );
  }

  void emitUpdatedRevision(int revision) {
    state = state.copyWith(
      source: RemoteConfigSource.verifiedRemote,
      activeChannel: RemoteConfigChannel.primaryBroker,
      lastUpdatedRevision: revision,
    );
  }
}

class _RecordingVpnAdapter implements VpnEngineAdapter {
  int connectCalls = 0;
  int disconnectCalls = 0;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => const Stream.empty();

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    connectCalls++;
    return const VpnConnectResult(
      transportLabel: 'Aether MASQUE (TUN)',
      latencyMs: 120,
      warpStage: WarpConnectionStage.connected,
    );
  }

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }
}

Map<String, Object?> _buildUnsignedV2Payload({
  required int revision,
  required DateTime nowUtc,
}) {
  return <String, Object?>{
    'schema_version': 2,
    'revision': revision,
    'issued_at': nowUtc.subtract(const Duration(minutes: 5)).toIso8601String(),
    'expires_at': nowUtc.add(const Duration(hours: 48)).toIso8601String(),
    'smart_connect_priority': <String>['warp', 'global_reality', 'global_cdn'],
    'warp_profile': <String, Object?>{
      'engine': 'aether',
      'min_version': '2.4.0',
      'masque_sni': 'www.cloudflare.com',
      'enable_quic_v2_opener': true,
      'enable_h2_fallback': true,
      'enable_noize': true,
      'fragment': <String, Object?>{
        'enabled': true,
        'length': '10-30',
        'interval_ms': '10-20',
      },
      'mtu': 1280,
      'quick_reconnect': true,
      'gool': false,
    },
    'global_subset': <Map<String, Object?>>[
      <String, Object?>{
        'id': 'eu-node-1',
        'tier': 'free',
        'transport': 'vless_reality',
        'weight': 100,
        'host': '203.0.113.10',
        'port': 443,
        'uuid': 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        'flow': 'xtls-rprx-vision',
        'sni': 'www.cloudflare.com',
        'public_key': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
        'short_id': '01ab23cd',
        'utls': 'chrome',
      },
    ],
  };
}

Future<String> _signV2Map(
  Map<String, Object?> payload,
  SimpleKeyPair keyPair,
) async {
  final ed = Ed25519();
  final canonical = CanonicalJson.encodeWithoutSignature(payload);
  final sig = await ed.sign(utf8.encode(canonical), keyPair: keyPair);
  final signed = Map<String, Object?>.from(payload)
    ..['signature'] = base64Encode(sig.bytes);
  return jsonEncode(signed);
}

void main() {
  group('M7.7 Item 1 — Verified Remote Config Revision Toast', () {
    test(
      'RemoteConfigController never notifies on fresh install or same revision, and notifies strictly once per revision advance',
      () async {
        final ed = Ed25519();
        final keyPair = await ed.newKeyPair();
        final pubKey = await keyPair.extractPublicKey();
        final pubB64 = base64Encode(pubKey.bytes);
        final nowUtc = DateTime.utc(2026, 12, 17, 12, 0);

        final rev10 = await _signV2Map(
          _buildUnsignedV2Payload(revision: 10, nowUtc: nowUtc),
          keyPair,
        );
        final rev11 = await _signV2Map(
          _buildUnsignedV2Payload(revision: 11, nowUtc: nowUtc),
          keyPair,
        );
        final rev12 = await _signV2Map(
          _buildUnsignedV2Payload(revision: 12, nowUtc: nowUtc),
          keyPair,
        );

        var servedBody = rev10;
        final httpClient = _FakeV2HttpClient((req) async {
          return http.Response(servedBody, 200);
        });
        final tempDir =
            await Directory.systemTemp.createTemp('azadi_rev_toast_test_');
        addTearDown(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          try {
            if (tempDir.existsSync()) {
              await tempDir.delete(recursive: true);
            }
          } on FileSystemException {
            // Windows Defender / async cache writer may hold temp handle briefly.
          }
        });

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        ProviderContainer createContainer() {
          return ProviderContainer(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              remoteConfigHttpClientProvider.overrideWithValue(httpClient),
              remoteConfigDirectHttpClientProvider
                  .overrideWithValue(httpClient),
              ed25519ConfigVerifierProvider.overrideWithValue(
                Ed25519ConfigVerifier(
                  primaryPublicKeyBase64: pubB64,
                  backupPublicKeyBase64: pubB64,
                ),
              ),
              lastValidConfigStoreProvider.overrideWithValue(
                LastValidConfigStore(overrideDirectory: tempDir),
              ),
              remoteConfigClockProvider.overrideWithValue(() => nowUtc),
            ],
          );
        }

        // 1. Fresh install: rev 0 -> rev 10 MUST NOT emit lastUpdatedRevision.
        final container1 = createContainer();
        addTearDown(container1.dispose);
        await container1.read(remoteConfigProvider.notifier).refresh();
        expect(container1.read(remoteConfigProvider).config.revision, 10);
        expect(
          container1.read(remoteConfigProvider).lastUpdatedRevision,
          isNull,
        );

        // 2. Refresh with same revision 10 -> still null.
        await container1.read(remoteConfigProvider.notifier).refresh();
        expect(
          container1.read(remoteConfigProvider).lastUpdatedRevision,
          isNull,
        );

        // 3. Revision advances 10 -> 11 -> notifies once for revision 11.
        servedBody = rev11;
        await container1.read(remoteConfigProvider.notifier).refresh();
        expect(container1.read(remoteConfigProvider).config.revision, 11);
        expect(container1.read(remoteConfigProvider).lastUpdatedRevision, 11);
        expect(SettingsRepository(prefs).loadLastNotifiedRevision(), 11);

        // 4. Fresh app session with persisted rev 11 & same server rev 11 -> never repeats.
        final container2 = createContainer();
        addTearDown(container2.dispose);
        await container2.read(remoteConfigProvider.notifier).refresh();
        expect(container2.read(remoteConfigProvider).config.revision, 11);
        expect(
          container2.read(remoteConfigProvider).lastUpdatedRevision,
          isNull,
        );

        // 5. Revision advances 11 -> 12 -> notifies once for revision 12.
        servedBody = rev12;
        await container2.read(remoteConfigProvider.notifier).refresh();
        expect(container2.read(remoteConfigProvider).config.revision, 12);
        expect(container2.read(remoteConfigProvider).lastUpdatedRevision, 12);
      },
    );

    testWidgets(
      'AzadiApp shows bilingual disconnected & connected Servers Updated toast, never disconnects VPN, has zero InkWell, and auto-dismisses',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(1140, 740));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

        for (final localeCode in <String>['en', 'fa']) {
          SharedPreferences.setMockInitialValues(<String, Object>{
            'appearance.skipSplashScreen': true,
            'appearance.localeCode': localeCode,
            'appearance.themeMode': 'dark',
          });
          final prefs = await SharedPreferences.getInstance();
          final remoteCtrl = _ControllableRemoteConfigController();
          final vpnAdapter = _RecordingVpnAdapter();

          final container = ProviderContainer(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              windowBridgeProvider.overrideWithValue(PlatformWindowBridge()),
              remoteConfigProvider.overrideWith(() => remoteCtrl),
              vpnEngineAdapterProvider.overrideWithValue(vpnAdapter),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              key: ValueKey<String>('scope_$localeCode'),
              container: container,
              child: AzadiApp(key: ValueKey<String>('app_$localeCode')),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));

          // Initially no toast.
          expect(find.byKey(const Key('servers_updated_toast')), findsNothing);

          // Disconnected update (rev 21): exact locale-specific text & zero InkWell.
          remoteCtrl.emitUpdatedRevision(21);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.byKey(const Key('servers_updated_toast')), findsOneWidget);
          expect(
            find.text(
              localeCode == 'fa' ? 'سرورها به‌روزرسانی شدند' : 'Servers updated',
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('servers_updated_toast')),
              matching: find.byType(InkWell),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(const Key('servers_updated_toast')),
              matching: find.byType(Icon),
            ),
            findsNothing,
          );

          // Auto-dismisses cleanly after 3.5s + animation.
          await tester.pump(const Duration(milliseconds: 3600));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byKey(const Key('servers_updated_toast')), findsNothing);

          // Emitting the exact same revision 21 again does NOT repeat.
          remoteCtrl.emitUpdatedRevision(21);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.byKey(const Key('servers_updated_toast')), findsNothing);

          // Connect VPN, then receive rev 22: must show reconnect-hint variant
          // and NEVER auto-disconnect the active tunnel.
          await container
              .read(vpnControllerProvider.notifier)
              .handlePrimaryTap();
          await tester.pump(const Duration(milliseconds: 100));
          expect(container.read(vpnControllerProvider).isConnected, isTrue);

          remoteCtrl.emitUpdatedRevision(22);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.byKey(const Key('servers_updated_toast')), findsOneWidget);
          expect(
            find.text(
              localeCode == 'fa'
                  ? 'سرورها به‌روزرسانی شدند — برای اعمال، یک بار قطع و وصل کنید'
                  : 'Servers updated — reconnect to apply changes',
            ),
            findsOneWidget,
          );
          expect(container.read(vpnControllerProvider).isConnected, isTrue);
          expect(vpnAdapter.disconnectCalls, 0);

          // Cleanly expire toast before next loop iteration.
          await tester.pump(const Duration(milliseconds: 3600));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byKey(const Key('servers_updated_toast')), findsNothing);
        }
      },
    );
  });

  group('M7.7 Item 2 — About Screen, Support Mailto Fallback & Links Audit', () {
    test(
      'launchSupportEmail calls mailto:support@azadivpn.me and copies email to clipboard when launcher fails or throws',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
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

        final launchedUris = <Uri>[];
        final ok = await launchSupportEmail(
          launcher: (uri) async {
            launchedUris.add(uri);
            return true;
          },
        );
        expect(ok, isTrue);
        expect(launchedUris, hasLength(1));
        expect(launchedUris.single.scheme, 'mailto');
        expect(launchedUris.single.path, 'support@azadivpn.me');
        expect(clipboardWritten, isNull);

        // Launcher returns false (e.g. no mail app installed on Windows).
        final failFalse = await launchSupportEmail(
          launcher: (_) async => false,
        );
        expect(failFalse, isFalse);
        expect(clipboardWritten, 'support@azadivpn.me');

        // Launcher throws PlatformException.
        clipboardWritten = null;
        final failThrow = await launchSupportEmail(
          launcher: (_) async => throw PlatformException(code: 'NO_HANDLER'),
        );
        expect(failThrow, isFalse);
        expect(clipboardWritten, 'support@azadivpn.me');
      },
    );

    testWidgets(
      'DesktopAboutScreen verifies all official links, mailto fallback copy (EN & FA), one-click email copy, zero InkWell, and Android play Donate hide',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.binding.setSurfaceSize(const Size(1280, 960));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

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

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        final launchedUris = <Uri>[];
        var mailtoShouldSucceed = true;

        Future<void> pumpAbout({
          required Locale locale,
          required Brightness brightness,
          bool simulateAndroidPlay = false,
        }) async {
          debugDefaultTargetPlatformOverride = simulateAndroidPlay
              ? TargetPlatform.android
              : TargetPlatform.windows;
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey<String>(
                'about_scope_${locale.languageCode}_${brightness.name}_$simulateAndroidPlay',
              ),
              overrides: [
                settingsRepositoryProvider
                    .overrideWithValue(SettingsRepository(prefs)),
                appBuildFlavorInfoProvider.overrideWith(
                  (_) async => simulateAndroidPlay,
                ),
                externalUrlLauncherProvider.overrideWithValue((uri) async {
                  launchedUris.add(uri);
                  if (uri.scheme == 'mailto') {
                    return mailtoShouldSucceed;
                  }
                  return true;
                }),
              ],
              child: MaterialApp(
                key: ValueKey<String>(
                  '${locale.languageCode}_${brightness.name}_$simulateAndroidPlay',
                ),
                locale: locale,
                localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                theme: AzadiTheme.build(
                  brightness: brightness,
                  locale: locale,
                ),
                home: const Scaffold(body: DesktopAboutScreen()),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 120));
        }

        // 1. English Dark audit on Windows: all links + version + zero InkWell.
        await pumpAbout(locale: const Locale('en'), brightness: Brightness.dark);
        expect(find.byType(InkWell), findsNothing);
        expect(find.byType(Icon), findsNothing);
        expect(find.text('v1.0.0'), findsNWidgets(2));
        expect(find.text('support@azadivpn.me'), findsOneWidget);
        expect(find.byKey(const Key('about_donate_link_row')), findsOneWidget);

        Future<void> tapRow(Key key) async {
          final finder = find.byKey(key);
          await tester.ensureVisible(finder);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(finder);
          await tester.pump(const Duration(milliseconds: 100));
        }

        await tapRow(const Key('about_github_link_row'));
        await tapRow(const Key('about_license_link_row'));
        await tapRow(const Key('about_website_link_row'));
        await tapRow(const Key('about_privacy_link_row'));
        await tapRow(const Key('about_donate_link_row'));
        await tapRow(const Key('about_support_email_row'));

        expect(
          launchedUris.map((u) => u.toString()).toList(),
          <String>[
            'https://github.com/Meraj720/azadi-vpn-client',
            'https://github.com/Meraj720/azadi-vpn-client/blob/main/LICENSE',
            'https://azadivpn.me',
            'https://azadivpn.me/privacy',
            'https://azadivpn.me/donate',
            'mailto:support@azadivpn.me',
          ],
        );

        // 2. When mailto fails on Windows (no email client), auto-copies & shows EN message.
        mailtoShouldSucceed = false;
        clipboardWritten = null;
        await tapRow(const Key('about_support_email_row'));
        expect(clipboardWritten, 'support@azadivpn.me');
        expect(
          find.text('Support email copied: support@azadivpn.me'),
          findsOneWidget,
        );

        // 3. Dedicated one-click Copy email button copies & shows feedback.
        clipboardWritten = null;
        await tapRow(const Key('about_copy_support_email_button'));
        expect(clipboardWritten, 'support@azadivpn.me');

        // 4. Persian RTL Light audit: mailto fallback shows Persian confirmation.
        await pumpAbout(
          locale: const Locale('fa'),
          brightness: Brightness.light,
        );
        expect(find.byType(InkWell), findsNothing);
        expect(find.text('نسخه ۱.۰.۰'), findsOneWidget);
        expect(find.text('support@azadivpn.me'), findsOneWidget);
        clipboardWritten = null;
        await tapRow(const Key('about_support_email_row'));
        expect(clipboardWritten, 'support@azadivpn.me');
        expect(
          find.text('ایمیل پشتیبانی کپی شد: support@azadivpn.me'),
          findsOneWidget,
        );

        // 5. Android play flavor hides Donate row strictly.
        await pumpAbout(
          locale: const Locale('en'),
          brightness: Brightness.dark,
          simulateAndroidPlay: true,
        );
        expect(find.byKey(const Key('about_donate_link_row')), findsNothing);
      },
    );

    testWidgets(
      'SupportReportDialog & MobileSettingsScreen copy support@azadivpn.me with bilingual feedback when mailto fails and keep zero InkWell',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        await tester.binding.setSurfaceSize(const Size(430, 932));
        addTearDown(() async {
          await tester.binding.setSurfaceSize(null);
          debugDefaultTargetPlatformOverride = null;
        });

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

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        // 1. MobileSettingsScreen support email fallback + official links + zero InkWell/Donate.
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              externalUrlLauncherProvider.overrideWithValue((_) async => false),
            ],
            child: MaterialApp(
              locale: const Locale('fa'),
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: const Locale('fa'),
              ),
              home: const Scaffold(body: MobileSettingsScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.byType(InkWell), findsNothing);
        expect(find.textContaining('Donate'), findsNothing);

        final supportRow = find.byKey(const Key('mobile_support_email_row'));
        await tester.scrollUntilVisible(
          supportRow,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('support@azadivpn.me'), findsOneWidget);

        await tester.tap(supportRow);
        await tester.pump(const Duration(milliseconds: 150));
        expect(clipboardWritten, 'support@azadivpn.me');
        expect(
          find.text('ایمیل پشتیبانی کپی شد: support@azadivpn.me'),
          findsOneWidget,
        );

        // 2. SupportReportDialog Email button fallback on failed mailto.
        clipboardWritten = null;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsRepositoryProvider
                  .overrideWithValue(SettingsRepository(prefs)),
              platformAudioBridgeProvider
                  .overrideWithValue(_SilentAudioBridge()),
              externalUrlLauncherProvider.overrideWithValue((_) async => false),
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
              home: const Scaffold(body: SupportReportDialog()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        final emailBtn = find.text('Email support@azadivpn.me');
        await tester.ensureVisible(emailBtn);
        await tester.tap(emailBtn);
        await tester.pump(const Duration(milliseconds: 150));

        expect(clipboardWritten, 'support@azadivpn.me');
        expect(
          find.text('Support email copied: support@azadivpn.me'),
          findsWidgets,
        );
      },
    );
  });
}
