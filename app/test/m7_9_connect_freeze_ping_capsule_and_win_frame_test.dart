import 'dart:async';
import 'dart:io';

import 'package:azadi_vpn/config/settings/settings_provider.dart';
import 'package:azadi_vpn/config/settings/settings_repository.dart';
import 'package:azadi_vpn/core/audio/audio_service.dart';
import 'package:azadi_vpn/core/audio/sound_effect.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_models.dart';
import 'package:azadi_vpn/core/remote_config/remote_config_service.dart';
import 'package:azadi_vpn/core/vpn/core_orchestrator.dart';
import 'package:azadi_vpn/core/vpn/vpn_controller.dart';
import 'package:azadi_vpn/core/vpn/vpn_state.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:azadi_vpn/ui/shared/azadi_ui_primitives.dart';
import 'package:azadi_vpn/ui/theme/azadi_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentAudioBridge extends PlatformAudioBridge {
  final List<AzadiSoundEffect> played = <AzadiSoundEffect>[];

  @override
  Future<bool> play(AzadiSoundEffect effect) async {
    played.add(effect);
    return true;
  }

  @override
  Future<void> dispose() async {}
}

class _StaticRemoteConfigController extends RemoteConfigController {
  @override
  RemoteConfigState build() =>
      RemoteConfigState(config: RemoteConfigPayload.defaults());

  @override
  Future<RemoteConfigPayload> ensureConfigReadyForConnect({
    bool requireGlobalNodes = false,
    bool Function()? isCancelled,
  }) async =>
      state.config;

  @override
  Future<void> onVpnConnected() async {}
}

class _SlowTeardownAdapter implements VpnEngineAdapter {
  final StreamController<VpnEngineStatusUpdate> _updates =
      StreamController<VpnEngineStatusUpdate>.broadcast();

  int connectCalls = 0;
  int cancelCalls = 0;
  int disconnectCalls = 0;
  Completer<VpnConnectResult>? activeConnect;
  Completer<void>? activeCancel;
  Completer<void>? activeDisconnect;

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _updates.stream;

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) {
    connectCalls++;
    final completer = Completer<VpnConnectResult>();
    activeConnect = completer;
    return completer.future;
  }

  @override
  Future<void> cancelConnect() async {
    cancelCalls++;
    final completer = Completer<void>();
    activeCancel = completer;
    final pendingConnect = activeConnect;
    if (pendingConnect != null && !pendingConnect.isCompleted) {
      pendingConnect.completeError(
        const VpnOrchestrationAbortException(
          errorCode: VpnErrorCode.none,
          reason: 'Cancelled by user',
        ),
      );
    }
    return completer.future;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    final completer = Completer<void>();
    activeDisconnect = completer;
    return completer.future;
  }

  Future<void> dispose() => _updates.close();
}

