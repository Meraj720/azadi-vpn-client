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
import 'package:azadi_vpn/platform/android/android_vpn_bridge.dart';
import 'package:azadi_vpn/platform/android/android_vpn_engine_adapter.dart';
import 'package:azadi_vpn/platform/audio/platform_audio_bridge.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAudioBridge extends PlatformAudioBridge {
  final List<AzadiSoundEffect> played = <AzadiSoundEffect>[];

  @override
  Future<bool> play(AzadiSoundEffect effect) async {
    played.add(effect);
    return true;
  }

  @override
  Future<void> dispose() async {}
}

class _NoopRemoteConfigController extends RemoteConfigController {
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

class _HandoffTestableAdapter
    implements VpnEngineAdapter, SmartReconnectCapableAdapter {
  final StreamController<VpnEngineStatusUpdate> _updates =
      StreamController<VpnEngineStatusUpdate>.broadcast();

  int connectCalls = 0;
  int disconnectCalls = 0;
  int cancelCalls = 0;
  int prepareGatewayRescanCalls = 0;
  bool nextConnectSucceeds = true;
  String nextTransportLabel = 'Aether MASQUE (HTTP/2)';

  @override
  bool get isConfigured => true;

  @override
  Stream<VpnEngineStatusUpdate> get statusUpdates => _updates.stream;

  void emit(VpnEngineStatusUpdate update) => _updates.add(update);

  @override
  Future<VpnConnectResult> connect({
    void Function(String transportLabel)? onProgress,
  }) async {
    connectCalls++;
    if (!nextConnectSucceeds) {
      throw const VpnOrchestrationAbortException(
        errorCode: VpnErrorCode.handshakeTimeout,
        reason: 'Simulated connect failure',
      );
    }
    return VpnConnectResult(
      transportLabel: nextTransportLabel,
      latencyMs: 74,
    );
  }

  @override
  Future<void> cancelConnect() async {
    cancelCalls++;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
  }

  @override
  Future<bool> checkTunnelHealth({required bool allowLongerTimeout}) async =>
      true;

  @override
  void prepareGatewayRescan() {
    prepareGatewayRescanCalls++;
  }

  Future<void> dispose() => _updates.close();
}

class _FakeAndroidStatusBridge extends AndroidVpnBridge {
  final StreamController<AndroidVpnStatusEvent> _events =
      StreamController<AndroidVpnStatusEvent>.broadcast();

  @override
  Stream<AndroidVpnStatusEvent> get statusEvents => _events.stream;

  void emit(AndroidVpnStatusEvent event) => _events.add(event);

