import 'dart:convert';

import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/l10n/app_localizations.dart';
import 'package:azadi_vpn/core/remote_config/telemetry_service.dart';
import 'package:azadi_vpn/core/remote_config/update_service.dart';
import 'package:azadi_vpn/core/telemetry/in_memory_log_store.dart';
import 'package:azadi_vpn/core/telemetry/zero_pii_diagnostic_report.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/ui/desktop/desktop_shell.dart';
import 'package:azadi_vpn/ui/mobile/mobile_home_screen.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:azadi_vpn/ui/widgets/remote/support_report_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingLogsNotifier extends InMemoryLogStoreNotifier {
  _RecordingLogsNotifier(this._seed);
  final List<AzadiLogEntry> _seed;

  @override
  InMemoryLogsState build() => InMemoryLogsState(entries: _seed);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase M6.5-E — Strict Zero-PII Diagnostic Scrubber & Report Bundle', () {
    const injectedSecrets = <String>[
      // User / Carrier / VPS IPv4 & IPv6
      '198.51.100.77',
      '203.0.113.10',
      '2001:db8:85a3::8a2e:370:7334',
      '2606:4700:4700::1111',
      // Rotating UUID
      'a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d',
      // Reality keys & short_id
      'xYz9876543210ABCDEFGHIJKLMNOPQRSTUVWXYZ_abc',
      '01ab23cd99ef',
      // Ed25519 signature & token
      'SGVsbG8tdGhpcy1pcy1hLWZha2UtNjQtYnl0ZS1lZDI1NTE5LXNpZ25hdHVyZS1mb3ItdGVzdGluZy0xMjM0NQ==',
      'sk_live_azadi_secret_token_98765',
      'eyJhbGciOiJFZERTQSIsInR5cCI6IkpXVCJ9_fake_jwt_token',
      // Wi-Fi SSID, BSSID / MAC & Device Hardware IDs
      'MerajHomeWiFi5G',
      'AA:BB:CC:11:22:33',
      '9f8e7d6c5b4a3210fedc',
      '356938035643809',
      // User browsing URLs/domains & local usernames
      'private-bank-portal.ir',
      'secret-user-site.example.org',
      'MerajOwner',
    ];

    test('DiagnosticScrubber redacts IPv4, IPv6, UUID, Reality keys, Ed25519 sigs, tokens, SSID/MAC, HWIDs, and domains with 0 leakage', () {
      const rawDirtyInput = '''
[connect] user=C:\\Users\\MerajOwner\\AppData network ssid="MerajHomeWiFi5G" bssid=AA:BB:CC:11:22:33
[device] android_id=9f8e7d6c5b4a3210fedc imei=356938035643809
[vps] dialing 203.0.113.10:443 from client 198.51.100.77 and [2606:4700:4700::1111]:443 (2001:db8:85a3::8a2e:370:7334)
[vless] uuid=a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d public_key=xYz9876543210ABCDEFGHIJKLMNOPQRSTUVWXYZ_abc short_id=01ab23cd99ef
[auth] sig=SGVsbG8tdGhpcy1pcy1hLWZha2UtNjQtYnl0ZS1lZDI1NTE5LXNpZ25hdHVyZS1mb3ItdGVzdGluZy0xMjM0NQ== Authorization: Bearer eyJhbGciOiJFZERTQSIsInR5cCI6IkpXVCJ9_fake_jwt_token token=sk_live_azadi_secret_token_98765
[browse] GET https://private-bank-portal.ir/account and secret-user-site.example.org exitCode=2
''';

      final scrubbed = DiagnosticScrubber.scrub(rawDirtyInput);
      final telemetryScrubbed = TelemetryScrubber.scrubText(rawDirtyInput);

      for (final secret in injectedSecrets) {
        expect(
          scrubbed.contains(secret),
          isFalse,
          reason: 'Zero-PII leak detected in DiagnosticScrubber for: $secret',
        );
        expect(
          telemetryScrubbed.contains(secret),
          isFalse,
          reason: 'Zero-PII leak detected in TelemetryScrubber for: $secret',
        );
      }

      expect(scrubbed.contains('[REDACTED]'), isTrue);
      // Preserves non-PII technical exit status cleanly
      expect(scrubbed.contains('exitCode=2'), isTrue);
    });

    test('DiagnosticReportBuilder produces only allowed technical metadata, [REDACTED] logs, and manual mailto URI', () {
      final rawEntries = <AzadiLogEntry>[
        AzadiLogEntry(
          id: 1,
          timestamp: DateTime.utc(2026, 12, 13, 15, 0, 1),
          level: AzadiLogLevel.warn,
          module: 'core',
          message:
              'aether handshake failed on 203.0.113.10 ssid="MerajHomeWiFi5G" '
              'uuid=a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d '
              'public_key=xYz9876543210ABCDEFGHIJKLMNOPQRSTUVWXYZ_abc '
              'visited https://secret-user-site.example.org/watch exit=17',
        ),
      ];

      final bundle = DiagnosticReportBuilder.build(
        settings: const AppSettings(routeMode: AzadiRouteMode.smartConnect),
        vpnState: const VpnSessionState(
          status: VpnConnectionStatus.error,
          activeTransport: 'Aether MASQUE 198.51.100.77',
          warpStage: WarpConnectionStage.failed,
          errorCode: VpnErrorCode.handshakeTimeout,
        ),
        logEntries: rawEntries,
        networkType: DiagnosticNetworkType.cellular,
        appVersionOverride: '1.0.0',
        osOverride: 'Android',
      );

      final plainText = bundle.formatPlainText();
      final jsonStr = jsonEncode(bundle.toJson());

      for (final payload in <String>[plainText, jsonStr]) {
        for (final secret in injectedSecrets) {
          expect(
            payload.contains(secret),
            isFalse,
            reason: 'Leaked PII "$secret" into diagnostic bundle output!',
          );
        }
      }

      expect(bundle.appVersion, '1.0.0');
      expect(bundle.osLabel, 'Android');
      expect(bundle.networkType, DiagnosticNetworkType.cellular);
      expect(bundle.selectedMode, 'Smart Connect');
      expect(bundle.warpStage, WarpConnectionStage.failed);
      expect(bundle.errorCode, VpnErrorCode.handshakeTimeout);
      expect(bundle.coreExitStatus, 'exit=17');
      expect(bundle.attemptedTransport.contains('[REDACTED]'), isTrue);

      final mailto = DiagnosticReportBuilder.buildSupportMailtoUri(
        bundle,
        userNote: 'Tried Irancell LTE from 198.51.100.77',
      );
      expect(mailto.scheme, 'mailto');
      expect(mailto.path, 'support@azadivpn.me');
      expect(mailto.queryParameters['body']!.contains('198.51.100.77'), isFalse);
      expect(mailto.queryParameters['body']!.contains('[REDACTED]'), isTrue);
    });

    testWidgets('SupportReportDialog surfaces manual Zero-PII preview with redacted logs and zero auto-transmission', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            inMemoryLogStoreProvider.overrideWith(
              () => _RecordingLogsNotifier(<AzadiLogEntry>[
                AzadiLogEntry(
                  id: 1,
                  timestamp: DateTime.utc(2026, 12, 13, 15, 5, 0),
                  level: AzadiLogLevel.error,
                  module: 'core',
                  message: TelemetryScrubber.scrubText(
                    'dial 203.0.113.10 uuid=a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d '
                    'ssid=MerajHomeWiFi5G exit=2',
                  ),
                ),
              ]),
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
            home: const Scaffold(body: SupportReportDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final previewBtn = find.text('Preview Zero-PII Bundle');
      expect(previewBtn, findsOneWidget);
      await tester.ensureVisible(previewBtn);
      await tester.tap(previewBtn);
      await tester.pump();

      expect(find.textContaining('Destination (manual send): support@azadivpn.me'), findsOneWidget);
      expect(find.textContaining('203.0.113.10'), findsNothing);
      expect(find.textContaining('MerajHomeWiFi5G'), findsNothing);
      expect(find.textContaining('[REDACTED]'), findsWidgets);
    });

    testWidgets('hides Donate button only on Android play flavor while showing it on Android direct and Windows', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      // 1. Android Play flavor -> Donate pill must be hidden
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        await tester.binding.setSurfaceSize(null);
      });

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('donate-play'),
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            appBuildFlavorInfoProvider.overrideWith((_) async => true),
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
            home: Scaffold(body: MobileHomeScreen(onOpenServers: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AzadiDonatePillButton), findsNothing);
      expect(find.byTooltip('Donate'), findsNothing);
      expect(find.text('Donate'), findsNothing);

      // 2. Android Direct flavor -> Donate pill must be visible (compact icon + tooltip)
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('donate-direct'),
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            appBuildFlavorInfoProvider.overrideWith((_) async => false),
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
            home: Scaffold(body: MobileHomeScreen(onOpenServers: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AzadiDonatePillButton), findsOneWidget);
      expect(find.byTooltip('Donate'), findsOneWidget);

      // 3. Windows Desktop -> Donate pill must be visible
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.binding.setSurfaceSize(const Size(1100, 740));
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('donate-windows'),
          overrides: [
            settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
            appBuildFlavorInfoProvider.overrideWith((_) async => false),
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
            home: DesktopShell(
              selectedTab: DesktopNavTab.home,
              onSelectTab: (_) {},
              onReplaySplash: () {},
              onQuitRequested: () async {},
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AzadiDonatePillButton), findsOneWidget);
      expect(find.text('Donate'), findsOneWidget);
    });
  });
}
