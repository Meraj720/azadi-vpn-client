import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';

class WindowsServiceResponse {
  const WindowsServiceResponse({
    required this.ok,
    required this.status,
    required this.serviceMode,
    required this.reconnecting,
    required this.uptimeSec,
    required this.socksPort,
    this.engineKey,
    this.errorCode,
    this.message,
  });

  final bool ok;
  final String status;
  final bool serviceMode;
  final bool reconnecting;
  final int uptimeSec;
  final int socksPort;
  final String? engineKey;
  final String? errorCode;
  final String? message;

  factory WindowsServiceResponse.fromMap(Map<String, Object?> map) {
    return WindowsServiceResponse(
      ok: map['ok'] == true,
      status: map['status'] as String? ?? 'idle',
      serviceMode: map['serviceMode'] == true,
      reconnecting: map['reconnecting'] == true,
      uptimeSec: (map['uptimeSec'] as num?)?.toInt() ?? 0,
      socksPort: (map['socksPort'] as num?)?.toInt() ?? 0,
      engineKey: map['engineKey'] as String?,
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }
}

class WindowsServiceException implements Exception {
  const WindowsServiceException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  @override
  String toString() => 'WindowsServiceException($code: $message)';
}

/// Communicates over `\\.\pipe\AzadiVpnService` with the privileged
/// `AzadiVpnService.exe` service (zero daily UAC when registered in SCM, with a
/// clean one-time UAC elevation fallback for Portable/dev runs).
class WindowsServicePipeClient {
  static const String pipeName = r'\\.\pipe\AzadiVpnService';
  static const String serviceName = 'AzadiVpnService';
  static const int _errorPipeBusy = 231;
  static const int _scManagerConnect = 0x0001;
  static const int _serviceQueryStatus = 0x0004;
  static const int _serviceStart = 0x0010;
  static const int _serviceRunning = 4;

  Future<bool>? _pendingEnsureReady;

  static String? resolveServiceExecutablePath() {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final adjacent = File(
      '${exeDir.path}${Platform.pathSeparator}AzadiVpnService.exe',
    );
    if (adjacent.existsSync()) {
      return adjacent.path;
    }
    return null;
  }

  Future<bool> isServiceInstalled() async {
    if (kIsWeb || !Platform.isWindows) return false;
    return Isolate.run(_isServiceInstalledSync);
  }

  Future<bool> isPipeAvailable() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final ping = await tryPing();
    return ping != null && ping.ok;
  }

  Future<WindowsServiceResponse?> tryPing() async {
    try {
      return await sendCommand(const <String, Object?>{'op': 'ping'});
    } on Object {
      return null;
    }
  }

  /// Ensures the privileged pipe endpoint is reachable for TUN mode:
  /// 1. If already responding, returns immediately (zero UAC).
  /// 2. If `AzadiVpnService` is installed in SCM, starts it (zero UAC).
  /// 3. Otherwise launches `AzadiVpnService.exe --standalone-pipe --parent-pid`
  ///    with a single OS elevation prompt (or returns false if cancelled).
  Future<bool> ensureServiceReady({bool allowElevationPrompt = true}) async {
    final existing = _pendingEnsureReady;
    if (existing != null) {
      return existing;
    }
    final future = _ensureServiceReadyImpl(
      allowElevationPrompt: allowElevationPrompt,
    );
    _pendingEnsureReady = future;
    try {
      return await future;
    } finally {
      if (identical(_pendingEnsureReady, future)) {
        _pendingEnsureReady = null;
      }
    }
  }

