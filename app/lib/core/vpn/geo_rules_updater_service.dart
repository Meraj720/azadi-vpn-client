import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/settings/settings_provider.dart';
import '../../config/settings/settings_repository.dart';

/// Weekly background updater for Iran Smart Route `.srs` binaries (`geoip-ir.srs`
/// and `geosite-ir.srs`).
///
/// Downloads strictly over the active VPN tunnel into temporary `.tmp` files,
/// verifies the `sing-box` `"SRS"` binary magic header and minimum payload size,
/// and commits replacements via atomic rename so bundled or existing rules are
/// never corrupted on partial/failed downloads.
class GeoRulesUpdaterService {
  GeoRulesUpdaterService({
    SettingsRepository? repository,
    SharedPreferences? prefs,
    http.Client Function()? clientFactory,
    Future<Directory> Function()? rulesDirResolver,
    DateTime Function()? clock,
    this.onLog,
  })  : assert(
          repository != null || prefs != null,
          'Provide either repository or prefs',
        ),
        _repository = repository ?? SettingsRepository(prefs!),
        _clientFactory = clientFactory ?? http.Client.new,
        _rulesDirResolver = rulesDirResolver ?? defaultRuntimeRulesDir,
        _clock = clock ?? DateTime.now;

  static const Duration updateInterval = Duration(days: 7);

  static const String geoipIrUrl =
      'https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-ir.srs';
  static const String geositeIrUrl =
      'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-ir.srs';

  final SettingsRepository _repository;
  final http.Client Function() _clientFactory;
  final Future<Directory> Function() _rulesDirResolver;
  final DateTime Function() _clock;
  final void Function(String message)? onLog;

  bool _inFlight = false;

  static Future<Directory> defaultRuntimeRulesDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(
      '${support.path}${Platform.pathSeparator}AzadiVPN${Platform.pathSeparator}rules',
    );
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Validates the `sing-box` `.srs` binary header (`"SRS"` + version byte `1..5`)
  /// and rejects empty or truncated HTML error responses.
  static bool isValidSrsBytes(Uint8List bytes) {
    if (bytes.length < 256) return false;
    // 'S' (0x53), 'R' (0x52), 'S' (0x53) + rule-set format version 1..5
    if (bytes[0] != 0x53 || bytes[1] != 0x52 || bytes[2] != 0x53) {
      return false;
    }
    final version = bytes[3];
    return version >= 1 && version <= 5;
  }

  static bool isValidSrsFile(File file) {
    try {
      if (!file.existsSync() || file.lengthSync() < 256) return false;
      final raf = file.openSync(mode: FileMode.read);
      try {
        final header = raf.readSync(4);
        if (header.length < 4) return false;
        return header[0] == 0x53 &&
            header[1] == 0x52 &&
            header[2] == 0x53 &&
            header[3] >= 1 &&
            header[3] <= 5;
      } finally {
        raf.closeSync();
      }
    } on Object {
      return false;
    }
  }

  bool isUpdateDue() {
    final lastMs = _repository.loadGeoRulesLastUpdatedMs();
    if (lastMs == null || lastMs <= 0) return true;
    final elapsed = _clock().millisecondsSinceEpoch - lastMs;
    return elapsed >= updateInterval.inMilliseconds;
  }

  /// Resolves the highest-priority valid `.srs` pair on Windows:
  /// 1. Runtime auto-updated rules (`<AppSupport>/AzadiVPN/rules`) if valid
  /// 2. Bundled `data/rules` or `cores/rules` next to executable
  static Future<({String rulesDir, String geoipPath, String geositePath})>
      resolveWindowsRules({
    Directory? overrideRuntimeRulesDir,
  }) async {
    final candidates = <String>[];
    if (overrideRuntimeRulesDir != null) {
      candidates.add(overrideRuntimeRulesDir.path);
    } else if (!kIsWeb) {
      try {
        final dir = await defaultRuntimeRulesDir();
        candidates.add(dir.path);
      } on Object {
        // Fall through to bundled rule directories.
      }
    }

    final exeDir = File(Platform.resolvedExecutable).parent;
    candidates.addAll(<String>[
      '${exeDir.path}${Platform.pathSeparator}data${Platform.pathSeparator}rules',
      '${exeDir.path}${Platform.pathSeparator}cores${Platform.pathSeparator}rules',
    ]);

    for (final dirPath in candidates) {
      final geoip = File('$dirPath${Platform.pathSeparator}geoip-ir.srs');
      final geosite = File('$dirPath${Platform.pathSeparator}geosite-ir.srs');
      if (isValidSrsFile(geoip) && isValidSrsFile(geosite)) {
        return (
          rulesDir: dirPath,
          geoipPath: geoip.path,
          geositePath: geosite.path,
        );
      }
    }
    return (rulesDir: '', geoipPath: '', geositePath: '');
  }

