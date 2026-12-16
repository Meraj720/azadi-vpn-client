import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/endpoint_constants.dart';

/// Persists Channel 4 signed v2 config cache in `last_valid_config.json`
/// using atomic temp-file + safe swap writes (`docs/08` §5).
class LastValidConfigStore {
  LastValidConfigStore({
    this.overrideDirectory,
    this.fileName = EndpointConstants.lastValidConfigFileName,
  });

  final Directory? overrideDirectory;
  final String fileName;
  Future<void> _writeChain = Future<void>.value();

  Future<Directory?> _resolveDirectory() async {
    if (overrideDirectory != null) {
      return overrideDirectory;
    }
    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    try {
      return await getApplicationSupportDirectory();
    } on Object {
      return null;
    }
  }

  Future<File?> resolveFile() async {
    final dir = await _resolveDirectory();
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<String?> readRawJson({
    void Function(String message)? onDiagnosticLog,
  }) async {
    final file = await resolveFile();
    if (file == null) return null;
    try {
      if (!await file.exists()) {
        // Recover cleanly if a previous crash happened mid-swap with a `.bak`.
        final bak = File('${file.path}.bak');
        if (await bak.exists()) {
          final bakText = await bak.readAsString();
          if (bakText.trim().isNotEmpty) {
            onDiagnosticLog?.call(
              'Recovered local signed config cache from backup snapshot',
            );
            return bakText;
          }
        }
        return null;
      }
      final text = await file.readAsString();
      if (text.trim().isEmpty) {
        onDiagnosticLog?.call('Local signed config cache file is empty');
        return null;
      }
      return text;
    } on Object catch (err) {
      onDiagnosticLog?.call(
        'Failed reading local signed config cache (${err.runtimeType})',
      );
      return null;
    }
  }

  Future<void> writeRawJson(
    String rawJson, {
    void Function(String message)? onDiagnosticLog,
  }) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      return Future<void>.value();
    }
    final next = _writeChain.then(
      (_) => _performAtomicWrite(rawJson, onDiagnosticLog: onDiagnosticLog),
    );
    _writeChain = next.catchError((Object _) {});
    return next;
  }

  Future<void> _performAtomicWrite(
    String rawJson, {
    void Function(String message)? onDiagnosticLog,
  }) async {
    final file = await resolveFile();
    if (file == null) return;
    File? tmp;
    final bak = File('${file.path}.bak');
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final stamp = DateTime.now().microsecondsSinceEpoch;
      tmp = File('${file.path}.$stamp.tmp');
      await tmp.writeAsString(rawJson, flush: true);

      try {
        await tmp.rename(file.path);
        return;
      } on FileSystemException {
        // On Windows filesystems where rename cannot overwrite an existing
        // target directly, swap through `.bak` so the previous valid cache is
        // never deleted before replacement succeeds.
        final hadOriginal = await file.exists();
        if (hadOriginal) {
          if (await bak.exists()) {
            await bak.delete();
          }
          await file.rename(bak.path);
        }
        try {
          await tmp.rename(file.path);
          if (await bak.exists()) {
            await bak.delete();
          }
        } on Object {
          if (hadOriginal && await bak.exists() && !await file.exists()) {
            try {
              await bak.rename(file.path);
            } on Object {
              // Preserve `.bak` for readRawJson recovery on next startup.
            }
          }
          rethrow;
        }
      }
    } on Object catch (err) {
      onDiagnosticLog?.call(
        'Failed persisting local signed config cache (${err.runtimeType}); SharedPreferences backup retained',
      );
      if (tmp != null) {
        try {
          if (await tmp.exists()) {
            await tmp.delete();
          }
        } on Object {
          // Best-effort temp cleanup.
        }
      }
    }
  }
}