  Future<bool> _ensureServiceReadyImpl({
    required bool allowElevationPrompt,
  }) async {
    if (await isPipeAvailable()) {
      return true;
    }

    final startedByScm = await Isolate.run(_tryStartInstalledServiceSync);
    if (startedByScm) {
      for (var i = 0; i < 12; i++) {
        if (await isPipeAvailable()) return true;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }

    if (!allowElevationPrompt) {
      return false;
    }

    final svcPath = resolveServiceExecutablePath();
    if (svcPath == null) {
      return false;
    }

    final parentPid = pid;
    final launched = await Isolate.run(
      () => _launchElevatedSync(
        svcPath,
        '--standalone-pipe --parent-pid $parentPid',
      ),
    );
    if (!launched) {
      return false;
    }

    for (var i = 0; i < 20; i++) {
      if (await isPipeAvailable()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  /// One-time UAC prompt to permanently register `AzadiVpnService` with Windows
  /// SCM so daily launches/connections require zero UAC prompts.
  Future<bool> installWindowsService() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final svcPath = resolveServiceExecutablePath();
    if (svcPath == null) return false;
    final ok = await Isolate.run(() => _launchElevatedSync(svcPath, '--install'));
    if (!ok) return false;
    for (var i = 0; i < 20; i++) {
      if (await isPipeAvailable()) return true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return await isServiceInstalled();
  }

  /// Removes `AzadiVpnService` from Windows SCM cleanly.
  Future<bool> uninstallWindowsService() async {
    if (kIsWeb || !Platform.isWindows) return false;
    final svcPath = resolveServiceExecutablePath();
    if (svcPath == null) return false;
    final ok = await Isolate.run(
      () => _launchElevatedSync(svcPath, '--uninstall'),
    );
    if (!ok) return false;
    for (var i = 0; i < 15; i++) {
      if (!(await isServiceInstalled())) return true;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return !(await isServiceInstalled());
  }

  Future<WindowsServiceResponse> sendCommand(
    Map<String, Object?> payload,
  ) async {
    if (kIsWeb || !Platform.isWindows) {
      throw const WindowsServiceException(
        code: 'CORE_UNAVAILABLE',
        message: 'Windows service IPC is only available on Windows.',
      );
    }

    final encoded = '${jsonEncode(payload)}\n';
    final rawReply = await Isolate.run(() => _transactPipeSync(encoded));
    final decoded = jsonDecode(rawReply);
    if (decoded is! Map<String, Object?>) {
      throw const WindowsServiceException(
        code: 'CORE_UNAVAILABLE',
        message: 'Malformed IPC response from AzadiVpnService.',
      );
    }
    return WindowsServiceResponse.fromMap(decoded);
  }

  static bool _isServiceInstalledSync() {
    return using((arena) {
      final Win32Result(value: scm, error: _) =
          OpenSCManager(null, null, _scManagerConnect);
      if (scm.address == 0) return false;
      try {
        final Win32Result(value: svc, error: _) = OpenService(
          scm,
          serviceName.toPcwstr(allocator: arena),
          _serviceQueryStatus,
        );
        if (svc.address == 0) return false;
        CloseServiceHandle(svc);
        return true;
      } finally {
        CloseServiceHandle(scm);
      }
    });
  }

  static bool _tryStartInstalledServiceSync() {
    return using((arena) {
      final Win32Result(value: scm, error: _) =
          OpenSCManager(null, null, _scManagerConnect);
      if (scm.address == 0) return false;
      try {
        final Win32Result(value: svc, error: _) = OpenService(
          scm,
          serviceName.toPcwstr(allocator: arena),
          _serviceQueryStatus | _serviceStart,
        );
        if (svc.address == 0) return false;
        try {
          final status = arena<SERVICE_STATUS>();
          if (QueryServiceStatus(svc, status).value &&
              status.ref.dwCurrentState == _serviceRunning) {
            return true;
          }
          final started = StartService(svc, 0, null);
          return started.value;
        } finally {
          CloseServiceHandle(svc);
        }
      } finally {
        CloseServiceHandle(scm);
      }
    });
  }

  static bool _launchElevatedSync(String exePath, String arguments) {
    return using((arena) {
      final res = ShellExecute(
        null,
        'runas'.toPcwstr(allocator: arena),
        exePath.toPcwstr(allocator: arena),
        arguments.toPcwstr(allocator: arena),
        File(exePath).parent.path.toPcwstr(allocator: arena),
        SW_HIDE,
      );
      return res.address > 32;
    });
  }

  static String _transactPipeSync(String requestLine) {
    return using((arena) {
      final pipePtr = pipeName.toPcwstr(allocator: arena);
      HANDLE? handle;
      WIN32_ERROR lastError = NO_ERROR;

      for (var attempt = 0; attempt < 35; attempt++) {
        final Win32Result(value: hPipe, error: err) = CreateFile(
          pipePtr,
          GENERIC_READ | GENERIC_WRITE,
          FILE_SHARE_NONE,
          null,
          OPEN_EXISTING,
          FILE_ATTRIBUTE_NORMAL,
          null,
        );
        if (hPipe != INVALID_HANDLE_VALUE) {
          handle = hPipe;
          break;
        }
        lastError = err;
        if (err.code != _errorPipeBusy) {
          break;
        }
        Sleep(100);
      }

      if (handle == null) {
        throw WindowsServiceException(
          code: 'CORE_UNAVAILABLE',
          message: 'Named pipe open failed (Win32 error ${lastError.code}).',
        );
      }

      try {
        final reqBytes = utf8.encode(requestLine);
        final writeBuf = arena<Uint8>(reqBytes.length);
        writeBuf.asTypedList(reqBytes.length).setAll(0, reqBytes);
        final writtenPtr = arena<Uint32>();

        final Win32Result(value: wroteOk, error: writeErr) = WriteFile(
          handle,
          writeBuf,
          reqBytes.length,
          writtenPtr,
          null,
        );
        if (!wroteOk || writtenPtr.value != reqBytes.length) {
          throw WindowsServiceException(
            code: 'CORE_UNAVAILABLE',
            message: 'Named pipe write failed (Win32 error ${writeErr.code}).',
          );
        }

        const chunkSize = 4096;
        final readBuf = arena<Uint8>(chunkSize);
        final readPtr = arena<Uint32>();
        final accumulated = <int>[];

        while (accumulated.length < 65536) {
          final Win32Result(value: readOk, error: readErr) =
              ReadFile(handle, readBuf, chunkSize, readPtr, null);
          if (!readOk || readPtr.value == 0) {
            if (accumulated.isNotEmpty) break;
            throw WindowsServiceException(
              code: 'CORE_UNAVAILABLE',
              message: 'Named pipe read failed (Win32 error ${readErr.code}).',
            );
          }
          accumulated.addAll(readBuf.asTypedList(readPtr.value));
          if (accumulated.contains(0x0A)) {
            break;
          }
        }

        final text = utf8.decode(accumulated).trim();
        if (text.isEmpty) {
          throw const WindowsServiceException(
            code: 'CORE_UNAVAILABLE',
            message: 'Empty reply from AzadiVpnService.',
          );
        }
        return text;
      } finally {
        CloseHandle(handle);
      }
    });
  }
}
