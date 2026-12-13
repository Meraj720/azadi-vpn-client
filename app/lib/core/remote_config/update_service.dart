import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:in_app_update/in_app_update.dart';

import '../../platform/android/android_vpn_engine_adapter.dart';
import 'announcement_service.dart';
import 'remote_config_models.dart';
import 'remote_config_service.dart';

enum UpdateGateLevel {
  upToDate,
  optional,
  forced,
}

class AppUpdateEvaluation {
  const AppUpdateEvaluation({
    required this.level,
    required this.currentVersion,
    required this.platformInfo,
    required this.isAndroidPlayFlavor,
  });

  final UpdateGateLevel level;
  final String currentVersion;
  final RemotePlatformVersionInfo platformInfo;
  final bool isAndroidPlayFlavor;

  bool get isUpdateBlocked => level == UpdateGateLevel.forced;
}

class WindowsUpdateExecutionResult {
  const WindowsUpdateExecutionResult({
    required this.ok,
    this.errorReason,
  });

  final bool ok;
  final String? errorReason;
}

typedef WindowsInstallerLauncher = Future<bool> Function(File verifiedInstaller);
typedef WindowsAuthenticodeVerifier = Future<bool> Function(File installer);

/// Checks version constraints (`min_required_version`, `latest_version`) and
/// executes Google Play compliance updates (`IS_PLAY_FLAVOR == true` only) vs
/// SHA-256 + Authenticode-verified Windows installers.
class UpdateService {
  UpdateService({
    http.Client? httpClient,
    WindowsInstallerLauncher? installerLauncher,
    WindowsAuthenticodeVerifier? authenticodeVerifier,
  })  : _injectedClient = httpClient,
        _installerLauncher = installerLauncher ?? _defaultLaunchInstaller,
        _authenticodeVerifier =
            authenticodeVerifier ?? _defaultVerifyAuthenticode;

  final http.Client? _injectedClient;
  final WindowsInstallerLauncher _installerLauncher;
  final WindowsAuthenticodeVerifier _authenticodeVerifier;

  AppUpdateEvaluation evaluate({
    required RemoteConfigPayload config,
    required String currentVersion,
    required String platformKey,
    required bool isAndroidPlayFlavor,
  }) {
    final info = platformKey == 'android'
        ? config.appVersion.android
        : config.appVersion.windows;

    if (compareSemanticVersions(currentVersion, info.minRequiredVersion) < 0) {
      return AppUpdateEvaluation(
        level: UpdateGateLevel.forced,
        currentVersion: currentVersion,
        platformInfo: info,
        isAndroidPlayFlavor: isAndroidPlayFlavor,
      );
    }

    if (compareSemanticVersions(currentVersion, info.latestVersion) < 0) {
      return AppUpdateEvaluation(
        level: UpdateGateLevel.optional,
        currentVersion: currentVersion,
        platformInfo: info,
        isAndroidPlayFlavor: isAndroidPlayFlavor,
      );
    }

    return AppUpdateEvaluation(
      level: UpdateGateLevel.upToDate,
      currentVersion: currentVersion,
      platformInfo: info,
      isAndroidPlayFlavor: isAndroidPlayFlavor,
    );
  }

  /// Triggers Android update strictly conditioned on `isPlayFlavor`:
  /// - `play` flavor: Google Play In-App Updates API (`Immediate` / `Flexible`), fallback Play Store URL.
  /// - `direct` flavor: ZERO calls to Play Store `in_app_update`; opens `direct_download_url` directly.
  Future<bool> performAndroidUpdate({
    required AppUpdateEvaluation evaluation,
  }) async {
    if (!evaluation.isAndroidPlayFlavor) {
      return launchSafeExternalHttpsUrl(
        evaluation.platformInfo.directDownloadUrl,
      );
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final info = await InAppUpdate.checkForUpdate();
        if (info.updateAvailability == UpdateAvailability.updateAvailable) {
          if (evaluation.level == UpdateGateLevel.forced &&
              info.immediateUpdateAllowed) {
            final res = await InAppUpdate.performImmediateUpdate();
            if (res == AppUpdateResult.success) return true;
          } else if (info.flexibleUpdateAllowed) {
            final res = await InAppUpdate.startFlexibleUpdate();
            if (res == AppUpdateResult.success) {
              await InAppUpdate.completeFlexibleUpdate();
              return true;
            }
          }
        }
      } on Object {
        // Fallback to Play Store listing if device lacks Play Store binder cleanly.
      }
    }

