package me.azadivpn.app.vpn

import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.Socket
import java.net.URL
import kotlin.math.max

/**
 * Verifies real encrypted egress through a candidate upstream core's local
 * SOCKS5 listener before committing the Android TUN interface to that engine.
 */
object HealthProber {
    private val defaultProbeUrls = listOf(
        "https://cp.cloudflare.com/generate_204",
        "https://www.gstatic.com/generate_204",
    )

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

    fun waitForSocks5Ready(
        host: String,
        port: Int,
        timeoutMs: Int,
        perAttemptTimeoutMs: Int = 4500,
        isProcessAlive: () -> Boolean,
        isCancelled: () -> Boolean,
    ): Int? {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            if (isCancelled() || !isProcessAlive()) {
                return null
            }
            val remaining = (deadline - System.currentTimeMillis()).toInt()
            if (remaining <= 0) break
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
            try {
                Thread.sleep(250)
            } catch (_: InterruptedException) {
                return null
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
        val proxy = Proxy(Proxy.Type.SOCKS, InetSocketAddress(host, port))
        val urls = if (probeUrls.isEmpty()) defaultProbeUrls else probeUrls
        val perAttemptTimeout = max(2500, timeoutMs / urls.size)

        for (rawUrl in urls) {
            if (isCancelled()) return null
            val startNs = System.nanoTime()
            var conn: HttpURLConnection? = null
            try {
                conn = (URL(rawUrl).openConnection(proxy) as HttpURLConnection).apply {
                    instanceFollowRedirects = false
                    useCaches = false
                    connectTimeout = perAttemptTimeout
                    readTimeout = perAttemptTimeout
                    requestMethod = "GET"
                    setRequestProperty("Connection", "close")
                }
                val code = conn.responseCode
                if (code == 204 || code in 200..299) {
                    val elapsedMs = ((System.nanoTime() - startNs) / 1_000_000L).toInt()
                    return max(1, elapsedMs)
                }
            } catch (_: Exception) {
                // Try the secondary 204 probe endpoint cleanly before failing this engine.
            } finally {
                conn?.disconnect()
            }
        }
        return null
    }
}
