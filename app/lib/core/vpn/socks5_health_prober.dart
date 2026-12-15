import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../constants/endpoint_constants.dart';

/// Probes live internet connectivity over a local SOCKS5 loopback proxy via
/// RFC 1928 domain-name tunneling (`ATYP=0x03`, i.e. remote DNS resolution
/// inside tunnel) + TLS + HTTPS 204 without leaking or using local DNS.
abstract final class Socks5HealthProber {
  static String? _lastFailureDiagnostic;

  /// Ephemeral, Zero-PII diagnostic reason for the most recent failed SOCKS5 probe.
  static String? get lastFailureDiagnostic => _lastFailureDiagnostic;

  static void clearLastFailureDiagnostic() {
    _lastFailureDiagnostic = null;
  }

  static String _socks5RepLabel(int rep) => switch (rep) {
        0x01 => 'general_failure',
        0x02 => 'not_allowed',
        0x03 => 'net_unreachable',
        0x04 => 'host_unreachable',
        0x05 => 'conn_refused',
        0x06 => 'ttl_expired',
        0x07 => 'cmd_unsupported',
        0x08 => 'atyp_unsupported',
        _ => 'unknown',
      };

  static String _describeException(Object err) {
    if (err is TimeoutException) return 'timeout';
    if (err is SocketException) {
      final code = err.osError?.errorCode;
      return code != null ? 'socket_err($code)' : 'socket_err';
    }
    if (err is HandshakeException) return 'tls_handshake_err';
    if (err is TlsException) return 'tls_err';
    return err.runtimeType.toString();
  }
  static Future<bool> waitForTcpPort({
    String host = '127.0.0.1',
    required int port,
    int hostTimeoutMs = 8000,
    FutureOr<bool> Function()? isProcessAlive,
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(Duration(milliseconds: hostTimeoutMs));
    while (DateTime.now().isBefore(deadline)) {
      if (isCancelled?.call() == true) return false;
      if (isProcessAlive != null && !(await isProcessAlive())) return false;
      try {
        final socket = await Socket.connect(
          host,
          port,
          timeout: const Duration(milliseconds: 350),
        );
        await socket.close();
        socket.destroy();
        return true;
      } on Object {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    return false;
  }

  static Future<bool> _isTcpPortOpenNow({
    required String host,
    required int port,
  }) async {
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 350),
      );
      await socket.close();
      socket.destroy();
      return true;
    } on Object {
      return false;
    }
  }

