import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import '../../config/settings/app_settings.dart';
import '../../config/settings/settings_repository.dart';
import '../remote_config/remote_config_models.dart';
import 'singbox_config_builder.dart';

/// Remote-controllable transport identifiers for `Smart Connect` (`docs/08` §6).
enum SmartConnectTransport {
  warp('warp'),
  globalReality('global_reality'),
  globalCdn('global_cdn');

  const SmartConnectTransport(this.key);

  final String key;

  static SmartConnectTransport? fromKey(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final v in SmartConnectTransport.values) {
      if (v.key == normalized) return v;
    }
    return null;
  }
}

/// Single step in a `Smart Connect` fast-cutoff execution plan.
class SmartConnectStep {
  const SmartConnectStep({
    required this.transport,
    required this.engine,
    required this.timeoutMs,
    this.isColdStartWarp = false,
    this.nodes = const <EmergencyRescueNode>[],
  });

  final SmartConnectTransport transport;
  final VpnCoreEngine engine;
  final int timeoutMs;
  final bool isColdStartWarp;
  final List<EmergencyRescueNode> nodes;
}

/// Complete ordered `Smart Connect` plan bound to a local Zero-PII network key.
class SmartConnectPlan {
  const SmartConnectPlan({
    required this.networkKey,
    required this.steps,
    required this.priorityKeys,
    required this.orderedGlobalNodes,
    this.cachedWinner,
  });

  final String networkKey;
  final SmartConnectTransport? cachedWinner;
  final List<SmartConnectStep> steps;
  final List<String> priorityKeys;
  final List<EmergencyRescueNode> orderedGlobalNodes;
}

/// Aborted step outcome thrown when a single step exceeds its cutoff budget.
class SmartConnectStepTimeoutException implements Exception {
  const SmartConnectStepTimeoutException({
    required this.transport,
    required this.timeoutMs,
  });

  final SmartConnectTransport transport;
  final int timeoutMs;

  @override
  String toString() =>
      'SmartConnectStepTimeoutException(${transport.key} timed out after ${timeoutMs}ms)';
}

/// Local-only Zero-PII cache mapping SHA-256 network keys to the last winning
/// [SmartConnectTransport] (`docs/08` §6).
class SmartConnectMemoryStore {
  SmartConnectMemoryStore({
    this.repository,
    this.maxEntries = 24,
  });

  final SettingsRepository? repository;
  final int maxEntries;
  final Map<String, String> _inMemory = <String, String>{};
  final Map<String, String> _inMemoryMasqueVariants = <String, String>{};

  Map<String, String> _readAll() {
    final repo = repository;
    if (repo != null) {
      return Map<String, String>.from(repo.loadSmartConnectWinners());
    }
    return Map<String, String>.from(_inMemory);
  }

  Map<String, String> _readAllMasqueVariants() {
    final repo = repository;
    if (repo != null) {
      return Map<String, String>.from(repo.loadMasqueVariantsByNetwork());
    }
    return Map<String, String>.from(_inMemoryMasqueVariants);
  }

  static String? normalizeMasqueVariant(String? raw) {
    final trimmed = raw?.trim().toLowerCase() ?? '';
    return switch (trimmed) {
      'quic' => 'quic',
      'h2' || 'mim_h2' => 'h2',
      'h2_frag' => 'h2_frag',
      _ => null,
    };
  }

  String? getMasqueVariant(String networkKey) {
    final key = networkKey.trim();
    if (key.isEmpty) return null;
    return normalizeMasqueVariant(_readAllMasqueVariants()[key]);
  }

  Future<void> recordMasqueVariant(
    String networkKey,
    String variant,
  ) async {
    final key = networkKey.trim();
    final normalized = normalizeMasqueVariant(variant);
    if (key.isEmpty || normalized == null) return;

    final map = _readAllMasqueVariants();
    map.remove(key);
    map[key] = normalized;
    while (map.length > maxEntries) {
      map.remove(map.keys.first);
    }

    final repo = repository;
    if (repo != null) {
      await repo.saveMasqueVariantsByNetwork(map);
    } else {
      _inMemoryMasqueVariants
        ..clear()
        ..addAll(map);
    }
  }

  SmartConnectTransport? getWinner(String networkKey) {
    final key = networkKey.trim();
    if (key.isEmpty) return null;
    final raw = _readAll()[key];
    if (raw == null) return null;
    return SmartConnectTransport.fromKey(raw);
  }

  Future<void> recordWinner(
    String networkKey,
    SmartConnectTransport transport,
  ) async {
    final key = networkKey.trim();
    if (key.isEmpty) return;

    final map = _readAll();
    map.remove(key);
    map[key] = transport.key;
    while (map.length > maxEntries) {
      map.remove(map.keys.first);
    }

    final repo = repository;
    if (repo != null) {
      await repo.saveSmartConnectWinners(map);
    } else {
      _inMemory
        ..clear()
        ..addAll(map);
    }
  }
}

