import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:win32/win32.dart';

/// Utilities for Windows loopback port allocation and orphaned Azadi core
/// cleanup strictly scoped to the bundled `cores/` directory.
abstract final class WindowsProcessAndPortHelper {
  static const Set<String> _managedCoreNames = <String>{
    'aether.exe',
    'sing-box.exe',
  };

  static final DynamicLibrary? _kernel32 =
      !kIsWeb && Platform.isWindows ? DynamicLibrary.open('kernel32.dll') : null;

  static final int Function(Pointer<Uint32>, int, Pointer<Uint32>)?
      _k32EnumProcesses = _kernel32?.lookupFunction<
          Int32 Function(Pointer<Uint32>, Uint32, Pointer<Uint32>),
          int Function(Pointer<Uint32>, int, Pointer<Uint32>)>(
        'K32EnumProcesses',
      );

  /// Finds an available loopback TCP port on `127.0.0.1`, preferring
  /// [preferredPort] and automatically falling back to nearby ports or an
  /// OS-assigned ephemeral port if occupied by another application or TIME_WAIT.
  static Future<int> findAvailableLoopbackPort(
    int preferredPort, {
    Set<int> exclude = const <int>{},
  }) async {
    final start = preferredPort.clamp(1024, 65535);
    for (var offset = 0; offset < 32; offset++) {
      final candidate = start + offset;
      if (candidate > 65535) break;
      if (exclude.contains(candidate)) continue;
      if (await isLoopbackPortFree(candidate)) {
        return candidate;
      }
    }
    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = socket.port;
        await socket.close();
        if (port >= 1024 && !exclude.contains(port)) {
          return port;
        }
      } on Object {
        // Retry ephemeral allocation.
      }
    }
    return start;
  }

  static Future<bool> isLoopbackPortFree(int port) async {
    if (port < 1024 || port > 65535) return false;
    try {
      final socket =
          await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
      await socket.close();
      return true;
    } on Object {
      return false;
    }
  }

  /// Non-blocking wrapper around [terminateOrphanedCoresInDir] executed on a
  /// background Isolate so Win32 process enumeration and `WaitForSingleObject`
  /// never stall the Flutter UI thread or trigger Windows "Not Responding".
  static Future<void> terminateOrphanedCoresInDirAsync(
    String coresDirPath,
  ) async {
    if (kIsWeb || !Platform.isWindows || coresDirPath.isEmpty) return;
    await Isolate.run(() => terminateOrphanedCoresInDir(coresDirPath));
  }

  /// Terminates orphaned Azadi core processes (`aether.exe`, `sing-box.exe`)
  /// whose executable path resides inside [coresDirPath], leaving any
  /// third-party tools untouched.
  static void terminateOrphanedCoresInDir(String coresDirPath) {
    if (kIsWeb || !Platform.isWindows || coresDirPath.isEmpty) return;
    final enumFn = _k32EnumProcesses;
    if (enumFn == null) return;

    final normalizedPrefix = coresDirPath.endsWith(Platform.pathSeparator)
        ? coresDirPath.toLowerCase()
        : '${coresDirPath.toLowerCase()}${Platform.pathSeparator}';
    final currentPid = pid;

    using((arena) {
      const maxPids = 4096;
      final pidsPtr = arena<Uint32>(maxPids);
      final bytesReturned = arena<Uint32>();
      if (enumFn(pidsPtr, maxPids * 4, bytesReturned) == 0) {
        return;
      }

      final count = bytesReturned.value ~/ 4;
      final pidList = pidsPtr.asTypedList(count);
      const bufChars = 1024;
      final pathBytes = arena<Uint16>(bufChars);
      final sizePtr = arena<Uint32>();

      for (var i = 0; i < count; i++) {
        final procId = pidList[i];
        if (procId == 0 || procId == currentPid) continue;

        final Win32Result(value: procHandle, error: _) = OpenProcess(
          PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE | SYNCHRONIZE,
          false,
          procId,
        );
        if (procHandle == HANDLE(nullptr) ||
            procHandle == INVALID_HANDLE_VALUE) {
          continue;
        }

        try {
          sizePtr.value = bufChars;
          final queried = QueryFullProcessImageName(
            procHandle,
            PROCESS_NAME_WIN32,
            PWSTR(pathBytes.cast<Utf16>()),
            sizePtr,
          );
          if (queried.value) {
            final fullPath =
                PCWSTR(pathBytes.cast<Utf16>()).toDartString().toLowerCase();
            if (fullPath.startsWith(normalizedPrefix)) {
              final slash = fullPath.lastIndexOf('\\');
              final exeName =
                  slash == -1 ? fullPath : fullPath.substring(slash + 1);
              if (_managedCoreNames.contains(exeName)) {
                TerminateProcess(procHandle, 1);
                WaitForSingleObject(procHandle, 1200);
              }
            }
          }
        } finally {
          CloseHandle(procHandle);
        }
      }
    });
  }
}