  Future<void> dispose() => _events.close();
}

Future<ProviderContainer> _createContainer({
  required _HandoffTestableAdapter adapter,
  required _RecordingAudioBridge audio,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [
      settingsRepositoryProvider.overrideWithValue(SettingsRepository(prefs)),
      platformAudioBridgeProvider.overrideWithValue(audio),
      remoteConfigProvider.overrideWith(_NoopRemoteConfigController.new),
      vpnEngineAdapterProvider.overrideWithValue(adapter),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M7.8 — Android Wi-Fi <-> Mobile Data Network Handoff Recovery', () {
    test(
      'NETWORK_HANDOFF_FAILED while connecting (isReconnecting=true) triggers Smart Reconnect with prepareGatewayRescan and recovers to connected',
      () async {
        final adapter = _HandoffTestableAdapter();
        final audio = _RecordingAudioBridge();
        final container = await _createContainer(
          adapter: adapter,
          audio: audio,
        );
        addTearDown(() async {
          container.dispose();
          await adapter.dispose();
        });

        final controller = container.read(vpnControllerProvider.notifier);
        await controller.handlePrimaryTap();
        expect(container.read(vpnControllerProvider).isConnected, isTrue);
        expect(adapter.connectCalls, 1);

        // 1) Wi-Fi drops (break-before-make): native onLost emits connecting + isReconnecting=true.
        adapter.emit(
          const VpnEngineStatusUpdate(
            status: VpnConnectionStatus.connecting,
            activeTransport: 'Aether MASQUE (HTTP/2)',
            isReconnecting: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(vpnControllerProvider).isConnecting, isTrue);
        expect(container.read(vpnControllerProvider).isReconnecting, isTrue);

        // 2) Mobile Data comes up, resetNetwork + 204 probe fails (stale libaether.so socket)
        // -> native emits error with forceGatewayRescan=true (NETWORK_HANDOFF_FAILED).
        adapter.emit(
          const VpnEngineStatusUpdate(
            status: VpnConnectionStatus.error,
            errorCode: VpnErrorCode.handshakeTimeout,
            isReconnecting: true,
            forceGatewayRescan: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(adapter.prepareGatewayRescanCalls, 1);
        expect(adapter.disconnectCalls, 1);
        expect(adapter.connectCalls, 2);
        expect(container.read(vpnControllerProvider).isConnected, isTrue);
        expect(container.read(vpnControllerProvider).isReconnecting, isFalse);
      },
    );

    test(
      'Non-handoff error while reconnecting triggers Smart Reconnect without forced gateway rescan',
      () async {
        final adapter = _HandoffTestableAdapter();
        final audio = _RecordingAudioBridge();
        final container = await _createContainer(
          adapter: adapter,
          audio: audio,
        );
        addTearDown(() async {
          container.dispose();
          await adapter.dispose();
        });

        final controller = container.read(vpnControllerProvider.notifier);
        await controller.handlePrimaryTap();
        expect(container.read(vpnControllerProvider).isConnected, isTrue);

        adapter.emit(
          const VpnEngineStatusUpdate(
            status: VpnConnectionStatus.connecting,
            activeTransport: 'Aether MASQUE (HTTP/2)',
            isReconnecting: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        adapter.emit(
          const VpnEngineStatusUpdate(
            status: VpnConnectionStatus.error,
            errorCode: VpnErrorCode.coreEngineNotConnected,
            isReconnecting: false,
            forceGatewayRescan: false,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(adapter.prepareGatewayRescanCalls, 0);
        expect(adapter.disconnectCalls, 1);
        expect(adapter.connectCalls, 2);
        expect(container.read(vpnControllerProvider).isConnected, isTrue);
      },
    );

    test(
      'Successful native handoff recovery (connecting+reconnecting -> connected) restores session silently without reconnect loop',
      () async {
        final adapter = _HandoffTestableAdapter();
        final audio = _RecordingAudioBridge();
        final container = await _createContainer(
          adapter: adapter,
          audio: audio,
        );
        addTearDown(() async {
          container.dispose();
          await adapter.dispose();
        });

        final controller = container.read(vpnControllerProvider.notifier);
        await controller.handlePrimaryTap();
        final originalConnectedAt =
            container.read(vpnControllerProvider).connectedAt!;
        audio.played.clear();

        // Simulate Wi-Fi lost -> Mobile Data verified in-place (Global VLESS or self-healed Aether).
        adapter.emit(
          const VpnEngineStatusUpdate(
            status: VpnConnectionStatus.connecting,
            activeTransport: 'VLESS + Reality',
            isReconnecting: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(vpnControllerProvider).isConnecting, isTrue);

        adapter.emit(
          VpnEngineStatusUpdate(
            status: VpnConnectionStatus.connected,
            activeTransport: 'VLESS + Reality',
            latencyMs: 92,
            isReconnecting: false,
            connectedSinceEpochMs: originalConnectedAt.millisecondsSinceEpoch,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final recovered = container.read(vpnControllerProvider);
        expect(recovered.isConnected, isTrue);
        expect(recovered.isReconnecting, isFalse);
        expect(recovered.latencyMs, 92);
        expect(
          recovered.connectedAt?.millisecondsSinceEpoch,
          originalConnectedAt.millisecondsSinceEpoch,
        );
        expect(adapter.disconnectCalls, 0);
        expect(adapter.connectCalls, 1);
        // Silent handoff recovery must not replay the connect chime.
        expect(audio.played, isNot(contains(AzadiSoundEffect.connected)));
      },
    );

    test(
      'Offline / Airplane Mode stays cleanly in connecting (isReconnecting=true) with zero reconnect loop',
      () async {
        final adapter = _HandoffTestableAdapter();
        final audio = _RecordingAudioBridge();
        final container = await _createContainer(
          adapter: adapter,
          audio: audio,
        );
        addTearDown(() async {
          container.dispose();
          await adapter.dispose();
        });

        final controller = container.read(vpnControllerProvider.notifier);
        await controller.handlePrimaryTap();
        expect(adapter.connectCalls, 1);

        // Native onLost with no replacement network available.
        adapter.emit(
          const VpnEngineStatusUpdate(
            status: VpnConnectionStatus.connecting,
            activeTransport: 'Aether MASQUE (HTTP/2)',
            isReconnecting: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));

        final state = container.read(vpnControllerProvider);
        expect(state.isConnecting, isTrue);
        expect(state.isReconnecting, isTrue);
        expect(adapter.disconnectCalls, 0);
        expect(adapter.connectCalls, 1);
        expect(adapter.prepareGatewayRescanCalls, 0);
      },
    );

    test(
      'AndroidVpnEngineAdapter maps native NETWORK_HANDOFF_FAILED to forceGatewayRescan=true',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final settings = SettingsRepository(prefs).load();
        final fakeBridge = _FakeAndroidStatusBridge();
        addTearDown(fakeBridge.dispose);

        final adapter = AndroidVpnEngineAdapter(
          bridge: fakeBridge,
          readSettings: () => settings,
        );

        final received = <VpnEngineStatusUpdate>[];
        final sub = adapter.statusUpdates.listen(received.add);
        addTearDown(sub.cancel);

        fakeBridge.emit(
          const AndroidVpnStatusEvent(
            status: 'error',
            errorCode: 'NETWORK_HANDOFF_FAILED',
            isReconnecting: true,
            transportLabel: 'Aether MASQUE (HTTP/2)',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(received, hasLength(1));
        expect(received.single.status, VpnConnectionStatus.error);
        expect(received.single.errorCode, VpnErrorCode.handshakeTimeout);
        expect(received.single.isReconnecting, isTrue);
        expect(received.single.forceGatewayRescan, isTrue);
      },
    );

    test(
      'AzadiVpnService.kt enforces resilient handoff guardrails, WakeLock=0, and zero Play install permission',
      () {
        final kotlinSvc = File(
          'android/app/src/main/kotlin/me/azadivpn/app/vpn/AzadiVpnService.kt',
        ).readAsStringSync();

        expect(kotlinSvc, contains('networkLostPendingRecovery'));
        expect(kotlinSvc, contains('onLinkPropertiesChanged'));
        expect(kotlinSvc, contains('registerBestMatchingNetworkCallback'));
        expect(kotlinSvc, contains('setUnderlyingNetworks'));
        expect(kotlinSvc, contains('HANDOFF_DEBOUNCE_MS = 350L'));
        expect(kotlinSvc, contains('handoffSeq'));
        expect(kotlinSvc, contains('NETWORK_HANDOFF_FAILED'));
        expect(kotlinSvc, contains('triggerHeadlessHandoffReconnect'));
        // Red-line guardrail: WakeLock must remain strictly 0.
        expect(kotlinSvc.contains('WakeLock'), isFalse);

        final manifest =
            File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
        expect(manifest.contains('REQUEST_INSTALL_PACKAGES'), isFalse);
      },
    );
  });
}