    return launchSafeExternalHttpsUrl(evaluation.platformInfo.playStoreUrl);
  }

  /// Downloads Windows update installer over HTTPS, enforces exact SHA-256
  /// match from the Ed25519-signed config + Windows Authenticode trust, and
  /// launches only if all cryptographic checks succeed.
  Future<WindowsUpdateExecutionResult> downloadVerifyAndRunWindowsUpdate({
    required RemotePlatformVersionInfo windowsInfo,
    void Function(double progress)? onProgress,
  }) async {
    if (!isSafeHttpsUrl(windowsInfo.windowsDownloadUrl)) {
      return const WindowsUpdateExecutionResult(
        ok: false,
        errorReason: 'Download URL rejected (HTTPS required).',
      );
    }
    if (!windowsInfo.hasValidSha256) {
      return const WindowsUpdateExecutionResult(
        ok: false,
        errorReason: 'Missing valid 64-character SHA-256 in signed config.',
      );
    }

    final owned = _injectedClient == null ? http.Client() : null;
    final client = _injectedClient ?? owned!;
    final uri = Uri.parse(windowsInfo.windowsDownloadUrl);
    final tempRoot = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}AzadiVPN-Update',
    );
    if (!tempRoot.existsSync()) {
      tempRoot.createSync(recursive: true);
    }
    final isMsix = uri.path.toLowerCase().endsWith('.msix');
    final outFile = File(
      '${tempRoot.path}${Platform.pathSeparator}AzadiVPN-Update${isMsix ? '.msix' : '.exe'}',
    );

    try {
      final request = http.Request('GET', uri);
      final streamed =
          await client.send(request).timeout(const Duration(seconds: 30));
      if (streamed.statusCode != 200) {
        return WindowsUpdateExecutionResult(
          ok: false,
          errorReason: 'Download failed (HTTP ${streamed.statusCode}).',
        );
      }

      final total = streamed.contentLength ?? 0;
      var received = 0;
      final sink = outFile.openWrite();
      final bytesAccumulator = <int>[];
      try {
        await for (final chunk in streamed.stream) {
          sink.add(chunk);
          bytesAccumulator.addAll(chunk);
          received += chunk.length;
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final digest = await Sha256().hash(bytesAccumulator);
      final actualHex = digest.bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join()
          .toLowerCase();
      if (actualHex != windowsInfo.sha256.toLowerCase()) {
        if (outFile.existsSync()) outFile.deleteSync();
        return const WindowsUpdateExecutionResult(
          ok: false,
          errorReason: 'SHA-256 checksum mismatch; update aborted.',
        );
      }

      if (windowsInfo.requireAuthenticode) {
        final authenticodeValid = await _authenticodeVerifier(outFile);
        if (!authenticodeValid) {
          if (outFile.existsSync()) outFile.deleteSync();
          return const WindowsUpdateExecutionResult(
            ok: false,
            errorReason: 'Windows Authenticode signature check failed.',
          );
        }
      }

      final launched = await _installerLauncher(outFile);
      return WindowsUpdateExecutionResult(
        ok: launched,
        errorReason: launched ? null : 'Could not launch Windows installer.',
      );
    } on Object catch (e) {
      if (outFile.existsSync()) outFile.deleteSync();
      return WindowsUpdateExecutionResult(
        ok: false,
        errorReason: 'Windows update failed ($e).',
      );
    } finally {
      owned?.close();
    }
  }

  static Future<bool> _defaultVerifyAuthenticode(File installer) async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      final escaped = installer.path.replaceAll("'", "''");
      final res = await Process.run(
        'powershell',
        <String>[
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          "(Get-AuthenticodeSignature -LiteralPath '$escaped').Status.ToString()",
        ],
        runInShell: false,
      ).timeout(const Duration(seconds: 8));
      final status = utf8.decode(res.stdout is List<int> ? res.stdout as List<int> : const <int>[]).trim();
      return res.exitCode == 0 && status == 'Valid';
    } on Object {
      return false;
    }
  }

  /// Standard unattended Inno Setup switches for silent `.exe` updates.
  static const List<String> silentExeInstallerArgs = <String>[
    '/VERYSILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/CLOSEAPPLICATIONS',
    '/RESTARTAPPLICATIONS',
  ];

  static List<String> buildInstallerLaunchArgs(File verifiedInstaller) {
    if (verifiedInstaller.path.toLowerCase().endsWith('.msix')) {
      return const <String>[];
    }
    return silentExeInstallerArgs;
  }

  static Future<bool> _defaultLaunchInstaller(File verifiedInstaller) async {
    if (kIsWeb || !Platform.isWindows) return false;
    try {
      await Process.start(
        verifiedInstaller.path,
        buildInstallerLaunchArgs(verifiedInstaller),
        mode: ProcessStartMode.detached,
        runInShell: false,
      );
      return true;
    } on Object {
      return false;
    }
  }
}

final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

final appBuildFlavorInfoProvider = FutureProvider<bool>((ref) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    if (const bool.fromEnvironment('IS_PLAY_FLAVOR')) {
      return true;
    }
    return ref.read(androidVpnBridgeProvider).isPlayFlavor();
  }
  return false;
});

final currentAppVersionProvider = FutureProvider<String>((ref) async {
  return resolveCurrentAppVersion();
});

final appUpdateEvaluationProvider = Provider<AppUpdateEvaluation>((ref) {
  final rc = ref.watch(remoteConfigProvider);
  final version = ref.watch(currentAppVersionProvider).value ?? '1.0.0';
  final isPlay = ref.watch(appBuildFlavorInfoProvider).value ?? false;

  return ref.read(updateServiceProvider).evaluate(
        config: rc.config,
        currentVersion: version,
        platformKey: currentTargetPlatformKey(),
        isAndroidPlayFlavor: isPlay,
      );
});
