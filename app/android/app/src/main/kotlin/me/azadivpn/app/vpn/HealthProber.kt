package me.azadivpn.app.vpn

import java.io.BufferedInputStream
import java.io.BufferedReader
import java.io.InputStream
import java.io.InputStreamReader
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.nio.charset.StandardCharsets
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import kotlin.math.max

/**
 * Verifies real encrypted egress through a candidate upstream core's local
 * SOCKS5 listener using RFC 1928 domain-name tunneling (`ATYP=0x03`, i.e.
 * `socks5h`) so probe domains are NEVER resolved via local system DNS before
 * committing the Android TUN interface to that engine.
 */
object HealthProber {
    private val defaultProbeUrls = listOf(
        "https://cp.cloudflare.com/generate_204",
        "https://www.gstatic.com/generate_204",
        "https://www.cloudflare.com/cdn-cgi/trace",
    )

    private val probeSocketLock = Any()

    @Volatile
    private var activeProbeSocket: Socket? = null

    @Volatile
    var lastFailureDiagnostic: String? = null
        private set

    fun clearLastFailureDiagnostic() {
        lastFailureDiagnostic = null
    }

    private fun socks5RepLabel(rep: Int): String = when (rep) {
        0x01 -> "general_failure"
        0x02 -> "not_allowed"
        0x03 -> "net_unreachable"
        0x04 -> "host_unreachable"
        0x05 -> "conn_refused"
        0x06 -> "ttl_expired"
        0x07 -> "cmd_unsupported"
        0x08 -> "atyp_unsupported"
        else -> "unknown"
    }

    fun cancelActiveProbe() {
        val socket = synchronized(probeSocketLock) {
            val current = activeProbeSocket
            activeProbeSocket = null
            current
        }
        try {
            socket?.close()
        } catch (_: Exception) {
        }
    }

