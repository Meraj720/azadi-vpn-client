import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/endpoint_constants.dart';

/// Persists Channel 4 signed v2 config cache in `last_valid_config.json`
/// using atomic temp-file + rename writes (`docs/08` §5).
class LastValidConfigStore {
  LastValidConfigStore({
    this.overrideDirectory,
    this.fileName = EndpointConstants.lastValidConfigFileName,
  });

  final Directory? overrideDirectory;
  final String fileName;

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

  Future<String?> readRawJson() async {
    final file = await resolveFile();
    if (file == null) return null;
    try {
      if (!await file.exists()) return null;
      final text = await file.readAsString();
      return text.trim().isEmpty ? null : text;
    } on Object {
      return null;
    }
  }

  Future<void> writeRawJson(String rawJson) async {
    final file = await resolveFile();
    if (file == null) return;
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(rawJson, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } on Object {
      // Fail safely on read-only/restricted filesystems; SharedPreferences
      // still holds the verified cache as secondary store.
    }
  }
}
