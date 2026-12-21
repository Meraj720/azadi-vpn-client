import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../config/settings/app_settings.dart';
import '../../core/constants/endpoint_constants.dart';
import '../../core/remote_config/remote_config_models.dart';
import '../../core/vpn/aether_launch_config.dart';
import '../../core/vpn/aether_quick_reconnect_manager.dart';
import '../../core/vpn/geo_rules_updater_service.dart';
import '../../core/vpn/singbox_config_builder.dart';
import '../../core/vpn/vpn_state.dart';
import 'socks5_health_prober.dart';
import 'windows_process_and_port_helper.dart';
import 'windows_system_proxy_manager.dart';

/// Launches and cleans up unprivileged Windows cores (`aether.exe` and
/// `sing-box.exe` in `System Proxy` or `Local Proxy` mixed-inbound mode)
/// without requiring UAC.
class WindowsUserProxyRunner {
  WindowsUserProxyRunner({
    required this.proxyManager,
    this.onUnexpectedExit,
    this.onDiagnosticLog,
  });

  final WindowsSystemProxyManager proxyManager;
  final void Function(String errorCode)? onUnexpectedExit;
  final void Function(String message)? onDiagnosticLog;

  Process? _upstreamProcess;
  Process? _singboxProcess;
  bool _stopping = false;
  int _sessionEpoch = 0;
  String _preferMasqueVariant = 'quic';
  bool _systemProxyApplied = false;
  int? _activeMixedPort;