/// Zero-PII adaptive `Smart Connect` engine implementing:
/// 1. Local SHA-256 network keying (`sha256(interface_type + local_network_identifier)`).
/// 2. `4.5s` fast-cutoff handshake + data-plane verification per step, with a
///    `20s` cold-start exception for initial `WARP` endpoint discovery.
/// 3. Remote-controllable fallback cascade via `smart_connect_priority`.
class SmartConnectEngine {
  SmartConnectEngine({
    SmartConnectMemoryStore? memoryStore,
    Future<String> Function()? networkKeyReader,
  })  : _memoryStore = memoryStore ?? SmartConnectMemoryStore(),
        _networkKeyReader = networkKeyReader ?? defaultLocalNetworkKeyReader;

  /// Strict fast-cutoff budget for warm WARP, `global_reality`, and `global_cdn`.
  static const int fastCutoffTimeoutMs = 4500;

  /// Cold-start exception for first-run WARP endpoint scan (`docs/08` §6).
  static const int coldStartWarpTimeoutMs = 20000;

  final SmartConnectMemoryStore _memoryStore;
  final Future<String> Function() _networkKeyReader;

  SmartConnectMemoryStore get memoryStore => _memoryStore;

  Future<String> readCurrentNetworkKey() => _networkKeyReader();

  String? getPreferredMasqueVariantForNetwork(String networkKey) =>
      _memoryStore.getMasqueVariant(networkKey);

  Future<void> recordWinningMasqueVariant({
    required String networkKey,
    required String variant,
  }) =>
      _memoryStore.recordMasqueVariant(networkKey, variant);