  /// Resolves the highest-priority valid `.srs` pair on Android:
  /// 1. Runtime auto-updated rules (`<AppSupport>/AzadiVPN/rules`) if valid
  /// 2. Bundled rule-set files unpacked from Android APK assets
  static Future<({String geoipPath, String geositePath, bool usedUpdated})>
      resolveAndroidRules({
    required String bundledGeoipPath,
    required String bundledGeositePath,
    Directory? overrideRuntimeRulesDir,
  }) async {
    if (!kIsWeb &&
        (overrideRuntimeRulesDir != null ||
            !Platform.environment.containsKey('FLUTTER_TEST'))) {
      try {
        final dir = overrideRuntimeRulesDir ?? await defaultRuntimeRulesDir();
        final geoip = File('${dir.path}${Platform.pathSeparator}geoip-ir.srs');
        final geosite =
            File('${dir.path}${Platform.pathSeparator}geosite-ir.srs');
        if (isValidSrsFile(geoip) && isValidSrsFile(geosite)) {
          return (
            geoipPath: geoip.path,
            geositePath: geosite.path,
            usedUpdated: true,
          );
        }
      } on Object {
        // Fall back cleanly to bundled APK asset paths.
      }
    }
    return (
      geoipPath: bundledGeoipPath,
      geositePath: bundledGeositePath,
      usedUpdated: false,
    );
  }

  /// Checks whether the 7-day cadence has elapsed and atomically updates both
  /// `geoip-ir.srs` and `geosite-ir.srs` when `isVpnConnected == true`.
  Future<bool> updateIfDue({
    required bool isVpnConnected,
    String? customGeoipUrl,
    String? customGeositeUrl,
  }) async {
    if (kIsWeb || !isVpnConnected || _inFlight || !isUpdateDue()) {
      return false;
    }
    _inFlight = true;
    final client = _clientFactory();
    try {
      final dir = await _rulesDirResolver();
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }

      final geoipOk = await _downloadAndCommitAtomic(
        client: client,
        url: customGeoipUrl ?? geoipIrUrl,
        targetFile: File('${dir.path}${Platform.pathSeparator}geoip-ir.srs'),
      );
      final geositeOk = await _downloadAndCommitAtomic(
        client: client,
        url: customGeositeUrl ?? geositeIrUrl,
        targetFile: File('${dir.path}${Platform.pathSeparator}geosite-ir.srs'),
      );

      if (geoipOk && geositeOk) {
        await _repository.saveGeoRulesLastUpdatedMs(
          _clock().millisecondsSinceEpoch,
        );
        onLog?.call(
          'Smart Route geo rules (geoip-ir.srs & geosite-ir.srs) updated atomically.',
        );
        return true;
      }
      return false;
    } on Object {
      return false;
    } finally {
      _inFlight = false;
      client.close();
    }
  }

  Future<bool> _downloadAndCommitAtomic({
    required http.Client client,
    required String url,
    required File targetFile,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme.toLowerCase() != 'https') {
      return false;
    }
    final tmpFile = File('${targetFile.path}.tmp');
    try {
      if (tmpFile.existsSync()) {
        tmpFile.deleteSync();
      }
      final resp = await client.get(uri).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        return false;
      }
      final bytes = resp.bodyBytes;
      if (!isValidSrsBytes(bytes)) {
        return false;
      }

      await tmpFile.writeAsBytes(bytes, flush: true);
      if (!isValidSrsFile(tmpFile)) {
        return false;
      }
      await tmpFile.rename(targetFile.path);
      return isValidSrsFile(targetFile);
    } on Object {
      // Preserve any existing valid file; clean up broken temp files quietly.
      try {
        if (tmpFile.existsSync()) {
          tmpFile.deleteSync();
        }
      } on Object {
        // Ignore cleanup failure.
      }
      return false;
    }
  }
}

final geoRulesUpdaterServiceProvider = Provider<GeoRulesUpdaterService>((ref) {
  final repository = ref.read(settingsRepositoryProvider);
  return GeoRulesUpdaterService(repository: repository);
});