void main() {
  group('Issue 1 — Rapid connect button taps stay ultra-agile and never freeze', () {
    test(
      'rapid 9-click UI burst toggles UI on every tap and coalesces into 1 clean native connect',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final adapter = _SlowTeardownAdapter();
        final audio = _SilentAudioBridge();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              SettingsRepository(prefs),
            ),
            remoteConfigProvider.overrideWith(_StaticRemoteConfigController.new),
            platformAudioBridgeProvider.overrideWithValue(audio),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await adapter.dispose();
        });

        final ctrl = container.read(vpnControllerProvider.notifier);

        // 9 rapid clicks (Connect -> Cancel -> ... -> Connect), 30ms apart.
        final tapFutures = <Future<void>>[];
        for (var i = 0; i < 9; i++) {
          tapFutures.add(ctrl.handlePrimaryTap(fromUiTap: true));
          final expectConnecting = i.isEven;
          expect(
            container.read(vpnControllerProvider).status,
            expectConnecting
                ? VpnConnectionStatus.connecting
                : VpnConnectionStatus.idle,
            reason: 'Tap #$i must update UI immediately without dropping clicks',
          );
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }

        // During the burst, zero native calls were wasted.
        expect(adapter.connectCalls, 0);
        expect(adapter.cancelCalls, 0);

        // After the brief settle window, exactly 1 native connect starts.
        await Future<void>.delayed(const Duration(milliseconds: 110));
        expect(adapter.connectCalls, 1);
        expect(adapter.cancelCalls, 0);

        adapter.activeConnect!.complete(
          const VpnConnectResult(
            transportLabel: 'VLESS + Reality (TUN)',
            latencyMs: 112,
          ),
        );
        await Future.wait<void>(tapFutures);
        expect(container.read(vpnControllerProvider).isConnected, isTrue);
      },
    );

    test(
      'clicking Connect while cancel/disconnect teardown is in flight updates UI immediately and auto-connects once teardown completes',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final adapter = _SlowTeardownAdapter();
        final audio = _SilentAudioBridge();

        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              SettingsRepository(prefs),
            ),
            remoteConfigProvider.overrideWith(_StaticRemoteConfigController.new),
            platformAudioBridgeProvider.overrideWithValue(audio),
            vpnEngineAdapterProvider.overrideWithValue(adapter),
          ],
        );
        addTearDown(() async {
          container.dispose();
          await adapter.dispose();
        });

        final ctrl = container.read(vpnControllerProvider.notifier);

        // Tap 1: starts native connect #1 immediately (direct call, 0ms settle).
        final tap1 = ctrl.handlePrimaryTap();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(vpnControllerProvider).isConnecting, isTrue);
        expect(adapter.connectCalls, 1);

        // Tap 2: cancel while connect #1 is active -> UI flips to idle instantly,
        // native cancelConnect() stays pending in background.
        final tap2 = ctrl.handlePrimaryTap();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(vpnControllerProvider).isIdle, isTrue);
        expect(ctrl.isTeardownInFlight, isTrue);
        expect(adapter.cancelCalls, 1);

        // Tap 3: click Connect AGAIN while cancelConnect() is STILL pending ->
        // UI must NOT ignore the click; it flips immediately to connecting and
        // waits in background without overlapping native calls.
        final tap3 = ctrl.handlePrimaryTap();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(vpnControllerProvider).isConnecting, isTrue);
        expect(adapter.connectCalls, 1);

        // Once teardown finishes, reconciler automatically launches connect #2!
        adapter.activeCancel!.complete();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(ctrl.isTeardownInFlight, isFalse);
        expect(adapter.connectCalls, 2);

        adapter.activeConnect!.complete(
          const VpnConnectResult(
            transportLabel: 'VLESS + Reality (TUN)',
            latencyMs: 98,
          ),
        );
        await Future.wait<void>(<Future<void>>[tap1, tap2, tap3]);
        expect(container.read(vpnControllerProvider).isConnected, isTrue);

        // Tap 4: disconnect -> UI flips to idle immediately while disconnect runs.
        final discTap = ctrl.handlePrimaryTap();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(vpnControllerProvider).isIdle, isTrue);
        expect(ctrl.isTeardownInFlight, isTrue);
        expect(adapter.disconnectCalls, 1);

        // Tap 5: click Connect immediately while disconnect is still finishing ->
        // UI flips to connecting instantly, waits for disconnect, then connects!
        final reconnectTap = ctrl.handlePrimaryTap();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(vpnControllerProvider).isConnecting, isTrue);
        expect(adapter.connectCalls, 2);

        adapter.activeDisconnect!.complete();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(adapter.connectCalls, 3);

        adapter.activeConnect!.complete(
          const VpnConnectResult(
            transportLabel: 'VLESS + Reality (TUN)',
            latencyMs: 95,
          ),
        );
        await Future.wait<void>(<Future<void>>[discTap, reconnectTap]);
        expect(container.read(vpnControllerProvider).isConnected, isTrue);
      },
    );

    test(
      'Android & Windows native teardown paths stay off the UI thread',
      () {
        final bridgeSource = File(
          'android/app/src/main/kotlin/me/azadivpn/app/vpn/VpnBridgeHandler.kt',
        ).readAsStringSync();
        expect(bridgeSource, contains('cancelInFlightAsync'));
        expect(bridgeSource, contains('disconnectAsync'));

        final serviceSource = File(
          'android/app/src/main/kotlin/me/azadivpn/app/vpn/AzadiVpnService.kt',
        ).readAsStringSync();
        expect(serviceSource, contains('teardownExecutor'));
        expect(serviceSource, contains('pipelineGeneration'));
        expect(serviceSource, contains('private fun closeLibboxAndTun()'));

        final userProxyRunnerSource = File(
          'lib/platform/windows/windows_user_proxy_runner.dart',
        ).readAsStringSync();
        expect(
          userProxyRunnerSource,
          contains('terminateOrphanedCoresInDirAsync'),
        );
        expect(
          userProxyRunnerSource,
          isNot(contains('terminateOrphanedCoresInDir(')),
        );
      },
    );
  });

  group('Issue 2 — Home ping capsule keeps identical height across states', () {
    for (final locale in const <Locale>[Locale('en'), Locale('fa')]) {
      testWidgets(
        'AzadiLatencyCapsule height stays identical across idle, connected & refreshing (${locale.languageCode})',
        (tester) async {
          final isFa = locale.languageCode == 'fa';
          const idleKey = Key('capsule_idle');
          const unmeasuredKey = Key('capsule_unmeasured');
          const connectedKey = Key('capsule_connected');
          const refreshingKey = Key('capsule_refreshing');

          await tester.pumpWidget(
            MaterialApp(
              theme: AzadiTheme.build(
                brightness: Brightness.dark,
                locale: locale,
              ),
              home: Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AzadiLatencyCapsule(
                        key: idleKey,
                        pingMs: 123,
                        isFa: isFa,
                        onTap: null,
                      ),
                      AzadiLatencyCapsule(
                        key: unmeasuredKey,
                        pingMs: null,
                        isFa: isFa,
                        onTap: null,
                      ),
                      AzadiLatencyCapsule(
                        key: connectedKey,
                        pingMs: 135,
                        isFa: isFa,
                        onTap: () {},
                      ),
                      AzadiLatencyCapsule(
                        key: refreshingKey,
                        pingMs: 135,
                        isFa: isFa,
                        onTap: () {},
                        isRefreshing: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          final idleH = tester.getSize(find.byKey(idleKey)).height;
          final unmeasuredH = tester.getSize(find.byKey(unmeasuredKey)).height;
          final connectedH = tester.getSize(find.byKey(connectedKey)).height;
          final refreshingH = tester.getSize(find.byKey(refreshingKey)).height;

          expect(connectedH, equals(idleH));
          expect(unmeasuredH, equals(idleH));
          expect(refreshingH, equals(idleH));
        },
      );
    }
  });

  group('Issue 3 — Windows maximized close suppresses legacy GDI title bar', () {
    test('flutter_window.cpp guards WM_SETICON/WM_SETTEXT & NCUAH messages', () {
      final runnerSource =
          File('windows/runner/flutter_window.cpp').readAsStringSync();

      expect(runnerSource, contains('kWmNcuahDrawCaption = 0x00AE'));
      expect(runnerSource, contains('kWmNcuahDrawFrame = 0x00AF'));
      expect(runnerSource, contains('case WM_SETICON:'));
      expect(runnerSource, contains('case WM_SETTEXT:'));
      expect(runnerSource, contains('style & ~WS_VISIBLE'));

      final hideStart = runnerSource.indexOf('void FlutterWindow::HideWindowToTray()');
      expect(hideStart, greaterThan(-1));
      final hideEnd = runnerSource.indexOf('\n}\n', hideStart);
      final hideBody = runnerSource.substring(
        hideStart,
        hideEnd > hideStart ? hideEnd : hideStart + 500,
      );
      expect(hideBody, isNot(contains('EnsureWindowIconApplied')));
    });
  });
}
