import 'package:azadi_vpn/app.dart';
import 'package:azadi_vpn/config/settings/app_settings.dart';
import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/constants/brand_constants.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/ui/icons/azadi_icon.dart';
import 'package:azadi_vpn/ui/icons/azadi_icons.dart';
import 'package:azadi_vpn/ui/theme/azadi_colors.dart';
import 'dart:async';
import 'dart:io';

import 'package:azadi_vpn/ui/theme/azadi_typography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MissingFontAssetBundle extends AssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Simulated public build: asset not present ($key)');
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    throw FlutterError('Simulated public build: string asset not present ($key)');
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) async {
    throw FlutterError('Simulated public build: manifest not present ($key)');
  }

  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) async {
    throw FlutterError(
      'Simulated public build: binary manifest not present ($key)',
    );
  }
}

class _SingleFontAssetBundle extends AssetBundle {
  static const String _mockKey = 'assets/fonts/iranyekan/IRANYekanRegular.ttf';

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') {
      final encoded = const StandardMessageCodec().encodeMessage(
        <Object?, Object?>{
          _mockKey: <Object?>[
            <String, Object?>{'asset': _mockKey},
          ],
        },
      );
      return encoded!;
    }
    if (key == _mockKey) {
      // Reuse the open-source bundled Vazirmatn TTF bytes for deterministic test loading.
      return rootBundle.load('assets/fonts/vazirmatn/Vazirmatn-Regular.ttf');
    }
    throw FlutterError('Unexpected test asset lookup: $key');
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      rootBundle.loadString(key, cache: cache);

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) =>
      rootBundle.loadStructuredData(key, parser);

  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) async {
    final data = await load(key);
    return parser(data);
  }
}

class _FakePlatformAudioBridge extends PlatformAudioBridge {
  final List<AzadiSoundEffect> playedEffects = [];

