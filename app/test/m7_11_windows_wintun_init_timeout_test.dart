import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Windows AzadiVpnService — Wintun Init Timeout & Diagnostics', () {
    test(
        'core_runner.cpp gives Wintun 15000ms per attempt while preserving 150ms fast-crash exit and Zero-Logs elapsed diagnostics',
        () {
      final coreRunner =
          File('windows/service/core_runner.cpp').readAsStringSync();

      // Ensure 15000ms Wintun startup budget is used instead of 5000ms.
      expect(coreRunner, contains('constexpr int kWintunReadyTimeoutMs = 15000;'));
      expect(
        coreRunner,
        contains(
          'WaitForClashApiReady(clash_api_port, kWintunReadyTimeoutMs,',
        ),
      );
      expect(
        coreRunner,
        isNot(contains('WaitForClashApiReady(clash_api_port, 5000,')),
      );

      // Fast-fail crash & shutdown check inside WaitForClashApiReady every 150ms.
      expect(
        coreRunner,
        contains('if (shutting_down_.load() || !IsProcessRunning(proc))'),
      );
      expect(coreRunner, contains('::Sleep(150);'));

      // Zero-Logs elapsed duration + timeout budget in FormatFailureDiagnostic.
      expect(coreRunner, contains('int64_t elapsed_ms = -1'));
      expect(coreRunner, contains('out += " | elapsed=" + std::to_string(elapsed_ms) + "ms";'));
    });

    test(
        'Dart Windows pipe client and adapter do not impose a shorter timeout around activate_tun',
        () {
      final pipeClient = File(
        'lib/platform/windows/windows_service_pipe_client.dart',
      ).readAsStringSync();
      final adapter = File(
        'lib/platform/windows/windows_vpn_engine_adapter.dart',
      ).readAsStringSync();

      // sendCommand awaits blocking Isolate.run ReadFile with no short .timeout().
      expect(pipeClient, contains('_transactPipeSync'));
      expect(pipeClient, isNot(contains('.timeout(')));

      // invokeActivateTun does not wrap sendCommand in a short timeout.
      final activateIdx = adapter.indexOf("invokeActivateTun('auto')");
      expect(activateIdx, greaterThan(0));
      final activateSlice = adapter.substring(activateIdx, activateIdx + 120);
      expect(activateSlice, isNot(contains('.timeout(')));
    });
  });
}
