import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../vpn/global_node_selector.dart';
import '../vpn/singbox_config_builder.dart';
import 'remote_config_models.dart';

/// Resolves Global (`VLESS + XTLS-Vision + Reality`) nodes strictly from:
/// 1. Ed25519-signed `remoteConfig.vpnRouting.globalNodes` (randomly shuffled
///    when multiple signed nodes exist for load balancing)
/// 2. Any signed `VLESS + Reality` node inside `remoteConfig.vpnRouting.emergencyNodes`
/// 3. Optional local git-ignored test file inside user-owned `%LOCALAPPDATA%\AzadiVPN\`
///    ONLY when signed `globalNodes` is empty (or an explicit [overrideFilePath]
///    is supplied by unit tests).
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
    )
        .where((n) => n.isVlessReality || n.isVlessCdn)
        .toList(growable: false);
  }

  static Future<List<EmergencyRescueNode>> resolveGlobalRealityNodes({
    required RemoteConfigPayload remoteConfig,
    String? overrideFilePath,
    Random? random,
  }) async {
    final collected = <EmergencyRescueNode>[];
    final seenEndpoints = <String>{};

    void addUnique(Iterable<EmergencyRescueNode> nodes) {
      for (final node in nodes) {
        if (!node.isVlessReality || node.weight <= 0) continue;
        final key =
            '${node.outboundConfig['server']}:${node.outboundConfig['server_port']}';
        if (seenEndpoints.add(key)) {
          collected.add(node);
        }
      }
    }

    // 1. Ed25519-signed Global nodes always take highest priority, shuffled
    //    when multiple nodes exist so free-tier traffic distributes evenly.
    final signedGlobal = remoteConfig.vpnRouting.globalNodes
        .where((n) => n.isVlessReality && n.weight > 0)
        .toList(growable: true);
    if (signedGlobal.length > 1) {
      signedGlobal.shuffle(random ?? Random.secure());
    }
    addUnique(signedGlobal);

    // 2. Signed Ed25519 emergency VLESS + Reality nodes follow next.
    addUnique(remoteConfig.vpnRouting.emergencyNodes);

    // 3. Local user-owned override is fallback-only when signed global_nodes
    //    is empty (or when overrideFilePath is passed explicitly in tests).
    final explicitPath = overrideFilePath?.trim();
    final hasExplicitOverride = explicitPath != null && explicitPath.isNotEmpty;
    if (hasExplicitOverride || remoteConfig.vpnRouting.globalNodes.isEmpty) {
      File? overrideFile;
      if (hasExplicitOverride) {
        final candidate = File(explicitPath);
        if (candidate.existsSync()) overrideFile = candidate;
      } else {
        overrideFile = await findLocalOverrideFile();
      }

      if (overrideFile != null) {
        try {
          addUnique(parseOverrideJsonText(await overrideFile.readAsString()));
        } on Object {
          // Malformed or unreadable override file fails safely.
        }
      }
    }

    return List<EmergencyRescueNode>.unmodifiable(collected);
  }

  /// Resolves dual-transport Global candidates (`vless_reality` + `vless_xhttp_cdn`)
  /// from v2 `global_subset` / legacy `global_nodes` / local override, discards
  /// `weight <= 0` nodes, runs parallel fast probing (`<= 1.5s`), and orders
  /// healthy Reality nodes by weighted random ahead of Cloudflare CDN fallback.
  static Future<GlobalNodeSelectionResult> resolveGlobalCandidates({
    required RemoteConfigPayload remoteConfig,
    String? overrideFilePath,
    GlobalNodeProber? nodeProber,
    Duration probeTimeout = GlobalNodeSelector.defaultFastProbeTimeout,
    bool? runFastProbe,
    Random? random,
  }) async {
    final candidates = <EmergencyRescueNode>[];
    final seenKeys = <String>{};

    void addCandidate(EmergencyRescueNode? node) {
      if (node == null) return;
      if (!node.isVlessReality && !node.isVlessCdn) return;
      final kind = node.isVlessCdn ? 'cdn' : 'reality';
      final key = '$kind|${node.serverHost}:${node.serverPort}|${node.id}';
      if (seenKeys.add(key)) {
        candidates.add(node);
      }
    }

    for (final subsetNode in remoteConfig.globalSubset) {
      addCandidate(subsetNode.toEmergencyRescueNode());
    }
    for (final node in remoteConfig.vpnRouting.globalNodes) {
      addCandidate(node);
    }
    for (final node in remoteConfig.vpnRouting.emergencyNodes) {
      if (node.isVlessReality || node.isVlessCdn) {
        addCandidate(node);
      }
    }

    final explicitPath = overrideFilePath?.trim();
    final hasExplicitOverride = explicitPath != null && explicitPath.isNotEmpty;
    if (hasExplicitOverride || candidates.isEmpty) {
      File? overrideFile;
      if (hasExplicitOverride) {
        final candidate = File(explicitPath);
        if (candidate.existsSync()) overrideFile = candidate;
      } else {
        overrideFile = await findLocalOverrideFile();
      }
      if (overrideFile != null) {
        try {
          for (final n in parseOverrideJsonText(
            await overrideFile.readAsString(),
          )) {
            addCandidate(n);
          }
        } on Object {
          // Malformed or unreadable override file fails safely.
        }
      }
    }

    final shouldProbe = runFastProbe ??
        (nodeProber != null || !Platform.environment.containsKey('FLUTTER_TEST'));

    return GlobalNodeSelector.selectOrdered(
      candidates: candidates,
      prober: nodeProber,
      probeTimeout: probeTimeout,
      skipProbe: !shouldProbe,
      random: random,
    );
  }
}