  @override
  Future<bool> play(AzadiSoundEffect effect) async {
    playedEffects.add(effect);
    return true;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Brand & Assets Integrity', () {
    test('locked brand constants match specification', () {
      expect(BrandConstants.appName, 'Azadi VPN');
      expect(BrandConstants.appDomain, 'azadivpn.me');
      expect(BrandConstants.applicationId, 'me.azadivpn.app');
      expect(BrandConstants.uriScheme, 'azadivpn://');
      expect(BrandConstants.approvedSlogans.length, 13);
    });

    test('color palette tokens match azadi-color-studio.html', () {
      expect(AzadiColors.primary300, const Color(0xFF2DD4BF));
      expect(AzadiColors.primary400, const Color(0xFF14B8A6));
      expect(AzadiColors.primary600, const Color(0xFF0F766E));
      expect(AzadiColors.navy950, const Color(0xFF060A15));
      expect(AzadiColors.navy900, const Color(0xFF090E1C));
      expect(AzadiColors.navy800, const Color(0xFF111C35));
      expect(AzadiColors.marble100, const Color(0xFFFCF9F4));
      expect(AzadiPaletteExtension.dark.onCta, AzadiColors.navy950);
      expect(AzadiPaletteExtension.light.onCta, AzadiColors.marble50);
    });
  });

  group('48-Icon Pure Technical Monoline Kit', () {
    test('contains exactly 48 unique icons across 5 categories', () {
      expect(AzadiIcons.all.length, 48);
      final slugs = AzadiIcons.all.map((e) => e.slug).toSet();
      expect(slugs.length, 48);

      final counts = <AzadiIconCategory, int>{};
      for (final icon in AzadiIcons.all) {
        counts[icon.category] = (counts[icon.category] ?? 0) + 1;
      }
      expect(counts[AzadiIconCategory.brand], 8);
      expect(counts[AzadiIconCategory.network], 8);
      expect(counts[AzadiIconCategory.ui], 15);
      expect(counts[AzadiIconCategory.settings], 10);
      expect(counts[AzadiIconCategory.growth], 7);
    });

    test('optical stroke width matrix matches locked spec', () {
      expect(AzadiIcon.opticalStrokeWidth(16, isBoosted: false), 2.0);
      expect(AzadiIcon.opticalStrokeWidth(16, isBoosted: true), 2.0);
      expect(AzadiIcon.opticalStrokeWidth(20, isBoosted: false), 1.75);
      expect(AzadiIcon.opticalStrokeWidth(20, isBoosted: true), 2.0);
      expect(AzadiIcon.opticalStrokeWidth(24, isBoosted: false), 1.75);
      expect(AzadiIcon.opticalStrokeWidth(24, isBoosted: true), 2.0);
      expect(AzadiIcon.opticalStrokeWidth(32, isBoosted: false), 1.5);
      expect(AzadiIcon.opticalStrokeWidth(32, isBoosted: true), 1.75);
    });

    test('exactly 8 directional icons are marked for RTL mirroring', () {
      final rtlSlugs = AzadiIcons.all
          .where((icon) => icon.rtlMirror)
          .map((icon) => icon.slug)
          .toSet();
      expect(rtlSlugs, {
        'smart-route',
        'split-tunnel',
        'chevron-forward',
        'arrow-back',
        'external-link',
        'logout',
        'support-chat',
        'share-referral',
      });
    });

    testWidgets('mirrors directional icon in RTL and not in LTR',
        (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.rtl,
          child: AzadiIcon(AzadiIconId.arrowBack),
        ),
      );
      expect(find.byType(Transform), findsOneWidget);

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: AzadiIcon(AzadiIconId.arrowBack),
        ),
      );
      expect(find.byType(Transform), findsNothing);
    });
  });

  group('Audio Toggles & Settings Persistence', () {
    test('defaults match updated System/EN/audio defaults', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = SettingsRepository(prefs);
      final defaults = repo.load();

      expect(defaults.themeMode, ThemeMode.system);
      expect(defaults.localeCode, 'system');
      expect(
        AppSettings.resolveEffectiveLocaleCode(
          'system',
          platformLocale: const Locale('fa', 'IR'),
        ),
        'fa',
      );
      expect(
        AppSettings.resolveEffectiveLocaleCode(
          'system',
          platformLocale: const Locale('en', 'US'),
        ),
        'en',
      );
      expect(
        AppSettings.resolveEffectiveLocaleCode(
          'system',
          platformLocale: const Locale('de', 'DE'),
        ),
        'en',
      );
      expect(defaults.audioConnectionAndAlerts, true);
      expect(defaults.audioSplashChime, true);
      expect(defaults.audioTactileClicks, false);
      expect(defaults.closeButtonBehavior, CloseButtonBehavior.askEveryTime);

      await repo.saveCloseButtonBehavior(CloseButtonBehavior.quitCompletely);
      expect(repo.load().closeButtonBehavior, CloseButtonBehavior.quitCompletely);
      await repo.saveCloseButtonBehavior(CloseButtonBehavior.minimizeToTray);
      expect(repo.load().closeButtonBehavior, CloseButtonBehavior.minimizeToTray);
    });

    test('Windows first-launch locale reads default_locale.txt only when SharedPreferences is unset',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('azadi_locale_test_');
      try {
        final fakeExe =
            '${tempDir.path}${Platform.pathSeparator}azadi_vpn.exe';
        final localeFile =
            File('${tempDir.path}${Platform.pathSeparator}default_locale.txt');

        // Missing file returns null -> falls back to 'system'.
        expect(
          SettingsRepository.readDefaultLocaleFileNextToExecutable(
            executablePath: fakeExe,
          ),
          isNull,
        );

        // Installer wrote 'fa' -> first launch picks 'fa'.
        localeFile.writeAsStringSync('fa\r\n');
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final repo = SettingsRepository(
          prefs,
          readWindowsDefaultLocale: () =>
              SettingsRepository.readDefaultLocaleFileNextToExecutable(
            executablePath: fakeExe,
          ),
        );
        expect(repo.load().localeCode, 'fa');

        // Installer wrote 'en' -> first launch picks 'en'.
        localeFile.writeAsStringSync('EN\n');
        expect(repo.load().localeCode, 'en');

        // Unsupported value is ignored -> falls back to 'system'.
        localeFile.writeAsStringSync('de');
        expect(repo.load().localeCode, 'system');

        // Saved SharedPreferences value always takes precedence over file.
        localeFile.writeAsStringSync('fa');
        await repo.saveLocaleCode('en');
        expect(repo.load().localeCode, 'en');

        await repo.saveLocaleCode('system');
        expect(repo.load().localeCode, 'system');
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('AzadiAudioService gates all 6 effects by the 3 user toggles',
        () async {
      final bridge = _FakePlatformAudioBridge();
      final service = AzadiAudioService(bridge);

      const defaultSettings = AppSettings();
      expect(
        await service.play(AzadiSoundEffect.splash, settings: defaultSettings),
        true,
      );
      expect(
        await service.play(
          AzadiSoundEffect.connected,
          settings: defaultSettings,
        ),
        true,
      );
      expect(
        await service.play(AzadiSoundEffect.tap, settings: defaultSettings),
        false,
      );

      final tactileOnly = defaultSettings.copyWith(
        audioSplashChime: false,
        audioConnectionAndAlerts: false,
        audioTactileClicks: true,
      );
      expect(
        await service.play(AzadiSoundEffect.splash, settings: tactileOnly),
        false,
      );
      expect(
        await service.play(AzadiSoundEffect.error, settings: tactileOnly),
        false,
      );
      expect(
        await service.play(AzadiSoundEffect.tap, settings: tactileOnly),
        true,
      );
      expect(
        bridge.playedEffects,
        [
          AzadiSoundEffect.splash,
          AzadiSoundEffect.connected,
          AzadiSoundEffect.tap,
        ],
      );
    });

    test(
      'Android in-app audio routes exclusively to Media stream (USAGE_MEDIA / STREAM_MUSIC) without stealing audio focus',
      () {
        final soundMgr = File(
          'android/app/src/main/kotlin/me/azadivpn/app/SoundEffectManager.kt',
        ).readAsStringSync();
        expect(soundMgr, contains('AudioAttributes.USAGE_MEDIA'));
        expect(soundMgr, contains('AudioManager.STREAM_MUSIC'));
        expect(soundMgr, contains('getStreamVolume(AudioManager.STREAM_MUSIC)'));
        expect(soundMgr, contains('isStreamMute(AudioManager.STREAM_MUSIC)'));
        expect(soundMgr.contains('USAGE_ASSISTANCE_SONIFICATION'), isFalse);
        expect(soundMgr.contains('USAGE_NOTIFICATION'), isFalse);
        expect(soundMgr.contains('STREAM_NOTIFICATION'), isFalse);
        expect(soundMgr.contains('STREAM_RING'), isFalse);
        // SoundPool must never call requestAudioFocus (keeps user music playing).
        expect(soundMgr.contains('requestAudioFocus'), isFalse);

        final mainActivity = File(
          'android/app/src/main/kotlin/me/azadivpn/app/MainActivity.kt',
        ).readAsStringSync();
        expect(
          mainActivity,
          contains('volumeControlStream = AudioManager.STREAM_MUSIC'),
        );

        final videoModal =
            File('lib/ui/widgets/remote/video_ad_modal.dart').readAsStringSync();
        expect(
          videoModal,
          contains('VideoPlayerOptions(mixWithOthers: true)'),
        );
      },
    );
  });

  group('AzadiFontLoader & Bilingual/Theme App Shell', () {
    test('gracefully falls back when IRANYekan TTF assets are absent',
        () async {
      AzadiFontLoader.resetForTesting();
      await AzadiFontLoader.loadIfPresent(bundle: _MissingFontAssetBundle());
      expect(AzadiFontLoader.hasIranYekan, isFalse);
      expect(AzadiFontLoader.loadedWeightsCount, 0);
    });

    test('loads IRANYekan TTF assets when declared in AssetManifest', () async {
      AzadiFontLoader.resetForTesting();
      await AzadiFontLoader.loadIfPresent(bundle: _SingleFontAssetBundle());
      expect(AzadiFontLoader.hasIranYekan, isTrue);
      expect(AzadiFontLoader.loadedWeightsCount, 1);
      AzadiFontLoader.resetForTesting();
    });

    testWidgets('toggles Dark/Light and FA (RTL) / EN (LTR) with zero Icons.*',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.binding.setSurfaceSize(const Size(1120, 760));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        debugDefaultTargetPlatformOverride = null;
      });

      SharedPreferences.setMockInitialValues({
        'appearance.skipSplashScreen': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeBridge = _FakePlatformAudioBridge();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsRepositoryProvider
                .overrideWithValue(SettingsRepository(prefs)),
            platformAudioBridgeProvider.overrideWithValue(fakeBridge),
          ],
          child: const AzadiApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Default locale is EN (LTR) and System theme.
      expect(find.byType(Icon), findsNothing);
      final ltrDir = Directionality.of(
        tester.element(find.text('Click Azadi to Connect')),
      );
      expect(ltrDir, TextDirection.ltr);

      // Navigate to Settings tab in Desktop sidebar and toggle Language & Theme.
      await tester.tap(find.text('Settings'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('فارسی'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('زبان برنامه'), findsOneWidget);
      final rtlDir = Directionality.of(
        tester.element(find.text('زبان برنامه')),
      );
      expect(rtlDir, TextDirection.rtl);

      // Toggle theme to Light Marble.
      await tester.tap(find.text('روشن'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(
        Theme.of(tester.element(find.byWidget(scaffold))).brightness,
        Brightness.light,
      );
      expect(find.byType(Icon), findsNothing);
    });
  });
}
