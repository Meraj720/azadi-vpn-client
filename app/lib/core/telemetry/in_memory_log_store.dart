import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/brand_constants.dart';
import '../remote_config/telemetry_service.dart';

enum AzadiLogLevel {
  info,
  ok,
  warn,
  error,
  debug,
}

@immutable
class AzadiLogEntry {
  const AzadiLogEntry({
    required this.id,
    required this.timestamp,
    required this.level,
    required this.module,
    required this.message,
  });

  final int id;
  final DateTime timestamp;
  final AzadiLogLevel level;
  final String module;
  final String message;

  String get formattedTime {
    final hh = timestamp.hour.toString().padLeft(2, '0');
    final mm = timestamp.minute.toString().padLeft(2, '0');
    final ss = timestamp.second.toString().padLeft(2, '0');
    final cs = (timestamp.millisecond ~/ 10).toString().padLeft(2, '0');
    return '$hh:$mm:$ss.$cs';
  }

  String get levelBadge => switch (level) {
        AzadiLogLevel.info => 'INFO',
        AzadiLogLevel.ok => 'OK',
        AzadiLogLevel.warn => 'WARN',
        AzadiLogLevel.error => 'ERROR',
        AzadiLogLevel.debug => 'DEBUG',
      };

  String formatLine() =>
      '$formattedTime  $levelBadge  $module  $message';
}

@immutable
class InMemoryLogsState {
  const InMemoryLogsState({
    required this.entries,
    this.liveTail = true,
  });

  final List<AzadiLogEntry> entries;
  final bool liveTail;

  int get warnCount =>
      entries.where((e) => e.level == AzadiLogLevel.warn).length;

  int get errorCount =>
      entries.where((e) => e.level == AzadiLogLevel.error).length;

  InMemoryLogsState copyWith({
    List<AzadiLogEntry>? entries,
    bool? liveTail,
  }) {
    return InMemoryLogsState(
      entries: entries ?? this.entries,
      liveTail: liveTail ?? this.liveTail,
    );
  }
}

/// Strictly in-memory, local-only diagnostic ring buffer (`docs/05` & §12.1).
/// Never writes logs to disk and scrubs every message via [TelemetryScrubber]
/// so zero user destination domains, paths, or client IPs are retained.
class InMemoryLogStoreNotifier extends Notifier<InMemoryLogsState> {
  static const int maxCapacity = 500;
  int _nextId = 1;
  final ListQueue<AzadiLogEntry> _buffer = ListQueue<AzadiLogEntry>();

  @override
  InMemoryLogsState build() {
    if (_buffer.isEmpty) {
      _appendRaw(
        level: AzadiLogLevel.info,
        module: 'core',
        rawMessage:
            'Initialized ${BrandConstants.appName} v${BrandConstants.appVersion} • sing-box + Aether 2.4.0 (Memory-Only Zero-Logs Buffer)',
      );
      _appendRaw(
        level: AzadiLogLevel.debug,
        module: 'privacy',
        rawMessage:
            'Zero-Logs guard active: disk log files disabled; destination domains & user IPs scrubbed',
      );
      _appendRaw(
        level: AzadiLogLevel.info,
        module: 'dns',
        rawMessage:
            'Tunnel encrypted DoH resolver ready (Smart Route & IPv6 leak guard enforced)',
      );
    }
    return InMemoryLogsState(
      entries: List<AzadiLogEntry>.unmodifiable(_buffer),
      liveTail: true,
    );
  }

  void add({
    required AzadiLogLevel level,
    required String module,
    required String message,
  }) {
    _appendRaw(level: level, module: module, rawMessage: message);
    state = state.copyWith(
      entries: List<AzadiLogEntry>.unmodifiable(_buffer),
    );
  }

  void toggleLiveTail() {
    state = state.copyWith(liveTail: !state.liveTail);
  }

  void clear() {
    _buffer.clear();
    state = state.copyWith(entries: const <AzadiLogEntry>[]);
  }

  String formatEntriesForClipboard(Iterable<AzadiLogEntry> filtered) {
    return filtered.map((e) => e.formatLine()).join('\n');
  }

  void _appendRaw({
    required AzadiLogLevel level,
    required String module,
    required String rawMessage,
  }) {
    final scrubbed = TelemetryScrubber.scrubText(
      rawMessage,
      maxLength: 512,
    ).trim();
    if (scrubbed.isEmpty) return;

    while (_buffer.length >= maxCapacity) {
      _buffer.removeFirst();
    }
    _buffer.addLast(
      AzadiLogEntry(
        id: _nextId++,
        timestamp: DateTime.now(),
        level: level,
        module: module.trim().toLowerCase(),
        message: scrubbed,
      ),
    );
  }
}

final inMemoryLogStoreProvider =
    NotifierProvider<InMemoryLogStoreNotifier, InMemoryLogsState>(
  InMemoryLogStoreNotifier.new,
);