  /// Computes a strictly local SHA-256 network key from `(interface_type +
  /// local_network_identifier)` (never logged or transmitted externally).
  static Future<String> computeLocalNetworkKey({
    required String interfaceType,
    required String localNetworkIdentifier,
  }) async {
    final safeType = interfaceType.trim().toLowerCase();
    final safeId = localNetworkIdentifier.trim();
    final digest = await Sha256().hash(utf8.encode('$safeType|$safeId'));
    final hex = StringBuffer();
    for (final b in digest.bytes) {
      hex.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return hex.toString();
  }

  /// Derives `(interface_type + local_network_identifier)` locally from active
  /// OS network interfaces and returns its Zero-PII SHA-256 digest.
  static Future<String> defaultLocalNetworkKeyReader() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return computeLocalNetworkKey(
        interfaceType: 'test',
        localNetworkIdentifier: 'flutter-test-net',
      );
    }
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final descriptors = <String>[];
      var detectedType = 'other';
      for (final iface in interfaces) {
        final lower = iface.name.toLowerCase();
        if (lower.contains('tun') ||
            lower.contains('wintun') ||
            lower.contains('azadi')) {
          continue;
        }
        if (lower.contains('wi-fi') ||
            lower.contains('wifi') ||
            lower.contains('wlan')) {
          detectedType = 'wifi';
        } else if (lower.contains('rmnet') ||
            lower.contains('ccmni') ||
            lower.contains('cellular') ||
            lower.contains('wwan') ||
            lower.contains('lte')) {
          if (detectedType != 'wifi') detectedType = 'cellular';
        } else if (lower.contains('eth') || lower.contains('en')) {
          if (detectedType == 'other') detectedType = 'ethernet';
        }
        final families = iface.addresses
            .map((a) => a.type == InternetAddressType.IPv6 ? 'v6' : 'v4')
            .toSet()
            .toList()
          ..sort();
        if (families.isNotEmpty) {
          descriptors.add('${iface.name}:${families.join('+')}');
        }
      }
      descriptors.sort();
      return await computeLocalNetworkKey(
        interfaceType: detectedType,
        localNetworkIdentifier: descriptors.join(';'),
      );
    } on Object {
      return await computeLocalNetworkKey(
        interfaceType: 'unknown',
        localNetworkIdentifier: 'fallback',
      );
    }
  }

  Future<SmartConnectPlan> buildExecutionPlan({
    required RemoteConfigPayload remoteConfig,
    required AppSettings settings,
    required List<EmergencyRescueNode> globalNodes,
    bool hasWarmWarpCache = false,
    String? overrideNetworkKey,
  }) async {
    final networkKey = overrideNetworkKey ?? await _networkKeyReader();
    final cachedWinner = _memoryStore.getWinner(networkKey);

    final warpEngine = settings.aetherProtocol == AetherProtocol.wireguard
        ? VpnCoreEngine.aetherWireGuard
        : VpnCoreEngine.aetherMasque;

    final realityNodes =
        globalNodes.where((n) => !n.isVlessCdn).toList(growable: false);
    final cdnNodes =
        globalNodes.where((n) => n.isVlessCdn).toList(growable: false);

    final rawPriority = remoteConfig.smartConnectPriority.isNotEmpty
        ? remoteConfig.smartConnectPriority
        : const <String>['warp', 'global_reality', 'global_cdn'];

    final orderedTransports = <SmartConnectTransport>[];
    void addIfUnique(SmartConnectTransport t) {
      if (!orderedTransports.contains(t)) {
        orderedTransports.add(t);
      }
    }

    if (cachedWinner != null) {
      addIfUnique(cachedWinner);
    }
    for (final key in rawPriority) {
      final parsed = SmartConnectTransport.fromKey(key);
      if (parsed != null) {
        addIfUnique(parsed);
      }
    }

    final steps = <SmartConnectStep>[];
    final priorityKeys = <String>[];
    final orderedNodes = <EmergencyRescueNode>[];

    for (final transport in orderedTransports) {
      switch (transport) {
        case SmartConnectTransport.warp:
          final isColdStart = !hasWarmWarpCache;
          steps.add(
            SmartConnectStep(
              transport: transport,
              engine: warpEngine,
              timeoutMs:
                  isColdStart ? coldStartWarpTimeoutMs : fastCutoffTimeoutMs,
              isColdStartWarp: isColdStart,
            ),
          );
          if (!priorityKeys.contains(warpEngine.remoteKey)) {
            priorityKeys.add(warpEngine.remoteKey);
          }
        case SmartConnectTransport.globalReality:
          if (realityNodes.isNotEmpty) {
            steps.add(
              SmartConnectStep(
                transport: transport,
                engine: VpnCoreEngine.globalReality,
                timeoutMs: fastCutoffTimeoutMs,
                nodes: realityNodes,
              ),
            );
            orderedNodes.addAll(realityNodes);
            if (!priorityKeys.contains(VpnCoreEngine.globalReality.remoteKey)) {
              priorityKeys.add(VpnCoreEngine.globalReality.remoteKey);
            }
          }
        case SmartConnectTransport.globalCdn:
          if (cdnNodes.isNotEmpty) {
            steps.add(
              SmartConnectStep(
                transport: transport,
                engine: VpnCoreEngine.globalReality,
                timeoutMs: fastCutoffTimeoutMs,
                nodes: cdnNodes,
              ),
            );
            orderedNodes.addAll(cdnNodes);
            if (!priorityKeys.contains(VpnCoreEngine.globalReality.remoteKey)) {
              priorityKeys.add(VpnCoreEngine.globalReality.remoteKey);
            }
          }
      }
    }

    return SmartConnectPlan(
      networkKey: networkKey,
      cachedWinner: cachedWinner,
      steps: List<SmartConnectStep>.unmodifiable(steps),
      priorityKeys: List<String>.unmodifiable(priorityKeys),
      orderedGlobalNodes: List<EmergencyRescueNode>.unmodifiable(orderedNodes),
    );
  }

  /// Records a winning transport manually (e.g. after orchestrator completes).
  Future<void> recordWinningTransport({
    required String networkKey,
    required SmartConnectTransport transport,
  }) {
    return _memoryStore.recordWinner(networkKey, transport);
  }

  /// Executes [plan.steps] with per-step `4.5s` / `20s` cold-start cutoff,
  /// persisting the winning transport locally for [plan.networkKey].
  Future<T> runFastCutoffCascade<T>({
    required SmartConnectPlan plan,
    required Future<T> Function(SmartConnectStep step) attemptStep,
    void Function(SmartConnectStep step)? onStepAttempt,
    bool Function()? isCancelled,
  }) async {
    Object? lastFailure;
    for (final step in plan.steps) {
      if (isCancelled?.call() == true) {
        throw StateError('Smart Connect cancelled');
      }
      onStepAttempt?.call(step);

      final completer = Completer<T>();
      final timer = Timer(Duration(milliseconds: step.timeoutMs), () {
        if (!completer.isCompleted) {
          completer.completeError(
            SmartConnectStepTimeoutException(
              transport: step.transport,
              timeoutMs: step.timeoutMs,
            ),
          );
        }
      });

      try {
        Future<T>.value(attemptStep(step)).then(
          (value) {
            if (!completer.isCompleted) completer.complete(value);
          },
          onError: (Object err, StackTrace st) {
            if (!completer.isCompleted) completer.completeError(err, st);
          },
        );
        final res = await completer.future;
        await _memoryStore.recordWinner(plan.networkKey, step.transport);
        return res;
      } on Object catch (err) {
        lastFailure = err;
        if (isCancelled?.call() == true) rethrow;
      } finally {
        timer.cancel();
      }
    }
    throw StateError('All Smart Connect cascade paths failed ($lastFailure).');
  }
}