  /// Repeatedly probes SOCKS5 + HTTPS 204 until end-to-end tunnel traffic
  /// succeeds (since Aether binds its local TCP listener before `socks::serve`
  /// finishes tunnel validation) or the deadline / child exit / cancel fires.
  ///
  /// If the loopback SOCKS5 TCP port opened before `timeoutMs` and the core is
  /// still alive and listening when `timeoutMs` expires, grants at most one
  /// `tcpGraceExtensionMs` (+5000 ms by default) extension for the in-flight
  /// HTTP 204 check so a newly connected tunnel is not killed at the last
  /// second. Never extends if the TCP port never opened or the core exited.
  static Future<int?> waitForSocks5Ready({
    String socksHost = '127.0.0.1',
    required int socksPort,
    required int timeoutMs,
    int perAttemptTimeoutMs = 8000,
    int tcpGraceExtensionMs = 5000,
    List<String> probeUrls = EndpointConstants.healthProbeUrls,
    FutureOr<bool> Function()? isProcessAlive,
    bool Function()? isCancelled,
  }) async {
    _lastFailureDiagnostic = null;
    var deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    var graceExtended = false;

    // Wait briefly for the loopback TCP listener before running TLS+HTTP probes
    // so closed-port connection refused retries do not waste seconds per URL.
    if (socksHost == '127.0.0.1') {
      final tcpReady = await waitForTcpPort(
        host: socksHost,
        port: socksPort,
        hostTimeoutMs: timeoutMs,
        isProcessAlive: isProcessAlive,
        isCancelled: isCancelled,
      );
      if (!tcpReady) {
        _lastFailureDiagnostic ??= 'loopback_tcp_port_not_ready';
        return null;
      }
    }

    while (true) {
      if (isCancelled?.call() == true) return null;
      if (isProcessAlive != null && !(await isProcessAlive())) return null;
      var remainingMs = deadline.difference(DateTime.now()).inMilliseconds;
      if (remainingMs <= 0) {
        if (!graceExtended && tcpGraceExtensionMs > 0) {
          final stillListening = socksHost != '127.0.0.1' ||
              await _isTcpPortOpenNow(host: socksHost, port: socksPort);
          if (stillListening &&
              isCancelled?.call() != true &&
              (isProcessAlive == null || await isProcessAlive())) {
            graceExtended = true;
            deadline =
                DateTime.now().add(Duration(milliseconds: tcpGraceExtensionMs));
            remainingMs = tcpGraceExtensionMs;
          } else {
            break;
          }
        } else {
          break;
        }
      }

      final latency = await probeViaSocks5(
        socksHost: socksHost,
        socksPort: socksPort,
        probeUrls: probeUrls,
        timeoutMs: remainingMs < perAttemptTimeoutMs
            ? remainingMs
            : perAttemptTimeoutMs,
        isCancelled: isCancelled,
      );
      if (latency != null) {
        return latency;
      }
      if (isCancelled?.call() == true) return null;
      if (isProcessAlive != null && !(await isProcessAlive())) return null;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return null;
  }

  /// Verifies end-to-end HTTPS 204 connectivity directly through an active TUN
  /// interface (strictly bypassing any system proxy and enforcing strict TLS).
  static Future<int?> waitForTunDirect204Ready({
    required int timeoutMs,
    int perAttemptTimeoutMs = 4000,
    List<String> probeUrls = EndpointConstants.healthProbeUrls,
    Future<bool> Function()? isTunnelAlive,
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (DateTime.now().isBefore(deadline)) {
      if (isCancelled?.call() == true) return null;
      if (isTunnelAlive != null && !await isTunnelAlive()) return null;
      final remainingMs = deadline.difference(DateTime.now()).inMilliseconds;
      if (remainingMs <= 0) break;

      final latency = await probeTunDirect204(
        probeUrls: probeUrls,
        timeoutMs: remainingMs < perAttemptTimeoutMs
            ? remainingMs
            : perAttemptTimeoutMs,
        isCancelled: isCancelled,
      );
      if (latency != null) {
        return latency;
      }
      if (isCancelled?.call() == true) return null;
      if (isTunnelAlive != null && !await isTunnelAlive()) return null;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  /// Direct anycast Cloudflare Plain-HTTP 1-RTT Keep-Alive probe targets
  /// (`1.1.1.1:80` primary with `Host: cp.cloudflare.com`, zero DNS resolution,
  /// zero TLS handshake).
  static const List<({String host, int port, String hostHeader, String path})>
      warmHttp1RttTargets = <({
    String host,
    int port,
    String hostHeader,
    String path,
  })>[
    (
      host: '1.1.1.1',
      port: 80,
      hostHeader: 'cp.cloudflare.com',
      path: '/generate_204',
    ),
    (
      host: '104.16.132.229',
      port: 80,
      hostHeader: 'cp.cloudflare.com',
      path: '/generate_204',
    ),
  ];

  /// Measures pure 1-RTT Plain HTTP latency (`GET /generate_204` with
  /// `Connection: keep-alive` to `1.1.1.1:80`, `Host: cp.cloudflare.com`) over
  /// an already-established tunnel, strictly excluding TCP/SOCKS5/stream setup
  /// handshakes without any artificial division, with clean HTTPS fallback if
  /// port 80 is blocked.
  static Future<int?> measureWarmTunnelLatencyMs({
    int? socksPort,
    bool isTunMode = false,
  }) async {
    final http1Rtt = (!isTunMode && socksPort != null && socksPort > 0)
        ? await probeWarmHttp1RttViaSocks5(
            socksPort: socksPort,
            timeoutMs: 4000,
          )
        : await probeTunDirectHttp1Rtt(timeoutMs: 4000);
    if (http1Rtt != null) {
      return http1Rtt.clamp(1, 9999);
    }

    // Fallback to HTTPS probe only if Plain HTTP 1-RTT fails on all targets.
    Future<int?> runHttpsFallbackSample() {
      if (!isTunMode && socksPort != null && socksPort > 0) {
        return probeViaSocks5(
          socksPort: socksPort,
          probeUrls: const <String>['https://cp.cloudflare.com/generate_204'],
          timeoutMs: 3000,
        );
      }
      return probeTunDirect204(
        probeUrls: const <String>['https://cp.cloudflare.com/generate_204'],
        timeoutMs: 3000,
      );
    }

    final firstHttps = await runHttpsFallbackSample();
    final samples = <int>[?firstHttps];
    final secondHttps = await runHttpsFallbackSample();
    if (secondHttps != null) samples.add(secondHttps);
    if (samples.isEmpty) return null;
    if (samples.length > 1) {
      samples.removeAt(0);
    }
    final sum = samples.fold<int>(0, (a, b) => a + b);
    return (sum / samples.length).round().clamp(1, 9999);
  }

  /// Measures pure 1-RTT Plain HTTP (`GET /generate_204`, `Host: cp.cloudflare.com`,
  /// `Connection: keep-alive`) through a local SOCKS5 loopback listener on an
  /// already-warmed keep-alive socket.
  static Future<int?> probeWarmHttp1RttViaSocks5({
    String socksHost = '127.0.0.1',
    required int socksPort,
    List<({String host, int port, String hostHeader, String path})> targets =
        warmHttp1RttTargets,
    int timeoutMs = 4000,
    bool Function()? isCancelled,
  }) async {
    final activeTargets = targets.isEmpty ? warmHttp1RttTargets : targets;
    final perTargetMs =
        (timeoutMs ~/ activeTargets.length).clamp(1500, timeoutMs);
    for (final target in activeTargets) {
      if (isCancelled?.call() == true) return null;
      final outcome = await _probeSingleUrl(
        socksHost: socksHost,
        socksPort: socksPort,
        targetHost: target.host,
        targetPort: target.port,
        targetPath: target.path,
        hostHeader: target.hostHeader,
        useTls: false,
        pureHttpRttOnly: true,
        timeout: Duration(milliseconds: perTargetMs),
        isCancelled: isCancelled,
      );
      if (outcome.latencyMs != null) {
        return outcome.latencyMs;
      }
      if (outcome.localConnectFailed) {
        return null;
      }
    }
    return null;
  }

  /// Measures pure 1-RTT Plain HTTP directly through Windows TUN by connecting
  /// TCP to `1.1.1.1:80` (`Host: cp.cloudflare.com`) and timing a Keep-Alive
  /// `GET /generate_204 HTTP/1.1` strictly after socket & tunnel stream setup.
  static Future<int?> probeTunDirectHttp1Rtt({
    List<({String host, int port, String hostHeader, String path})> targets =
        warmHttp1RttTargets,
    int timeoutMs = 4000,
    bool Function()? isCancelled,
  }) async {
    final activeTargets = targets.isEmpty ? warmHttp1RttTargets : targets;
    final perTargetMs =
        (timeoutMs ~/ activeTargets.length).clamp(1500, timeoutMs);
    final timeout = Duration(milliseconds: perTargetMs);

    for (final target in activeTargets) {
      if (isCancelled?.call() == true) return null;
      RawSocket? socket;
      _RawSocketReader? reader;
      final deadline = DateTime.now().add(timeout);
      Duration remainingTimeout() {
        final rem = deadline.difference(DateTime.now());
        return rem.isNegative ? Duration.zero : rem;
      }

      try {
        final addr = InternetAddress.tryParse(target.host) ?? target.host;
        socket = await RawSocket.connect(addr, target.port, timeout: timeout);
        if (isCancelled?.call() == true) return null;
        reader = _RawSocketReader(socket);
        final rttMs = await _measureKeepAlive1RttOnReader(
          reader: reader,
          targetPath: target.path,
          hostHeader: target.hostHeader,
          remainingTimeout: remainingTimeout,
          isCancelled: isCancelled,
        );
        if (rttMs != null) {
          _lastFailureDiagnostic = null;
          return rttMs;
        }
      } on Object {
        // Try next direct IP target cleanly.
      } finally {
        await reader?.dispose();
        try {
          await socket?.close();
        } on Object {
          // Ignore close errors.
        }
      }
    }
    return null;
  }

  /// Sends a Keep-Alive `GET /generate_204 HTTP/1.1` warm-up on an already
  /// connected socket (completing any lazy remote TCP/VLESS/MASQUE handshake
  /// inside `sing-box` TUN or SOCKS5), then starts the [Stopwatch] strictly on
  /// the warmed keep-alive socket for a pure 1-RTT `GET /generate_204` -> `204`
  /// round trip. Falls back to the first post-connect HTTP RTT if the remote
  /// server closes after the first response.
  static Future<int?> _measureKeepAlive1RttOnReader({
    required _RawSocketReader reader,
    required String targetPath,
    required String hostHeader,
    required Duration Function() remainingTimeout,
    bool Function()? isCancelled,
  }) async {
    final reqBytes = latin1.encode(
      'GET $targetPath HTTP/1.1\r\n'
      'Host: $hostHeader\r\n'
      'User-Agent: AzadiVPN-Probe/1.0\r\n'
      'Connection: keep-alive\r\n\r\n',
    );

    // 1) Warm-up request: finishes any optimistic proxy/TUN remote SYN-ACK.
    final firstWatch = Stopwatch()..start();
    final firstSent = await reader.writeAll(
      reqBytes,
      remainingTimeout(),
      isCancelled: isCancelled,
    );
    if (!firstSent) return null;
    final firstResp = await reader.readHttpResponseHeaders(
      remainingTimeout(),
      isCancelled: isCancelled,
    );
    firstWatch.stop();
    if (firstResp == null || !_isSuccessHttpStatus(firstResp.statusCode)) {
      return null;
    }
    final firstMs =
        firstWatch.elapsedMilliseconds < 1 ? 1 : firstWatch.elapsedMilliseconds;

    // 2) Pure 1-RTT Keep-Alive measurement on the exact same open TCP socket.
    final rem = remainingTimeout();
    if (!firstResp.canKeepAlive ||
        reader.isClosed ||
        rem < const Duration(milliseconds: 250) ||
        isCancelled?.call() == true) {
      return firstMs;
    }

    final keepAliveWatch = Stopwatch()..start();
    final secondSent = await reader.writeAll(
      reqBytes,
      rem,
      isCancelled: isCancelled,
    );
    if (!secondSent) return firstMs;
    final secondLine = await reader.readStatusLine(
      remainingTimeout(),
      isCancelled: isCancelled,
    );
    keepAliveWatch.stop();
    if (secondLine == null) return firstMs;
    final secondMatch = RegExp(r'^HTTP/\d\.\d\s+(\d{3})').firstMatch(secondLine);
    final secondCode = int.tryParse(secondMatch?.group(1) ?? '');
    if (_isSuccessHttpStatus(secondCode)) {
      final elapsed = keepAliveWatch.elapsedMilliseconds;
      return elapsed < 1 ? 1 : elapsed;
    }
    return firstMs;
  }

  static bool _isSuccessHttpStatus(int? code) =>
      code == 204 || (code != null && code >= 200 && code < 300);

  static Future<int?> probeTunDirect204({
    List<String> probeUrls = EndpointConstants.healthProbeUrls,
    int timeoutMs = 4000,
    bool Function()? isCancelled,
  }) async {
    final urls =
        probeUrls.isEmpty ? EndpointConstants.healthProbeUrls : probeUrls;
    final splitMs = timeoutMs ~/ urls.length;
    final minAttemptMs = timeoutMs < 2500 ? timeoutMs : 2500;
    final perAttemptTimeout = Duration(
      milliseconds: splitMs.clamp(minAttemptMs, timeoutMs),
    );

    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = perAttemptTimeout;
    try {
      for (final rawUrl in urls) {
        if (isCancelled?.call() == true) return null;
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || uri.host.isEmpty) continue;
        final sw = Stopwatch()..start();
        try {
          final req = await client.getUrl(uri).timeout(perAttemptTimeout);
          req.headers.set(HttpHeaders.userAgentHeader, 'AzadiVPN-Probe/1.0');
          req.headers.set(HttpHeaders.connectionHeader, 'close');
          final resp = await req.close().timeout(perAttemptTimeout);
          await resp.drain<void>().catchError((Object _) {});
          sw.stop();
          if (resp.statusCode == 204 ||
              (resp.statusCode >= 200 && resp.statusCode < 300)) {
            return sw.elapsedMilliseconds < 1 ? 1 : sw.elapsedMilliseconds;
          }
        } on Object {
          // Try next probe URL cleanly.
        } finally {
          sw.stop();
        }
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<int?> probeViaSocks5({
    String socksHost = '127.0.0.1',
    required int socksPort,
    List<String> probeUrls = EndpointConstants.healthProbeUrls,
    int timeoutMs = EndpointConstants.healthProbeTimeoutMs,
    bool Function()? isCancelled,
  }) async {
    final urls =
        probeUrls.isEmpty ? EndpointConstants.healthProbeUrls : probeUrls;
    final splitMs = timeoutMs ~/ urls.length;
    final minAttemptMs = timeoutMs < 3500 ? timeoutMs : 3500;
    final perAttemptTimeout = Duration(
      milliseconds: splitMs.clamp(minAttemptMs, timeoutMs),
    );

    for (final rawUrl in urls) {
      if (isCancelled?.call() == true) return null;
      final uri = Uri.tryParse(rawUrl);
      if (uri == null || uri.host.isEmpty) continue;
      final port = uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);

      final outcome = await _probeSingleUrl(
        socksHost: socksHost,
        socksPort: socksPort,
        targetHost: uri.host,
        targetPort: port,
        targetPath: uri.path.isEmpty ? '/generate_204' : uri.path,
        useTls: uri.scheme == 'https',
        timeout: perAttemptTimeout,
        isCancelled: isCancelled,
      );
      if (outcome.latencyMs != null) {
        return outcome.latencyMs;
      }
      // If the local SOCKS5 listener itself refused/timed out, retrying other
      // probe URLs on the same dead loopback socket would only waste time.
      if (outcome.localConnectFailed) {
        return null;
      }
    }
    return null;
  }

  static Future<({int? latencyMs, bool localConnectFailed})> _probeSingleUrl({
    required String socksHost,
    required int socksPort,
    required String targetHost,
    required int targetPort,
    required String targetPath,
    String? hostHeader,
    required bool useTls,
    bool pureHttpRttOnly = false,
    required Duration timeout,
    bool Function()? isCancelled,
  }) async {
    RawSocket? rawSocket;
    RawSecureSocket? tlsSocket;
    _RawSocketReader? rawReader;
    _RawSocketReader? activeReader;
    final stopwatch = Stopwatch()..start();
    final deadline = DateTime.now().add(timeout);

    Duration remainingTimeout() {
      final rem = deadline.difference(DateTime.now());
      return rem.isNegative ? Duration.zero : rem;
    }

    try {
      try {
        rawSocket =
            await RawSocket.connect(socksHost, socksPort, timeout: timeout);
      } on Object catch (err) {
        _lastFailureDiagnostic =
            'tcp_connect($targetHost):${_describeException(err)}';
        return (latencyMs: null, localConnectFailed: true);
      }
      if (isCancelled?.call() == true) {
        return (latencyMs: null, localConnectFailed: false);
      }

      rawReader = _RawSocketReader(rawSocket);

      // SOCKS5 greeting: VER=5, NMETHODS=1, NO AUTH (0x00).
      final greetingSent = await rawReader.writeAll(
        const <int>[0x05, 0x01, 0x00],
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (!greetingSent) {
        _lastFailureDiagnostic = 'socks5_greeting_write_timeout($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }

      final methodReply = await rawReader.readExact(2, remainingTimeout(),
          isCancelled: isCancelled);
      if (methodReply == null ||
          methodReply[0] != 0x05 ||
          methodReply[1] != 0x00) {
        _lastFailureDiagnostic = methodReply == null
            ? 'socks5_greeting_timeout_or_eof($targetHost)'
            : 'socks5_method_rejected=0x${methodReply[1].toRadixString(16)}($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }

      // SOCKS5 CONNECT: use RFC 1928 ATYP=0x01 for IPv4 literals or ATYP=0x03
      // (remote domain resolution) for hostnames so local DNS is never leaked.
      final parsedIpv4 = InternetAddress.tryParse(targetHost);
      final List<int> connectReq;
      if (parsedIpv4 != null && parsedIpv4.type == InternetAddressType.IPv4) {
        connectReq = <int>[
          0x05,
          0x01,
          0x00,
          0x01,
          ...parsedIpv4.rawAddress,
          (targetPort >> 8) & 0xFF,
          targetPort & 0xFF,
        ];
      } else {
        final hostBytes = utf8.encode(targetHost);
        if (hostBytes.length > 255) {
          return (latencyMs: null, localConnectFailed: false);
        }
        connectReq = <int>[
          0x05,
          0x01,
          0x00,
          0x03,
          hostBytes.length,
          ...hostBytes,
          (targetPort >> 8) & 0xFF,
          targetPort & 0xFF,
        ];
      }
      final connectSent = await rawReader.writeAll(
        connectReq,
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (!connectSent) {
        _lastFailureDiagnostic = 'socks5_connect_write_timeout($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }

      final connectReplyHead = await rawReader.readExact(4, remainingTimeout(),
          isCancelled: isCancelled);
      if (connectReplyHead == null ||
          connectReplyHead[0] != 0x05 ||
          connectReplyHead[1] != 0x00) {
        if (connectReplyHead == null) {
          _lastFailureDiagnostic = 'socks5_connect_timeout_or_eof($targetHost)';
        } else {
          final rep = connectReplyHead[1];
          _lastFailureDiagnostic =
              'socks5_connect_rep=0x${rep.toRadixString(16).padLeft(2, '0')}(${_socks5RepLabel(rep)})[$targetHost]';
        }
        return (latencyMs: null, localConnectFailed: false);
      }

      final addrType = connectReplyHead[3];
      final extraBytes = switch (addrType) {
        0x01 => 4 + 2,
        0x04 => 16 + 2,
        0x03 => null,
        _ => -1,
      };
      if (extraBytes == -1) {
        _lastFailureDiagnostic =
            'socks5_invalid_bnd_atyp=0x${addrType.toRadixString(16)}($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }
      if (extraBytes != null) {
        if (await rawReader.readExact(extraBytes, remainingTimeout(),
                isCancelled: isCancelled) ==
            null) {
          _lastFailureDiagnostic = 'socks5_bind_addr_eof($targetHost)';
          return (latencyMs: null, localConnectFailed: false);
        }
      } else {
        final lenBuf = await rawReader.readExact(1, remainingTimeout(),
            isCancelled: isCancelled);
        if (lenBuf == null ||
            await rawReader.readExact(lenBuf[0] + 2, remainingTimeout(),
                    isCancelled: isCancelled) ==
                null) {
          _lastFailureDiagnostic = 'socks5_bind_domain_eof($targetHost)';
          return (latencyMs: null, localConnectFailed: false);
        }
      }

      if (useTls) {
        final sub = rawReader.detachForTlsUpgrade();
        rawReader = null;
        final rem = remainingTimeout();
        if (rem <= Duration.zero || isCancelled?.call() == true) {
          _lastFailureDiagnostic = 'tls_budget_exhausted($targetHost)';
          return (latencyMs: null, localConnectFailed: false);
        }
        try {
          tlsSocket = await RawSecureSocket.secure(
            rawSocket,
            subscription: sub,
            host: targetHost,
          ).timeout(rem);
        } on Object catch (err) {
          _lastFailureDiagnostic =
              'tls_handshake($targetHost):${_describeException(err)}';
          return (latencyMs: null, localConnectFailed: false);
        }
        if (isCancelled?.call() == true) {
          return (latencyMs: null, localConnectFailed: false);
        }
        activeReader = _RawSocketReader(tlsSocket);
      } else {
        activeReader = rawReader;
      }

      if (pureHttpRttOnly) {
        final keepAliveMs = await _measureKeepAlive1RttOnReader(
          reader: activeReader,
          targetPath: targetPath,
          hostHeader: hostHeader ?? targetHost,
          remainingTimeout: remainingTimeout,
          isCancelled: isCancelled,
        );
        stopwatch.stop();
        if (keepAliveMs != null) {
          _lastFailureDiagnostic = null;
          return (
            latencyMs: keepAliveMs,
            localConnectFailed: false,
          );
        }
        _lastFailureDiagnostic = 'http_keepalive_1rtt_failed($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }

      final req = 'GET $targetPath HTTP/1.1\r\n'
          'Host: ${hostHeader ?? targetHost}\r\n'
          'User-Agent: AzadiVPN-Probe/1.0\r\n'
          'Connection: close\r\n\r\n';
      final reqSent = await activeReader.writeAll(
        latin1.encode(req),
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (!reqSent) {
        _lastFailureDiagnostic = 'http_write_timeout($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }

      final line = await activeReader.readStatusLine(
        remainingTimeout(),
        isCancelled: isCancelled,
      );
      if (line == null) {
        _lastFailureDiagnostic = 'http_read_timeout_or_eof($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }
      final statusMatch = RegExp(r'^HTTP/\d\.\d\s+(\d{3})').firstMatch(line);
      if (statusMatch == null) {
        _lastFailureDiagnostic = 'http_malformed_status($targetHost)';
        return (latencyMs: null, localConnectFailed: false);
      }
      final statusCode = int.tryParse(statusMatch.group(1) ?? '');
      if (statusCode == 204 ||
          (statusCode != null && statusCode >= 200 && statusCode < 300)) {
        stopwatch.stop();
        _lastFailureDiagnostic = null;
        final elapsedMs = stopwatch.elapsedMilliseconds;
        return (
          latencyMs: elapsedMs < 1 ? 1 : elapsedMs,
          localConnectFailed: false,
        );
      }
      _lastFailureDiagnostic = 'http_status=${statusCode ?? -1}($targetHost)';
      return (latencyMs: null, localConnectFailed: false);
    } on Object catch (err) {
      _lastFailureDiagnostic =
          'probe_error($targetHost):${_describeException(err)}';
      return (latencyMs: null, localConnectFailed: false);
    } finally {
      stopwatch.stop();
      await activeReader?.dispose();
      await rawReader?.dispose();
      try {
        tlsSocket?.shutdown(SocketDirection.both);
      } on Object {
        // Ignore shutdown errors on closing socket.
      }
      try {
        await tlsSocket?.close();
      } on Object {
        // Ignore close errors.
      }
      try {
        await rawSocket?.close();
      } on Object {
        // Ignore close errors.
      }
    }
  }
}

class _RawSocketReader {
  _RawSocketReader(this._socket) {
    _socket.readEventsEnabled = true;
    _socket.writeEventsEnabled = false;
    _sub = _socket.listen(
      _onEvent,
      onError: (_) {
        _closed = true;
        _notifyWaiters();
      },
      onDone: () {
        _closed = true;
        _notifyWaiters();
      },
      cancelOnError: true,
    );
  }

  final RawSocket _socket;
  late StreamSubscription<RawSocketEvent> _sub;
  final List<int> _buffer = <int>[];
  bool _closed = false;
  bool _detached = false;
  Completer<void>? _eventSignal;

  bool get isClosed => _closed;

  void _onEvent(RawSocketEvent event) {
    if (event == RawSocketEvent.read) {
      final chunk = _socket.read();
      if (chunk != null && chunk.isNotEmpty) {
        _buffer.addAll(chunk);
      }
      _notifyWaiters();
    } else if (event == RawSocketEvent.write) {
      _socket.writeEventsEnabled = false;
      _notifyWaiters();
    } else if (event == RawSocketEvent.readClosed ||
        event == RawSocketEvent.closed) {
      _closed = true;
      _notifyWaiters();
    }
  }

  void _notifyWaiters() {
    final c = _eventSignal;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
    _eventSignal = null;
  }

  Future<bool> _waitForEvent(Duration timeout) async {
    if (timeout <= Duration.zero) return false;
    final c = _eventSignal ??= Completer<void>();
    try {
      await c.future.timeout(timeout);
      return true;
    } on TimeoutException {
      if (identical(_eventSignal, c)) {
        _eventSignal = null;
      }
      return false;
    }
  }

  Future<bool> writeAll(
    List<int> bytes,
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    var offset = 0;
    while (offset < bytes.length) {
      if (_closed || isCancelled?.call() == true) return false;
      final written = _socket.write(bytes, offset, bytes.length - offset);
      if (written > 0) {
        offset += written;
        continue;
      }
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return false;
      _socket.writeEventsEnabled = true;
      if (!await _waitForEvent(rem)) return false;
    }
    return true;
  }

  Future<Uint8List?> readExact(
    int count,
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_buffer.length < count) {
      final available = _socket.available();
      if (available > 0) {
        final chunk = _socket.read(available);
        if (chunk != null && chunk.isNotEmpty) {
          _buffer.addAll(chunk);
          continue;
        }
      }
      if (_closed || isCancelled?.call() == true) return null;
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return null;
      _socket.readEventsEnabled = true;
      if (!await _waitForEvent(rem)) return null;
    }
    final out = Uint8List.fromList(_buffer.sublist(0, count));
    _buffer.removeRange(0, count);
    return out;
  }

  Future<({int? statusCode, bool canKeepAlive})?> readHttpResponseHeaders(
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (isCancelled?.call() == true) return null;
      if (_buffer.isNotEmpty) {
        final text = latin1.decode(_buffer, allowInvalid: true);
        final headerEndIdx = text.indexOf('\r\n\r\n');
        if (headerEndIdx != -1) {
          final headerBlock = text.substring(0, headerEndIdx);
          _buffer.removeRange(0, headerEndIdx + 4);
          final lines = headerBlock.split('\r\n');
          final statusLine = lines.isNotEmpty ? lines.first : '';
          final match = RegExp(r'^HTTP/\d\.\d\s+(\d{3})').firstMatch(statusLine);
          final statusCode = int.tryParse(match?.group(1) ?? '');
          var canKeepAlive = true;
          var contentLength = 0;
          for (var i = 1; i < lines.length; i++) {
            final lower = lines[i].toLowerCase();
            if (lower.startsWith('connection:') && lower.contains('close')) {
              canKeepAlive = false;
            } else if (lower.startsWith('content-length:')) {
              contentLength =
                  int.tryParse(lines[i].substring('content-length:'.length).trim()) ??
                      0;
            }
          }
          if (contentLength > 0 && statusCode != 204) {
            final rem = deadline.difference(DateTime.now());
            final drained = await readExact(
              contentLength,
              rem.isNegative ? Duration.zero : rem,
              isCancelled: isCancelled,
            );
            if (drained == null) {
              canKeepAlive = false;
            }
          }
          return (statusCode: statusCode, canKeepAlive: canKeepAlive);
        }
        if (_closed) {
          final firstLine = text.split('\r\n').first;
          final match = RegExp(r'^HTTP/\d\.\d\s+(\d{3})').firstMatch(firstLine);
          final statusCode = int.tryParse(match?.group(1) ?? '');
          _buffer.clear();
          return (statusCode: statusCode, canKeepAlive: false);
        }
      } else if (_closed) {
        return null;
      }
      final available = _socket.available();
      if (available > 0) {
        final chunk = _socket.read(available);
        if (chunk != null && chunk.isNotEmpty) {
          _buffer.addAll(chunk);
          continue;
        }
      }
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return null;
      _socket.readEventsEnabled = true;
      if (!await _waitForEvent(rem)) return null;
    }
  }

  Future<String?> readStatusLine(
    Duration timeout, {
    bool Function()? isCancelled,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (isCancelled?.call() == true) return null;
      if (_buffer.isNotEmpty) {
        final text = latin1.decode(_buffer, allowInvalid: true);
        final idx = text.indexOf('\r\n');
        if (idx != -1) {
          return text.substring(0, idx);
        }
        if (_closed) {
          return text.split('\r\n').first;
        }
      } else if (_closed) {
        return null;
      }
      final available = _socket.available();
      if (available > 0) {
        final chunk = _socket.read(available);
        if (chunk != null && chunk.isNotEmpty) {
          _buffer.addAll(chunk);
          continue;
        }
      }
      final rem = deadline.difference(DateTime.now());
      if (rem <= Duration.zero) return null;
      _socket.readEventsEnabled = true;
      if (!await _waitForEvent(rem)) return null;
    }
  }

  StreamSubscription<RawSocketEvent> detachForTlsUpgrade() {
    _detached = true;
    _socket.readEventsEnabled = false;
    _socket.writeEventsEnabled = false;
    return _sub;
  }

  Future<void> dispose() async {
    _notifyWaiters();
    if (!_detached) {
      await _sub.cancel().catchError((Object _) {});
    }
  }
}
