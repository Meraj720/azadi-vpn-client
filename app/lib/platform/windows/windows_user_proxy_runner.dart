import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/vpn/singbox_config_builder.dart';
import 'socks5_health_prober.dart';
import 'windows_system_proxy_manager.dart';

/// Launches and cleans up unprivileged Windows cores (`aether.exe`,
/// `psiphon-tunnel-core.exe`, `lyrebird.exe`, and `sing-box.exe` in
/// `System Proxy` or `Local Proxy` mixed-inbound mode) without requiring UAC.
class WindowsUserProxyRunner {
  WindowsUserProxyRunner({
    required this.proxyManager,
    this.onUnexpectedExit,
  });

  final WindowsSystemProxyManager proxyManager;
  final void Function(String errorCode)? onUnexpectedExit;

  Process? _upstreamProcess;
  Process? _singboxProcess;
  bool _stopping = false;
  int _sessionEpoch = 0;
  String _preferMasqueVariant = 'quic';
  bool _systemProxyApplied = false;

  static String? resolveCoresDirPath() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final adjacent =
        Directory('${exeDir.path}${Platform.pathSeparator}cores');
    if (adjacent.existsSync()) {
      return adjacent.path;
    }
    return null;
  }

  static ({String geoipPath, String geositePath}) resolveRulesPaths() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final candidates = <String>[
      '${exeDir.path}${Platform.pathSeparator}data${Platform.pathSeparator}rules',
      '${exeDir.path}${Platform.pathSeparator}cores${Platform.pathSeparator}rules',
    ];
    for (final dirPath in candidates) {
      final geoip = File('$dirPath${Platform.pathSeparator}geoip-ir.srs');
      final geosite = File('$dirPath${Platform.pathSeparator}geosite-ir.srs');
      if (geoip.existsSync() && geosite.existsSync()) {
        return (geoipPath: geoip.path, geositePath: geosite.path);
      }
    }
    return (geoipPath: '', geositePath: '');
  }

  static bool hasPsiphonBinary() {
    final coresDir = resolveCoresDirPath();
    if (coresDir == null) return false;
    return File(
      '$coresDir${Platform.pathSeparator}pt${Platform.pathSeparator}psiphon-tunnel-core.exe',
    ).existsSync();
  }

  Future<Directory> _runtimeDir() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory(
      '${supportDir.path}${Platform.pathSeparator}AzadiVPN${Platform.pathSeparator}runtime',
    );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<int?> startCandidate({
    required VpnCoreEngine engine,
    required SingBoxInboundMode inboundMode,
    required String singboxConfigJson,
    required int socksPort,
    required int mixedPort,
    required List<String> torBridges,
    required String psiphonPropagationChannelId,
    required String psiphonSponsorId,
    required int connectTimeoutMs,
    required int probeTimeoutMs,
    required bool Function() isCancelled,
    String? cleanWarpEndpoint,
  }) async {
    await stopAll();
    _stopping = false;
    final epoch = ++_sessionEpoch;

    final coresDir = resolveCoresDirPath();
    if (coresDir == null) {
      throw StateError('Windows cores/ directory was not found next to executable.');
    }
    final singboxExe =
        File('$coresDir${Platform.pathSeparator}sing-box.exe');
    if (!singboxExe.existsSync()) {
      throw StateError('Missing cores/sing-box.exe.');
    }

    final workDir = await _runtimeDir();
    int? verifiedLatencyMs;

    if (engine != VpnCoreEngine.emergencyNodes) {
      final hasMasqueIdentity = File(
        '${workDir.path}${Platform.pathSeparator}aether-masque-masque.toml',
      ).existsSync();
      final List<String> variants;
      if (engine == VpnCoreEngine.aetherMasque) {
        variants = switch (_preferMasqueVariant) {
          'h2' => const <String>['h2', 'h2_frag', 'quic'],
          'h2_frag' when hasMasqueIdentity =>
            const <String>['h2_frag', 'h2', 'quic'],
          'h2_frag' => const <String>['h2', 'h2_frag', 'quic'],
          _ => const <String>['quic', 'h2', 'h2_frag'],
        };
      } else {
        variants = const <String>['default'];
      }

      for (final variant in variants) {
        if (isCancelled()) {
          await stopAll();
          return null;
        }
        final launch = await _prepareUpstreamCommand(
          engine: engine,
          coresDir: coresDir,
          workDir: workDir,
          socksPort: socksPort,
          torBridges: torBridges,
          psiphonPropagationChannelId: psiphonPropagationChannelId,
          psiphonSponsorId: psiphonSponsorId,
          masqueVariant: variant,
          cleanWarpEndpoint: cleanWarpEndpoint,
        );
        if (launch == null) {
          continue;
        }

        final variantWaitMs = switch (variant) {
          'quic' => 11000,
          'h2' => 24000,
          'h2_frag' => 26000,
          _ => connectTimeoutMs.clamp(3000, 60000),
        };

        final proc = await Process.start(
          launch.exePath,
          launch.args,
          workingDirectory: workDir.path,
          environment: launch.env,
          runInShell: false,
        );
        _upstreamProcess = proc;
        _drainStreamsZeroLogs(proc);

        var upstreamExited = false;
        unawaited(
          proc.exitCode.then((_) {
            upstreamExited = true;
            if (epoch == _sessionEpoch &&
                !_stopping &&
                _singboxProcess != null) {
              unawaited(_handleChildDied(epoch));
            }
          }),
        );

        verifiedLatencyMs = await Socks5HealthProber.waitForSocks5Ready(
          socksPort: socksPort,
          timeoutMs: variantWaitMs,
          perAttemptTimeoutMs: probeTimeoutMs.clamp(4500, 6500),
          isProcessAlive: () => !upstreamExited,
          isCancelled: isCancelled,
        );
        if (verifiedLatencyMs != null && !isCancelled()) {
          if (engine == VpnCoreEngine.aetherMasque) {
            _preferMasqueVariant = variant;
          }
          break;
        }
        verifiedLatencyMs = null;
        await stopAll();
        _stopping = false;
      }

      if (verifiedLatencyMs == null || isCancelled()) {
        await stopAll();
        return null;
      }
    }

    final cfgFile =
        File('${workDir.path}${Platform.pathSeparator}sing-box-proxy.json');
    await cfgFile.writeAsString(singboxConfigJson, flush: true);

    if (inboundMode == SingBoxInboundMode.systemProxy) {
      await proxyManager.captureBackupIfNeeded();
      _systemProxyApplied = true;
    }

    final sbProc = await Process.start(
      singboxExe.path,
      <String>['run', '-c', cfgFile.path, '-D', workDir.path],
      workingDirectory: coresDir,
      runInShell: false,
    );
    _singboxProcess = sbProc;
    _drainStreamsZeroLogs(sbProc);

    var sbExited = false;
    unawaited(
      sbProc.exitCode.then((_) {
        sbExited = true;
        if (epoch == _sessionEpoch && !_stopping) {
          unawaited(_handleChildDied(epoch));
        }
      }),
    );

    final mixedReady = await Socks5HealthProber.waitForTcpPort(
      port: mixedPort,
      hostTimeoutMs: 5000,
      isProcessAlive: () => !sbExited,
      isCancelled: isCancelled,
    );
    if (!mixedReady || isCancelled()) {
      await stopAll();
      return null;
    }

    if (inboundMode == SingBoxInboundMode.systemProxy) {
      // Ensure browsers pick up 127.0.0.1:<mixedPort> immediately.
      await proxyManager.applySystemProxy(port: mixedPort);
    }

    // Verify end-to-end sing-box mixed inbound -> upstream tunnel HTTPS 204.
    final e2eLatency = await Socks5HealthProber.waitForSocks5Ready(
      socksPort: mixedPort,
      timeoutMs: engine == VpnCoreEngine.emergencyNodes ? probeTimeoutMs : 10000,
      perAttemptTimeoutMs: 6000,
      isProcessAlive: () => !sbExited,
      isCancelled: isCancelled,
    );
    if (e2eLatency == null || isCancelled()) {
      await stopAll();
      return null;
    }
    verifiedLatencyMs ??= e2eLatency;

    return verifiedLatencyMs;
  }

  Future<void> _handleChildDied(int epoch) async {
    if (epoch != _sessionEpoch) return;
    await stopAll();
    onUnexpectedExit?.call('HANDSHAKE_TIMEOUT');
  }

  Future<void> stopAll() async {
    _stopping = true;
    ++_sessionEpoch;
    final sb = _singboxProcess;
    _singboxProcess = null;
    final up = _upstreamProcess;
    _upstreamProcess = null;
    await _terminateProcessGracefully(sb);
    await _terminateProcessGracefully(up);

    if (_systemProxyApplied) {
      _systemProxyApplied = false;
      await proxyManager.restoreBackupIfPresent();
    } else {
      proxyManager.notifySystemProxyChanged();
    }
  }

  Future<void> _terminateProcessGracefully(Process? proc) async {
    if (proc == null) return;
    try {
      proc.kill(ProcessSignal.sigterm);
      await proc.exitCode.timeout(const Duration(milliseconds: 900));
    } on Object {
      try {
        proc.kill(ProcessSignal.sigkill);
      } on Object {
        // Process already terminated.
      }
    }
  }

  Future<({String exePath, List<String> args, Map<String, String> env})?>
      _prepareUpstreamCommand({
    required VpnCoreEngine engine,
    required String coresDir,
    required Directory workDir,
    required int socksPort,
    required List<String> torBridges,
    required String psiphonPropagationChannelId,
    required String psiphonSponsorId,
    String masqueVariant = 'quic',
    String? cleanWarpEndpoint,
  }) async {
    final aetherExe = '$coresDir${Platform.pathSeparator}aether.exe';
    final ptDir = '$coresDir${Platform.pathSeparator}pt';
    final lyrebirdExe = '$ptDir${Platform.pathSeparator}lyrebird.exe';
    final psiphonExe = '$ptDir${Platform.pathSeparator}psiphon-tunnel-core.exe';
    final safeCleanEp = (cleanWarpEndpoint != null &&
            cleanWarpEndpoint.trim().isNotEmpty &&
            !RegExp(r'\s').hasMatch(cleanWarpEndpoint))
        ? cleanWarpEndpoint.trim()
        : null;

    switch (engine) {
      case VpnCoreEngine.aetherMasque:
        if (!File(aetherExe).existsSync()) return null;
        final useH2 = masqueVariant != 'quic';
        final useFragment = masqueVariant == 'h2_frag';
        return (
          exePath: aetherExe,
          args: <String>[
            '--masque',
            if (useH2) ...<String>[
              '--h2',
              if (useFragment) '--fragment',
            ],
            if (safeCleanEp != null) ...<String>[
              useH2 ? '--h2-peer' : '--peer',
              safeCleanEp,
            ],
            '-4',
            '--turbo',
            '--noize',
            useH2 ? 'gfw' : 'firewall',
            '--startup-secs',
            useH2 ? '17' : '9',
            '--bind',
            '127.0.0.1:$socksPort',
            '--config',
            '${workDir.path}${Platform.pathSeparator}aether-masque.toml',
            useFragment ? '--no-quick-reconnect' : '--quick-reconnect',
            '--validate-secs',
            useH2 ? '8' : '7',
          ],
          env: const <String, String>{},
        );

      case VpnCoreEngine.aetherWireGuard:
        if (!File(aetherExe).existsSync()) return null;
        return (
          exePath: aetherExe,
          args: <String>[
            '--wg',
            if (safeCleanEp != null) ...<String>['--peer', safeCleanEp],
            '-4',
            '--turbo',
            '--noize',
            'balanced',
            '--bind',
            '127.0.0.1:$socksPort',
            '--config',
            '${workDir.path}${Platform.pathSeparator}aether-wg.toml',
            '--quick-reconnect',
            '--validate-secs',
            '8',
          ],
          env: const <String, String>{},
        );

      case VpnCoreEngine.tor:
        if (!File(aetherExe).existsSync() || !File(lyrebirdExe).existsSync()) {
          return null;
        }
        final torDir =
            Directory('${workDir.path}${Platform.pathSeparator}tor-state')
              ..createSync(recursive: true);
        final bridgeFile =
            File('${workDir.path}${Platform.pathSeparator}tor-bridges.txt');
        await bridgeFile.writeAsString(torBridges.join('\n'), flush: true);
        final ptSpec = <String>[
          'obfs4=$lyrebirdExe',
          'snowflake=$lyrebirdExe',
          'webtunnel=$lyrebirdExe',
          'meek_lite=$lyrebirdExe',
        ].join(';');
        return (
          exePath: aetherExe,
          args: <String>[
            '--tor-only',
            '--bind',
            '127.0.0.1:$socksPort',
            '--tor-dir',
            torDir.path,
            '--tor-bridge-file',
            bridgeFile.path,
          ],
          env: <String, String>{
            'AETHER_TOR_PT': ptSpec,
            'AETHER_TOR_PT_DIR': ptDir,
            'AETHER_TOR_BRIDGES': 'auto',
            'AETHER_TOR_STALL_SECS': '18',
            'AETHER_TOR_DIRECT_SECS': '30',
          },
        );

      case VpnCoreEngine.psiphon:
        if (!File(psiphonExe).existsSync() ||
            psiphonPropagationChannelId.isEmpty ||
            psiphonSponsorId.isEmpty) {
          return null;
        }
        final psiphonDir =
            Directory('${workDir.path}${Platform.pathSeparator}psiphon-state')
              ..createSync(recursive: true);
        final cfgFile =
            File('${workDir.path}${Platform.pathSeparator}psiphon-config.json');
        final encodedUrl = base64Encode(
          utf8.encode(
            'https://s3.amazonaws.com//psiphon/web/mjr4-p23r-puwl/server_list_compressed',
          ),
        );
        final payload = const JsonEncoder.withIndent('  ').convert(
          <String, Object?>{
            'PropagationChannelId': psiphonPropagationChannelId,
            'SponsorId': psiphonSponsorId,
            'ClientPlatform': 'Windows_azadi',
            'ClientVersion': '1',
            'DataRootDirectory': psiphonDir.path,
            'LocalSocksProxyPort': socksPort,
            'DisableLocalHTTPProxy': true,
            'EmitDiagnosticNotices': false,
            'EmitBytesTransferred': false,
            'RemoteServerListURLs': <Map<String, Object?>>[
              <String, Object?>{'URL': encodedUrl},
            ],
          },
        );
        await cfgFile.writeAsString(payload, flush: true);
        return (
          exePath: psiphonExe,
          args: <String>[
            '-config',
            cfgFile.path,
            '-dataRootDirectory',
            psiphonDir.path,
          ],
          env: const <String, String>{},
        );

      case VpnCoreEngine.emergencyNodes:
        return null;
    }
  }

  void _drainStreamsZeroLogs(Process proc) {
    // Discard core stdout/stderr in-place per strict zero-logs policy.
    proc.stdout.drain<void>().catchError((Object _) {});
    proc.stderr.drain<void>().catchError((Object _) {});
  }
}
