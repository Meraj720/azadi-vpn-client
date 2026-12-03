import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../vpn/singbox_config_builder.dart';
import 'remote_config_models.dart';

/// Resolves Global (`VLESS + XTLS-Vision + Reality`) nodes strictly from:
/// 1. Optional local git-ignored test file (`%LOCALAPPDATA%\AzadiVPN\global_node_override.json`)
/// 2. Ed25519-signed `remoteConfig.vpnRouting.globalNodes`
/// 3. Any signed `VLESS + Reality` node inside `remoteConfig.vpnRouting.emergencyNodes`
///
/// Zero IPs, UUIDs, SNIs, or Reality keys are ever hardcoded in source code.
abstract final class GlobalNodeLoader {
  static const String overrideFileName = 'global_node_override.json';

  static Future<File?> findLocalOverrideFile() async {
    if (kIsWeb) return null;
    final candidates = <String>[];

    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA']?.trim();
      if (localAppData != null && localAppData.isNotEmpty) {
        candidates.add(
          '$localAppData${Platform.pathSeparator}AzadiVPN${Platform.pathSeparator}$overrideFileName',
        );
        candidates.add(
          '$localAppData${Platform.pathSeparator}AzadiVPN${Platform.pathSeparator}runtime${Platform.pathSeparator}$overrideFileName',
        );
      }
      final progData = Platform.environment['ProgramData']?.trim();
      if (progData != null && progData.isNotEmpty) {
        candidates.add(
          '$progData${Platform.pathSeparator}AzadiVPN${Platform.pathSeparator}$overrideFileName',
        );
      }
    }

    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      try {
        final supportDir = await getApplicationSupportDirectory();
        candidates.add(
          '${supportDir.path}${Platform.pathSeparator}$overrideFileName',
        );
        candidates.add(
          '${supportDir.path}${Platform.pathSeparator}AzadiVPN${Platform.pathSeparator}$overrideFileName',
        );
      } on Object {
        // Safe fallback when path_provider is unavailable in unit tests.
      }
    }

    for (final path in candidates) {
      try {
        final file = File(path);
        if (file.existsSync()) return file;
      } on Object {
        // Ignore inaccessible paths cleanly.
      }
    }
    return null;
  }

  static List<EmergencyRescueNode> parseOverrideJsonText(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return const <EmergencyRescueNode>[];

    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on Object {
      return const <EmergencyRescueNode>[];
    }

    final List<Object?> rawList;
    if (decoded is List<Object?>) {
      rawList = decoded;
    } else if (decoded is Map) {
      final map = Map<String, Object?>.from(decoded.cast<Object, Object?>());
      if (map['global_nodes'] is List<Object?>) {
        rawList = map['global_nodes'] as List<Object?>;
      } else {
        rawList = <Object?>[map];
      }
    } else {
      return const <EmergencyRescueNode>[];
    }

    return RemoteVpnRouting.parseNodeList(
      rawList,
      allowedTypes: const <String>{'vless'},
      idPrefix: 'local-global',
    ).where((n) => n.isVlessReality).toList(growable: false);
  }

  static Future<List<EmergencyRescueNode>> resolveGlobalRealityNodes({
    required RemoteConfigPayload remoteConfig,
    String? overrideFilePath,
  }) async {
    final collected = <EmergencyRescueNode>[];
    final seenEndpoints = <String>{};

    void addUnique(Iterable<EmergencyRescueNode> nodes) {
      for (final node in nodes) {
        if (!node.isVlessReality) continue;
        final key =
            '${node.outboundConfig['server']}:${node.outboundConfig['server_port']}';
        if (seenEndpoints.add(key)) {
          collected.add(node);
        }
      }
    }

    File? overrideFile;
    if (overrideFilePath != null && overrideFilePath.trim().isNotEmpty) {
      final candidate = File(overrideFilePath.trim());
      if (candidate.existsSync()) overrideFile = candidate;
    } else {
      overrideFile = await findLocalOverrideFile();
    }

    if (overrideFile != null) {
      try {
        addUnique(parseOverrideJsonText(await overrideFile.readAsString()));
      } on Object {
        // Malformed or unreadable override file fails safely to signed config.
      }
    }

    addUnique(remoteConfig.vpnRouting.globalNodes);
    addUnique(remoteConfig.vpnRouting.emergencyNodes);
    return List<EmergencyRescueNode>.unmodifiable(collected);
  }
}