    fun waitForTcpPort(
        host: String,
        port: Int,
        timeoutMs: Int,
        isProcessAlive: () -> Boolean,
        isCancelled: () -> Boolean,
    ): Boolean {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            if (isCancelled() || !isProcessAlive()) {
                return false
            }
            try {
                Socket().use { socket ->
                    socket.connect(InetSocketAddress(host, port), 350)
                    return true
                }
            } catch (_: Exception) {
                try {
                    Thread.sleep(200)
                } catch (_: InterruptedException) {
                    return false
                }
            }
        }
        return false
    }

    internal fun isTcpPortOpenNow(host: String, port: Int): Boolean {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), 350)
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    fun waitForSocks5Ready(
        host: String,
        port: Int,
        timeoutMs: Int,
        perAttemptTimeoutMs: Int = 8000,
        tcpGraceExtensionMs: Int = 5000,
        isProcessAlive: () -> Boolean,
        isCancelled: () -> Boolean,
    ): Int? {
        lastFailureDiagnostic = null
        var deadline = System.currentTimeMillis() + timeoutMs
        var graceExtended = false

        if (host == "127.0.0.1") {
            val tcpReady = waitForTcpPort(
                host = host,
                port = port,
                timeoutMs = timeoutMs,
                isProcessAlive = isProcessAlive,
                isCancelled = isCancelled,
            )
            if (!tcpReady) {
                lastFailureDiagnostic = "loopback_tcp_port_not_ready"
                return null
            }
        }

        while (true) {
            if (isCancelled() || !isProcessAlive()) {
                return null
            }
            var remaining = (deadline - System.currentTimeMillis()).toInt()
            if (remaining <= 0) {
                if (!graceExtended && tcpGraceExtensionMs > 0) {
                    val stillListening = host != "127.0.0.1" || isTcpPortOpenNow(host, port)
                    if (stillListening && !isCancelled() && isProcessAlive()) {
                        graceExtended = true
                        deadline = System.currentTimeMillis() + tcpGraceExtensionMs
                        remaining = tcpGraceExtensionMs
                    } else {
                        break
                    }
                } else {
                    break
                }
            }
            val latency = probeViaSocks5(
                host = host,
                port = port,
                timeoutMs = minOf(remaining, perAttemptTimeoutMs),
                isCancelled = isCancelled,
            )
            if (latency != null) {
                return latency
            }
            if (isCancelled() || !isProcessAlive()) {
                return null
            }
            val sleepMs = minOf(250L, max(0L, deadline - System.currentTimeMillis()))
            if (sleepMs > 0L) {
                try {
                    Thread.sleep(sleepMs)
                } catch (_: InterruptedException) {
                    return null
                }
            }
        }
        return null
    }

    fun probeViaSocks5(
        host: String,
        port: Int,
        probeUrls: List<String> = defaultProbeUrls,
        timeoutMs: Int = 7000,
        isCancelled: () -> Boolean = { false },
    ): Int? {
        val urls = if (probeUrls.isEmpty()) defaultProbeUrls else probeUrls
        val overallDeadline = System.currentTimeMillis() + max(1200, timeoutMs)

        for (index in urls.indices) {
            if (isCancelled()) return null
            val remainingMs = (overallDeadline - System.currentTimeMillis()).toInt()
            if (remainingMs <= 0) break
            val remainingUrls = urls.size - index
            val perUrlBudgetMs = max(1200, remainingMs / remainingUrls)

            val parsed = parseProbeTarget(urls[index]) ?: continue
            val latency = probeSingleTargetViaSocks5h(
                socksHost = host,
                socksPort = port,
                targetHost = parsed.host,
                targetPort = parsed.port,
                targetPath = parsed.path,
                useTls = parsed.useTls,
                timeoutMs = minOf(remainingMs, perUrlBudgetMs),
                isCancelled = isCancelled,
            )
            if (latency != null) {
                return latency
            }
        }
        return null
    }

    private data class ProbeTarget(
        val host: String,
        val port: Int,
        val path: String,
        val useTls: Boolean,
    )

    private fun parseProbeTarget(rawUrl: String): ProbeTarget? {
        return try {
            val uri = URI(rawUrl)
            val scheme = uri.scheme?.lowercase() ?: return null
            if (scheme != "https" && scheme != "http") return null
            val targetHost = uri.host?.trim().orEmpty()
            if (targetHost.isEmpty()) return null
            val targetPort = if (uri.port > 0) uri.port else if (scheme == "https") 443 else 80
            val rawPath = uri.rawPath?.ifEmpty { "/generate_204" } ?: "/generate_204"
            val path = if (uri.rawQuery.isNullOrEmpty()) rawPath else "$rawPath?${uri.rawQuery}"
            ProbeTarget(
                host = targetHost,
                port = targetPort,
                path = path,
                useTls = scheme == "https",
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun probeSingleTargetViaSocks5h(
        socksHost: String,
        socksPort: Int,
        targetHost: String,
        targetPort: Int,
        targetPath: String,
        useTls: Boolean,
        timeoutMs: Int,
        isCancelled: () -> Boolean,
    ): Int? {
        val hostBytes = targetHost.toByteArray(StandardCharsets.US_ASCII)
        if (hostBytes.isEmpty() || hostBytes.size > 255) return null

        val startNs = System.nanoTime()
        var rawSocket: Socket? = null
        var sslSocket: SSLSocket? = null

        try {
            if (isCancelled()) return null
            rawSocket = Socket().also { sock ->
                synchronized(probeSocketLock) {
                    activeProbeSocket = sock
                }
                sock.soTimeout = max(1200, timeoutMs)
                sock.connect(InetSocketAddress(socksHost, socksPort), minOf(max(800, timeoutMs), 1500))
            }
            if (isCancelled()) return null

            val rawOut = rawSocket.getOutputStream()
            val rawIn = BufferedInputStream(rawSocket.getInputStream())

            // RFC 1928 method negotiation: VER=5, NMETHODS=1, NO AUTH (0x00).
            rawOut.write(byteArrayOf(0x05, 0x01, 0x00))
            rawOut.flush()

            val methodReply = readExact(rawIn, 2) ?: run {
                lastFailureDiagnostic = "socks5_greeting_timeout_or_eof($targetHost)"
                return null
            }
            if (methodReply[0] != 0x05.toByte() || methodReply[1] != 0x00.toByte()) {
                lastFailureDiagnostic = "socks5_method_rejected=0x${methodReply[1].toInt().and(0xff).toString(16)}($targetHost)"
                return null
            }

            // RFC 1928 CONNECT with ATYP=0x03 (domain name resolved remotely inside tunnel).
            val connectReq = ByteArray(4 + 1 + hostBytes.size + 2)
            connectReq[0] = 0x05
            connectReq[1] = 0x01
            connectReq[2] = 0x00
            connectReq[3] = 0x03
            connectReq[4] = hostBytes.size.toByte()
            System.arraycopy(hostBytes, 0, connectReq, 5, hostBytes.size)
            connectReq[5 + hostBytes.size] = ((targetPort ushr 8) and 0xFF).toByte()
            connectReq[6 + hostBytes.size] = (targetPort and 0xFF).toByte()
            rawOut.write(connectReq)
            rawOut.flush()

            val replyHead = readExact(rawIn, 4) ?: run {
                lastFailureDiagnostic = "socks5_connect_timeout_or_eof($targetHost)"
                return null
            }
            if (replyHead[0] != 0x05.toByte() || replyHead[1] != 0x00.toByte()) {
                val rep = replyHead[1].toInt() and 0xFF
                lastFailureDiagnostic = "socks5_connect_rep=0x${rep.toString(16).padStart(2, '0')}(${socks5RepLabel(rep)})[$targetHost]"
                return null
            }

            when (replyHead[3].toInt() and 0xFF) {
                0x01 -> readExact(rawIn, 4 + 2) ?: run {
                    lastFailureDiagnostic = "socks5_bind_ipv4_eof($targetHost)"
                    return null
                }
                0x04 -> readExact(rawIn, 16 + 2) ?: run {
                    lastFailureDiagnostic = "socks5_bind_ipv6_eof($targetHost)"
                    return null
                }
                0x03 -> {
                    val lenBuf = readExact(rawIn, 1) ?: run {
                        lastFailureDiagnostic = "socks5_bind_len_eof($targetHost)"
                        return null
                    }
                    val domainLen = lenBuf[0].toInt() and 0xFF
                    readExact(rawIn, domainLen + 2) ?: run {
                        lastFailureDiagnostic = "socks5_bind_domain_eof($targetHost)"
                        return null
                    }
                }
                else -> {
                    lastFailureDiagnostic = "socks5_invalid_bnd_atyp($targetHost)"
                    return null
                }
            }

            if (isCancelled()) return null

            val transportSocket: Socket = if (useTls) {
                val factory = SSLSocketFactory.getDefault() as SSLSocketFactory
                val tls = (factory.createSocket(rawSocket, targetHost, targetPort, true) as SSLSocket).apply {
                    soTimeout = max(1200, timeoutMs)
                    val params = sslParameters
                    params.serverNames = listOf(SNIHostName(targetHost))
                    sslParameters = params
                }
                sslSocket = tls
                synchronized(probeSocketLock) {
                    activeProbeSocket = tls
                }
                tls.startHandshake()
                val verified = HttpsURLConnection.getDefaultHostnameVerifier()
                    .verify(targetHost, tls.session)
                if (!verified) {
                    lastFailureDiagnostic = "tls_hostname_mismatch($targetHost)"
                    return null
                }
                tls
            } else {
                rawSocket
            }

            val req = buildString {
                append("GET ").append(targetPath).append(" HTTP/1.1\r\n")
                append("Host: ").append(targetHost).append("\r\n")
                append("User-Agent: AzadiVPN-Probe/1.0\r\n")
                append("Connection: close\r\n\r\n")
            }
            val out = transportSocket.getOutputStream()
            out.write(req.toByteArray(StandardCharsets.US_ASCII))
            out.flush()

            val statusLine = BufferedReader(
                InputStreamReader(transportSocket.getInputStream(), StandardCharsets.US_ASCII),
            ).readLine() ?: run {
                lastFailureDiagnostic = "http_eof_or_timeout($targetHost)"
                return null
            }

            val match = HTTP_STATUS_REGEX.find(statusLine) ?: run {
                lastFailureDiagnostic = "http_malformed_status($targetHost)"
                return null
            }
            val code = match.groupValues.getOrNull(1)?.toIntOrNull() ?: run {
                lastFailureDiagnostic = "http_missing_code($targetHost)"
                return null
            }
            if (code == 204 || code in 200..299) {
                val elapsedMs = ((System.nanoTime() - startNs) / 1_000_000L).toInt()
                lastFailureDiagnostic = null
                return max(1, elapsedMs)
            }
            lastFailureDiagnostic = "http_status=$code($targetHost)"
            return null
        } catch (ex: Exception) {
            val rawName = ex.javaClass.simpleName
            val scrubbedMsg = scrubDiagnosticText(ex.message.orEmpty())
            lastFailureDiagnostic = if (scrubbedMsg.isNotEmpty()) {
                "probe_${rawName}($targetHost): $scrubbedMsg"
            } else {
                "probe_${rawName}($targetHost)"
            }
            return null
        } finally {
            synchronized(probeSocketLock) {
                if (activeProbeSocket === sslSocket || activeProbeSocket === rawSocket) {
                    activeProbeSocket = null
                }
            }
            try {
                sslSocket?.close()
            } catch (_: Exception) {
            }
            try {
                rawSocket?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun readExact(input: InputStream, count: Int): ByteArray? {
        val buf = ByteArray(count)
        var offset = 0
        while (offset < count) {
            val read = input.read(buf, offset, count - offset)
            if (read <= 0) return null
            offset += read
        }
        return buf
    }

    private val HTTP_STATUS_REGEX = Regex("^HTTP/\\d\\.\\d\\s+(\\d{3})")
}