  static String? resolveCoresDirPath() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final adjacent =
        Directory('${exeDir.path}${Platform.pathSeparator}cores');
    if (adjacent.existsSync()) {
      return adjacent.path;
    }
    return null;
  }

  bool get hasLiveProcesses => _singboxProcess != null || _upstreamProcess != null;
  bool get hasActiveState =>
      _singboxProcess != null ||
      _upstreamProcess != null ||
      _systemProxyApplied ||
      _activeMixedPort != null;

  static Future<({String rulesDir, String geoipPath, String geositePath})>
      resolveRulesPaths() => GeoRulesUpdaterService.resolveWindowsRules();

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

  Future<bool> hasQuickReconnectCache() async {
    try {
      final dir = await _runtimeDir();
      return await AetherQuickReconnectManager.hasLastConnCacheInDir(dir);
    } on Object {
      return false;
    }
  }

  Future<int> invalidateQuickReconnectCache() async {
    try {
      final dir = await _runtimeDir();
      return await AetherQuickReconnectManager.deleteLastConnCacheInDir(dir);
    } on Object {
      return 0;
    }
  }

  Future<
      ({
        int latencyMs,
        int mixedPort,
        int clashApiPort,
        String? activeVariant,
      })?> startCandidate({
    required VpnCoreEngine engine,
    required SingBoxInboundMode inboundMode,
    required String singboxConfigJson,
    required int socksPort,
    required int mixedPort,
    required AppSettings settings,
    WarpProfileConfig warpProfile = const WarpProfileConfig(),
    String? preferredMasqueVariant,
    required int connectTimeoutMs,
    required int probeTimeoutMs,
    required bool Function() isCancelled,
    void Function(String variant)? onMasqueVariantSucceeded,
    void Function(WarpConnectionStage stage)? onWarpStage,
    String? cleanWarpEndpoint,
    bool forceGatewayRescan = false,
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

    // Ensure no orphaned child processes from a prior crash still lock ports
    // without blocking the Flutter UI thread.
    await WindowsProcessAndPortHelper.terminateOrphanedCoresInDirAsync(coresDir);

    final workDir = await _runtimeDir();
    int? verifiedLatencyMs;
    String? succeededVariant;
    var activeSocksPort = socksPort;
    _preferMasqueVariant = preferredMasqueVariant ??
        AetherLaunchBuilder.resolvePreferredMasqueVariant(
          warpProfile: warpProfile,
          networkPreferredVariant: settings.lastSuccessfulMasqueVariant,
          forceGatewayRescan: forceGatewayRescan,
        );

    final isDirectSingBox = engine == VpnCoreEngine.emergencyNodes ||
        engine == VpnCoreEngine.globalReality;

    if (!isDirectSingBox) {
      final effProto = AetherLaunchBuilder.resolveSafeProtocol(
        engine: engine,
        settings: settings,
      );
      final autoMasque = engine == VpnCoreEngine.aetherMasque &&
          (effProto == AetherProtocol.masqueAuto ||
              effProto == AetherProtocol.mim);
      final hasMasqueIdentity = File(
        '${workDir.path}${Platform.pathSeparator}aether-masque.toml',
      ).existsSync();
      final hasLastConn =
          await AetherQuickReconnectManager.hasLastConnCacheInDir(workDir);

      final variants = AetherLaunchBuilder.resolveMasqueVariants(
        engine: engine,
        protocol: effProto,
        warpProfile: warpProfile,
        preferredVariant: _preferMasqueVariant,
        hasMasqueIdentity: hasMasqueIdentity,
      );

      for (final variant in variants) {
        if (isCancelled()) {
          await stopAll();
          return null;
        }
        final isWarmQuickAttempt = warpProfile.quickReconnect &&
            !forceGatewayRescan &&
            hasLastConn &&
            variant != 'h2_frag';
        onWarpStage?.call(
          isWarmQuickAttempt
              ? WarpConnectionStage.quickReconnecting
              : WarpConnectionStage.scanningEndpoints,
        );

        activeSocksPort =
            await WindowsProcessAndPortHelper.findAvailableLoopbackPort(
          socksPort,
        );
        final launch = _prepareUpstreamCommand(
          engine: engine,
          coresDir: coresDir,
          workDir: workDir,
          socksPort: activeSocksPort,
          settings: settings,
          warpProfile: warpProfile,
          masqueVariant: variant,
          cleanWarpEndpoint: cleanWarpEndpoint,
          forceGatewayRescan: forceGatewayRescan,
          hasWarmCache: hasLastConn,
        );
        if (launch == null) {
          continue;
        }

        final variantWaitMs = AetherLaunchBuilder.resolveVariantWaitBudgetMs(
          protocol: effProto,
          variant: variant,
          warpProfile: warpProfile,
          isWarmQuickAttempt: isWarmQuickAttempt,
          connectTimeoutMs: connectTimeoutMs,
        );

        final proc = await Process.start(
          launch.exePath,
          launch.args,
          workingDirectory: workDir.path,
          environment: launch.env,
          runInShell: false,
        );
        _upstreamProcess = proc;
        final stderrTail = <String>[];
        final socksListeningCompleter = Completer<void>();
        _captureStderrTailZeroDisk(
          proc,
          stderrTail,
          onSocksListening: () {
            if (!socksListeningCompleter.isCompleted) {
              socksListeningCompleter.complete();
            }
          },
        );

        var upstreamExited = false;
        int? upstreamExitCode;
        unawaited(
          proc.exitCode.then((code) {
            upstreamExited = true;
            upstreamExitCode = code;
            if (!socksListeningCompleter.isCompleted) {
              socksListeningCompleter.complete();
            }
            if (epoch == _sessionEpoch &&
                !_stopping &&
                _singboxProcess != null) {
              unawaited(_handleChildDied(epoch));
            }
          }),
        );

        // Wait up to variantWaitMs for Aether's own internal scan + validation
        // (`[+] socks5 server listening`) before giving HealthProber its own
        // fresh verification budget (so scan duration never starves the 204 probe).
        final scanDeadline =
            DateTime.now().add(Duration(milliseconds: variantWaitMs));
        while (!socksListeningCompleter.isCompleted &&
            !upstreamExited &&
            !isCancelled() &&
            DateTime.now().isBefore(scanDeadline)) {
          await Future.any<void>(<Future<void>>[
            socksListeningCompleter.future,
            Future<void>.delayed(const Duration(milliseconds: 250)),
          ]);
        }

        final isFastFailoverQuic = variant == 'quic' &&
            effProto == AetherProtocol.masqueAuto &&
            warpProfile.enableH2Fallback;
        final socksPortReady = socksListeningCompleter.isCompleted ||
            (!upstreamExited &&
                await Socks5HealthProber.waitForTcpPort(
                  port: activeSocksPort,
                  hostTimeoutMs: 250,
                  isProcessAlive: () => !upstreamExited,
                  isCancelled: isCancelled,
                ));
        if (socksPortReady && !upstreamExited && !isCancelled()) {
          final probeVerifyBudgetMs = isFastFailoverQuic
              ? 4500
              : (isWarmQuickAttempt && connectTimeoutMs <= 20000
                  ? connectTimeoutMs.clamp(4500, 10000)
                  : 10000);
          verifiedLatencyMs = await Socks5HealthProber.waitForSocks5Ready(
            socksPort: activeSocksPort,
            timeoutMs: probeVerifyBudgetMs,
            perAttemptTimeoutMs: isFastFailoverQuic
                ? 3500
                : probeTimeoutMs.clamp(7000, 9000),
            isProcessAlive: () => !upstreamExited,
            isCancelled: isCancelled,
          );
        }
        if (verifiedLatencyMs != null && !isCancelled()) {
          succeededVariant = variant;
          if (autoMasque) {
            final normalizedHint = variant == 'mim_h2' ? 'h2' : variant;
            _preferMasqueVariant = normalizedHint;
            onMasqueVariantSucceeded?.call(normalizedHint);
          }
          break;
        }
        verifiedLatencyMs = null;
        if (!isCancelled()) {
          final summary = _summarizeSafeCmd(launch.exePath, launch.args);
          final exitLabel = upstreamExited ? '${upstreamExitCode ?? -1}' : 'timeout(${variantWaitMs}ms)';
          final probeErr = Socks5HealthProber.lastFailureDiagnostic;
          final probePart = (probeErr != null && probeErr.isNotEmpty) ? ' | probe=$probeErr' : '';
          final lastErr = stderrTail.isNotEmpty ? stderrTail.last : 'no stderr output';
          onDiagnosticLog?.call(
            '${engine.displayName} [$variant] failed | cmd=[$summary] | exitCode=$exitLabel$probePart | stderr=$lastErr',
          );
        }
        await stopAll();
        _stopping = false;
      }

      if (verifiedLatencyMs == null || isCancelled()) {
        await stopAll();
        return null;
      }
    }

    final usedPorts = <int>{
      if (!isDirectSingBox) activeSocksPort,
    };
    final activeMixedPort =
        await WindowsProcessAndPortHelper.findAvailableLoopbackPort(
      mixedPort,
      exclude: usedPorts,
    );
    usedPorts.add(activeMixedPort);
    final activeClashPort =
        await WindowsProcessAndPortHelper.findAvailableLoopbackPort(
      EndpointConstants.clashApiPort,
      exclude: usedPorts,
    );
    _activeMixedPort = activeMixedPort;

    final patchedConfigJson = _patchSingBoxProxyConfig(
      singboxConfigJson: singboxConfigJson,
      socksPort: isDirectSingBox ? null : activeSocksPort,
      mixedPort: activeMixedPort,
      clashApiPort: activeClashPort,
    );

    final cfgFile =
        File('${workDir.path}${Platform.pathSeparator}sing-box-proxy.json');
    await cfgFile.writeAsString(patchedConfigJson, flush: true);

    final sbProc = await Process.start(
      singboxExe.path,
      <String>['run', '-c', cfgFile.path, '-D', workDir.path],
      workingDirectory: coresDir,
      runInShell: false,
    );
    _singboxProcess = sbProc;
    final sbStderrTail = <String>[];
    _captureStderrTailZeroDisk(sbProc, sbStderrTail);

    var sbExited = false;
    int? sbExitCode;
    unawaited(
      sbProc.exitCode.then((code) {
        sbExited = true;
        sbExitCode = code;
        if (epoch == _sessionEpoch && !_stopping) {
          unawaited(_handleChildDied(epoch));
        }
      }),
    );

    final mixedReady = await Socks5HealthProber.waitForTcpPort(
      port: activeMixedPort,
      hostTimeoutMs: 5000,
      isProcessAlive: () => !sbExited,
      isCancelled: isCancelled,
    );
    if (!mixedReady || isCancelled()) {
      if (!isCancelled()) {
        final exitLabel = sbExited ? '${sbExitCode ?? -1}' : 'timeout(5000ms)';
        final lastErr = sbStderrTail.isNotEmpty ? sbStderrTail.last : 'no stderr output';
        onDiagnosticLog?.call(
          'sing-box mixed inbound failed | cmd=[sing-box.exe run] | exitCode=$exitLabel | stderr=$lastErr',
        );
      }
      await stopAll();
      return null;
    }

    // Tunnel-Ready Gate: strictly verify end-to-end sing-box mixed inbound ->
    // upstream tunnel HTTPS 204 BEFORE touching Windows WinINET System Proxy.
    final e2eLatency = await Socks5HealthProber.waitForSocks5Ready(
      socksPort: activeMixedPort,
      timeoutMs: isDirectSingBox ? probeTimeoutMs : 10000,
      perAttemptTimeoutMs: 6000,
      isProcessAlive: () => !sbExited,
      isCancelled: isCancelled,
    );
    if (e2eLatency == null || isCancelled()) {
      if (!isCancelled()) {
        final exitLabel = sbExited ? '${sbExitCode ?? -1}' : 'probe-timeout';
        final probeErr = Socks5HealthProber.lastFailureDiagnostic;
        final probePart = (probeErr != null && probeErr.isNotEmpty) ? ' | probe=$probeErr' : '';
        final lastErr = sbStderrTail.isNotEmpty ? sbStderrTail.last : 'no stderr output';
        onDiagnosticLog?.call(
          'sing-box mixed end-to-end 204 gate failed | cmd=[sing-box.exe run] | exitCode=$exitLabel$probePart | stderr=$lastErr',
        );
      }
      await stopAll();
      return null;
    }

    if (inboundMode == SingBoxInboundMode.systemProxy) {
      await proxyManager.captureBackupIfNeeded();
      _systemProxyApplied = true;
      await proxyManager.applySystemProxy(port: activeMixedPort);
      unawaited(
        Process.run('ipconfig', const <String>['/flushdns'], runInShell: false)
            .catchError((Object _) => ProcessResult(0, 0, '', '')),
      );
    }

    verifiedLatencyMs ??= e2eLatency;
    return (
      latencyMs: verifiedLatencyMs,
      mixedPort: activeMixedPort,
      clashApiPort: activeClashPort,
      activeVariant: succeededVariant,
    );
  }

  String _patchSingBoxProxyConfig({
    required String singboxConfigJson,
    required int? socksPort,
    required int mixedPort,
    required int clashApiPort,
  }) {
    final decoded = jsonDecode(singboxConfigJson) as Map<String, Object?>;
    final inbounds = decoded['inbounds'] as List<Object?>?;
    if (inbounds != null && inbounds.isNotEmpty) {
      final firstIn = inbounds.first;
      if (firstIn is Map<String, Object?>) {
        firstIn['listen_port'] = mixedPort;
        // WindowsSystemProxyManager is the sole atomic authority for WinINET so
        // sing-box never hijacks system proxy prior to Tunnel-Ready Gate pass.
        firstIn['set_system_proxy'] = false;
      }
    }
    if (socksPort != null) {
      final outbounds = decoded['outbounds'] as List<Object?>?;
      if (outbounds != null) {
        for (final ob in outbounds) {
          if (ob is Map<String, Object?> &&
              ob['tag'] == 'proxy' &&
              ob['type'] == 'socks') {
            ob['server_port'] = socksPort;
          }
        }
      }
    }
    final experimental = decoded['experimental'];
    if (experimental is Map<String, Object?>) {
      final clashApi = experimental['clash_api'];
      if (clashApi is Map<String, Object?>) {
        clashApi['external_controller'] = '127.0.0.1:$clashApiPort';
      }
    }
    return const JsonEncoder.withIndent('  ').convert(decoded);
  }

  Future<void> _handleChildDied(int epoch) async {
    if (epoch != _sessionEpoch) return;
    await stopAll();
    onUnexpectedExit?.call('HANDSHAKE_TIMEOUT');
  }

  Future<void> stopAll({bool sweepOrphans = true}) async {
    _stopping = true;
    ++_sessionEpoch;
    final mixedPort = _activeMixedPort;
    _activeMixedPort = null;
    final sb = _singboxProcess;
    _singboxProcess = null;
    final up = _upstreamProcess;
    _upstreamProcess = null;
    final hadProcesses = sb != null || up != null;
    final hadProxy = _systemProxyApplied || mixedPort != null;
    _systemProxyApplied = false;

    if (hadProcesses) {
      await Future.wait<void>(<Future<void>>[
        _terminateProcessGracefully(sb),
        _terminateProcessGracefully(up),
      ]);
    }

    if (sweepOrphans || hadProcesses) {
      final coresDir = resolveCoresDirPath();
      if (coresDir != null) {
        await WindowsProcessAndPortHelper.terminateOrphanedCoresInDirAsync(
          coresDir,
        );
      }
    }

    if (hadProxy) {
      await proxyManager.clearStaleAzadiProxyIfMatching(
        port: mixedPort ?? EndpointConstants.windowsMixedProxyPort,
      );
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

  ({String exePath, List<String> args, Map<String, String> env})?
      _prepareUpstreamCommand({
    required VpnCoreEngine engine,
    required String coresDir,
    required Directory workDir,
    required int socksPort,
    required AppSettings settings,
    required WarpProfileConfig warpProfile,
    String masqueVariant = 'quic',
    String? cleanWarpEndpoint,
    bool forceGatewayRescan = false,
    bool hasWarmCache = false,
  }) {
    if (engine == VpnCoreEngine.emergencyNodes ||
        engine == VpnCoreEngine.globalReality) {
      return null;
    }

    final aetherExe = '$coresDir${Platform.pathSeparator}aether.exe';
    if (!File(aetherExe).existsSync()) return null;

    final effProto = AetherLaunchBuilder.resolveSafeProtocol(
      engine: engine,
      settings: settings,
      masqueVariant: masqueVariant,
    );
    final cfgTag = (effProto == AetherProtocol.masqueAuto ||
            effProto == AetherProtocol.masqueH3 ||
            effProto == AetherProtocol.masqueH2)
        ? 'masque'
        : effProto.storageKey;
    final configPath =
        '${workDir.path}${Platform.pathSeparator}aether-$cfgTag.toml';

    final args = AetherLaunchBuilder.buildArgs(
      engine: engine,
      settings: settings,
      warpProfile: warpProfile,
      socksPort: socksPort,
      configFilePath: configPath,
      masqueVariant: masqueVariant,
      cleanWarpEndpoint: cleanWarpEndpoint,
      forceFullScan: forceGatewayRescan,
      hasWarmCache: hasWarmCache,
      isAndroid: false,
    );

    return (
      exePath: aetherExe,
      args: args,
      env: const <String, String>{},
    );
  }

  String _summarizeSafeCmd(String exePath, List<String> args) {
    final exeName = exePath.split(Platform.pathSeparator).last;
    final out = <String>[exeName];
    for (var i = 0; i < args.length; i++) {
      final token = args[i];
      if (i > 0 && args[i - 1] == '--config') {
        out.add(token.split(Platform.pathSeparator).last);
      } else if (i > 0 && args[i - 1] == '--upstream') {
        out.add('<upstream>');
      } else {
        out.add(token);
      }
    }
    return out.join(' ');
  }

  void _captureStderrTailZeroDisk(
    Process proc,
    List<String> tailBuffer, {
    void Function()? onSocksListening,
  }) {
    // Discard stdout and keep only an ephemeral 8-line in-memory tail of
    // stderr so failures expose exact exit diagnostics without logging to disk.
    proc.stdout.drain<void>().catchError((Object _) {});
    proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
      (line) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) return;
        if (onSocksListening != null &&
            trimmed.contains('socks5 server listening')) {
          onSocksListening();
        }
        tailBuffer.add(trimmed.length > 220 ? trimmed.substring(trimmed.length - 220) : trimmed);
        if (tailBuffer.length > 8) {
          tailBuffer.removeAt(0);
        }
      },
      onError: (Object _) {},
      cancelOnError: true,
    );
  }
}
