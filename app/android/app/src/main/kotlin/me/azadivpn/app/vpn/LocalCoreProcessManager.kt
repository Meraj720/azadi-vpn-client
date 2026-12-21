package me.azadivpn.app.vpn

import android.content.Context
import android.os.Build
import android.util.Log
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.nio.charset.StandardCharsets
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.SNIHostName
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

data class AetherStartOptions(
    val engineKey: String,
    val preferredSocksPort: Int,
    val connectTimeoutMs: Int,
    val probeTimeoutMs: Int,
    val aetherProtocol: String = "masque_auto",
    val exitCountryCode: String = "auto",
    val scanMode: String = "turbo",
    val dpiNoise: String = "firewall",
    val tlsFragmentEnabled: Boolean = false,
    val tlsFragmentSize: String = "8-16",
    val tlsFragmentDelay: String = "2-10",
    val echEnabled: Boolean = false,
    val ipPreference: String = "v4",
    val upstreamProxyUrl: String = "",
    val preferredMasqueVariant: String = "quic",
    val forceGatewayRescan: Boolean = false,
    val masqueSni: String = "android.chat.openai.com,openai.com,chatgpt.com,grok.com,nodejs.org,hubspot.com",
    val enableQuicV2Opener: Boolean = true,
    val enableH2Fallback: Boolean = true,
    val enableNoize: Boolean = true,
    val quickReconnect: Boolean = true,
    val cleanWarpEndpoint: String? = null,
)

data class CoreProcessStartResult(
    val latencyMs: Int,
    val socksPort: Int,
    val activeVariant: String?,
)

internal fun findAvailableLoopbackPort(
    preferredPort: Int,
    exclude: Set<Int> = emptySet(),
): Int {
    val safePreferred = preferredPort.coerceIn(1024, 65535)
    for (offset in 0..24) {
        val candidate = safePreferred + offset
        if (candidate > 65535 || exclude.contains(candidate)) continue
        try {
            ServerSocket(candidate, 1, InetAddress.getByName("127.0.0.1")).use {
                return candidate
            }
        } catch (_: Exception) {
        }
    }
    return try {
        ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { sock ->
            val p = sock.localPort
            if (!exclude.contains(p) && p in 1024..65535) p else safePreferred
        }
    } catch (_: Exception) {
        safePreferred
    }
}

internal fun scrubDiagnosticText(raw: String): String {
    if (raw.isBlank()) return ""
    var cleaned = raw
        .replace(Regex("/data/user/\\d+/[^\\s\"'<>]+"), "<APP_DIR>")
        .replace(Regex("/(?:Users|home)/[^/\\s\"'<>]+"), "<USER_HOME>")
        .replace(Regex("\\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\b"), "<UUID>")
        .replace(Regex("https?://[^\\s\"'<>]+", RegexOption.IGNORE_CASE), "<URL>")
        .replace(Regex("\\b\\d{1,3}(?:\\.\\d{1,3}){3}\\b"), "<IP>")
        .replace(Regex("(?<![A-Za-z0-9_])(?:[0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}(?![A-Za-z0-9_])"), "<IP>")
        .trim()
    if (cleaned.length > 220) {
        cleaned = cleaned.takeLast(220)
    }
    return cleaned
}

/**
 * Manages W^X-compliant child processes (`libaether.so`) unpacked into
 * `applicationInfo.nativeLibraryDir`.
 */
class LocalCoreProcessManager(private val context: Context) {
    companion object {
        private const val TAG = "AzadiCore"
        private const val PREFS_NAME = "azadi_core_hints"
        private const val KEY_PREFERRED_MASQUE_VARIANT = "preferred_masque_variant"

        private val FRAGMENT_RANGE_RE = Regex("^\\d{1,4}(-\\d{1,4})?$")
        private val SNI_HOST_TOKEN_RE = Regex("^[A-Za-z0-9](?:[A-Za-z0-9_-]{0,61}[A-Za-z0-9])?(?:\\.[A-Za-z0-9](?:[A-Za-z0-9_-]{0,61}[A-Za-z0-9])?)*$")
        private val ALLOWED_SCAN_MODES = setOf("turbo", "balanced", "thorough", "verified", "ironclad")
        private val ALLOWED_NOISE_PROFILES = setOf("off", "light", "firewall", "balanced", "gfw", "aggressive")
        private const val DEFAULT_MASQUE_SNI_LIST = "android.chat.openai.com,openai.com,chatgpt.com,grok.com,nodejs.org,hubspot.com"

        internal fun pickPreferredWorkingSni(
            rawSniCsv: String,
            gatewayHost: String = "162.159.198.2",
            gatewayPort: Int = 443,
            timeoutMs: Long = 3500L,
            isCancelled: () -> Boolean = { false },
        ): String {
            val normalized = sanitizeMasqueSniList(rawSniCsv)
            val candidates = normalized.split(',').take(8)
            if (candidates.size <= 1 || isCancelled()) return normalized

            val pool = Executors.newFixedThreadPool(candidates.size)
            val winners = arrayOfNulls<Boolean>(candidates.size)
            val lock = Object()
            var settled = 0
            val doneLatch = CountDownLatch(1)
            val factory = SSLSocketFactory.getDefault() as SSLSocketFactory

            for ((idx, sni) in candidates.withIndex()) {
                pool.execute {
                    if (isCancelled()) {
                        doneLatch.countDown()
                        return@execute
                    }
                    var ok = false
                    var raw: Socket? = null
                    var tls: SSLSocket? = null
                    try {
                        raw = Socket().apply {
                            soTimeout = 2500
                            connect(InetSocketAddress(gatewayHost, gatewayPort), 2500)
                        }
                        if (isCancelled()) return@execute
                        tls = (factory.createSocket(raw, gatewayHost, gatewayPort, true) as SSLSocket).apply {
                            soTimeout = 2500
                            val params = sslParameters
                            params.serverNames = listOf(SNIHostName(sni))
                            sslParameters = params
                        }
                        tls.startHandshake()
                        ok = true
                    } catch (_: Exception) {
                        ok = false
                    } finally {
                        try { tls?.close() } catch (_: Exception) {}
                        try { raw?.close() } catch (_: Exception) {}
                    }
                    synchronized(lock) {
                        winners[idx] = ok
                        settled++
                        var firstIdx = 0
                        while (firstIdx < candidates.size && winners[firstIdx] == false) {
                            firstIdx++
                        }
                        if ((firstIdx < candidates.size && winners[firstIdx] == true) ||
                            settled >= candidates.size
                        ) {
                            doneLatch.countDown()
                        }
                    }
                }
            }

            try {
                val deadline = System.currentTimeMillis() + timeoutMs
                while (System.currentTimeMillis() < deadline && !isCancelled()) {
                    if (doneLatch.await(50, TimeUnit.MILLISECONDS)) {
                        break
                    }
                }
            } catch (_: InterruptedException) {
            } finally {
                pool.shutdownNow()
            }

            if (isCancelled()) return normalized
            synchronized(lock) {
                for (i in candidates.indices) {
                    if (winners[i] == true) return candidates[i]
                }
            }
            return normalized
        }

        internal fun sanitizeMasqueSniList(raw: String): String {
            val trimmed = raw.trim()
            if (trimmed.isEmpty() || trimmed.length > 512) return DEFAULT_MASQUE_SNI_LIST
            val validTokens = mutableListOf<String>()
            for (seg in trimmed.split(',')) {
                val token = seg.trim()
                if (token.isEmpty() || token.length > 253 || token.any(Char::isWhitespace) || !SNI_HOST_TOKEN_RE.matches(token)) {
                    return DEFAULT_MASQUE_SNI_LIST
                }
                if (!validTokens.contains(token)) {
                    validTokens.add(token)
                }
            }
            return if (validTokens.isEmpty()) DEFAULT_MASQUE_SNI_LIST else validTokens.joinToString(",")
        }
    }

    private val processLock = Any()
    private var activeProcess: Process? = null

    @Volatile
    var lastDiagnostic: String? = null
        private set

    private val hintsPrefs by lazy {
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    }

    @Volatile
    private var preferredMasqueVariant: String = loadPreferredMasqueVariant()

    private val workRoot: File
        get() = File(context.filesDir, "vpn_cores").apply { mkdirs() }

    private val tmpRoot: File
        get() = File(workRoot, "tmp").apply { mkdirs() }

    fun binaryFile(soName: String): File =
        File(context.applicationInfo.nativeLibraryDir, soName)

    fun hasBinary(soName: String): Boolean = binaryFile(soName).isFile

    fun clearLastDiagnostic() {
        lastDiagnostic = null
    }

    fun hasLastConnCache(): Boolean {
        val files = workRoot.listFiles() ?: return false
        return files.any { file ->
            val lower = file.name.lowercase()
            file.isFile &&
                lower.startsWith("aether-") &&
                lower.endsWith("-lastconn.toml") &&
                file.length() > 0L
        }
    }

    fun invalidateLastConnCache(): Int {
        val files = workRoot.listFiles() ?: return 0
        var deleted = 0
        for (file in files) {
            val lower = file.name.lowercase()
            if (file.isFile && lower.startsWith("aether-") && lower.endsWith("-lastconn.toml")) {
                if (file.delete()) {
                    deleted++
                }
            }
        }
        return deleted
    }

    fun startCore(
        options: AetherStartOptions,
        isCancelled: () -> Boolean,
        onStageUpdate: ((String) -> Unit)? = null,
        onWarpStageUpdate: ((String) -> Unit)? = null,
        onDiagnosticLog: ((String) -> Unit)? = null,
    ): CoreProcessStartResult? {
        lastDiagnostic = null
        val variants = buildVariantChain(options)
        val hasWarmCache = hasLastConnCache()
        val effectiveOptions = if (options.engineKey == "aether_wg" || options.aetherProtocol == "wireguard") {
            options
        } else {
            val pickedSni = pickPreferredWorkingSni(
                rawSniCsv = options.masqueSni,
                isCancelled = isCancelled,
            )
            if (isCancelled()) return null
            if (pickedSni != options.masqueSni) {
                onDiagnosticLog?.invoke("Selected working MASQUE SNI: $pickedSni")
                options.copy(masqueSni = pickedSni)
            } else {
                options
            }
        }

        for ((index, variant) in variants.withIndex()) {
            if (isCancelled()) return null

            val stageLabel = describeVariantStage(effectiveOptions, variant)
            onStageUpdate?.invoke(stageLabel)
            val isWarmQuickAttempt = effectiveOptions.quickReconnect &&
                !effectiveOptions.forceGatewayRescan &&
                hasWarmCache &&
                variant != "h2_frag"
            onWarpStageUpdate?.invoke(
                if (isWarmQuickAttempt) "quick_reconnecting" else "scanning_endpoints",
            )

            val waitBudgetMs = resolveVariantWaitBudgetMs(
                options = effectiveOptions,
                variant = variant,
                isWarmQuickAttempt = isWarmQuickAttempt,
            )
            val activeSocksPort = findAvailableLoopbackPort(effectiveOptions.preferredSocksPort)
            Log.i(TAG, "attempt engine=${effectiveOptions.engineKey} variant=$variant index=$index/${variants.size}")
            onDiagnosticLog?.invoke("Trying $stageLabel [$variant] on port $activeSocksPort...")

            val attempt = startSingleAttempt(
                options = effectiveOptions,
                variant = variant,
                socksPort = activeSocksPort,
                waitTimeoutMs = waitBudgetMs,
                isWarmQuickAttempt = isWarmQuickAttempt,
                isCancelled = isCancelled,
                onDiagnosticLog = onDiagnosticLog,
            )
            if (attempt != null) {
                if (effectiveOptions.engineKey == "aether_masque" &&
                    effectiveOptions.aetherProtocol in setOf("masque_auto", "gool", "mim")
                ) {
                    val normalizedHint = if (variant == "mim_h2") "h2" else variant
                    savePreferredMasqueVariant(normalizedHint)
                }
                Log.i(TAG, "ready engine=${effectiveOptions.engineKey} variant=$variant latency_ms=${attempt.latencyMs}")
                return attempt
            }
            Log.w(TAG, "failed engine=${effectiveOptions.engineKey} variant=$variant")
        }
        return null
    }

    private fun buildVariantChain(options: AetherStartOptions): List<String> {
        val effProto = when {
            options.engineKey == "aether_wg" || options.aetherProtocol == "wireguard" ->
                return listOf("default")
            options.aetherProtocol == "gool" -> "masque_auto"
            else -> options.aetherProtocol
        }
        val autoMasque = options.engineKey == "aether_masque" &&
            effProto in setOf("masque_auto", "mim")

        val pref = options.preferredMasqueVariant.takeIf { it in setOf("quic", "h2", "h2_frag") }
            ?: if (options.forceGatewayRescan) "quic" else preferredMasqueVariant

        if (!options.enableH2Fallback) {
            return listOf("quic")
        }
        if (autoMasque && effProto == "mim") {
            return if (pref == "h2") listOf("h2", "quic") else listOf("quic", "h2")
        }
        if (autoMasque) {
            val hasIdentity = File(workRoot, "aether-masque.toml").isFile
            return when (pref) {
                "h2" -> listOf("h2", "h2_frag", "quic")
                // Only start directly with fragmented TLS after an identity file already exists,
                // avoiding TLS fragmentation stalls against WARP registration APIs on cold start.
                "h2_frag" -> if (hasIdentity) listOf("h2_frag", "h2", "quic") else listOf("h2", "h2_frag", "quic")
                else -> listOf("quic", "h2", "h2_frag")
            }
        }
        if (effProto == "masque_h2") {
            return listOf("h2")
        }
        return listOf("quic")
    }

    private fun describeVariantStage(options: AetherStartOptions, variant: String): String {
        if (options.engineKey == "aether_wg" || options.aetherProtocol == "wireguard") {
            return "Aether WireGuard"
        }
        if (variant == "mim_h2") return "Aether MiM H2"
        return when (options.aetherProtocol) {
            "mim" -> if (variant == "quic") "Aether MiM" else "Aether MiM (H2)"
            "masque_h3" -> "Aether MASQUE H3"
            "masque_h2" -> "Aether MASQUE H2"
            else -> when (variant) {
                "h2" -> "Aether MASQUE (HTTP/2)"
                "h2_frag" -> "Aether MASQUE (HTTP/2+Frag)"
                else -> "Aether MASQUE"
            }
        }
    }

    private fun resolveVariantWaitBudgetMs(
        options: AetherStartOptions,
        variant: String,
        isWarmQuickAttempt: Boolean,
    ): Int {
        if (options.aetherProtocol == "mim") {
            return 40000
        }
        if (options.engineKey == "aether_wg" || options.aetherProtocol == "wireguard") {
            return options.connectTimeoutMs.coerceIn(12000, 32000)
        }
        if (variant == "quic" &&
            options.enableH2Fallback &&
            options.aetherProtocol in setOf("masque_auto", "gool")
        ) {
            return if (isWarmQuickAttempt) 4500 else 9000
        }
        return when (variant) {
            "h2_frag" -> 40000
            "h2" -> 35000
            else -> 30000
        }
    }

    private fun loadPreferredMasqueVariant(): String {
        val saved = hintsPrefs.getString(KEY_PREFERRED_MASQUE_VARIANT, "quic") ?: "quic"
        return when (saved) {
            "h2", "h2_frag", "quic" -> saved
            else -> "quic"
        }
    }

    private fun savePreferredMasqueVariant(variant: String) {
        preferredMasqueVariant = variant
        hintsPrefs.edit().putString(KEY_PREFERRED_MASQUE_VARIANT, variant).apply()
    }

    private fun startSingleAttempt(
        options: AetherStartOptions,
        variant: String,
        socksPort: Int,
        waitTimeoutMs: Int,
        isWarmQuickAttempt: Boolean,
        isCancelled: () -> Boolean,
        onDiagnosticLog: ((String) -> Unit)?,
    ): CoreProcessStartResult? {
        stopActiveProcess()

        val cmdEnv = buildCommandAndEnv(
            options = options,
            variant = variant,
            socksPort = socksPort,
            isWarmQuickAttempt = isWarmQuickAttempt,
        ) ?: run {
            val diag = "${options.engineKey} [$variant] unavailable (SDK < 29 or libaether.so missing)"
            lastDiagnostic = diag
            onDiagnosticLog?.invoke(diag)
            return null
        }
        val (command, extraEnv) = cmdEnv

        val nativeDir = binaryFile("libaether.so").parentFile?.absolutePath
            ?: context.applicationInfo.nativeLibraryDir
        val pb = ProcessBuilder(command).apply {
            directory(workRoot)
            redirectErrorStream(true)
            environment().apply {
                put("HOME", workRoot.absolutePath)
                put("TMPDIR", tmpRoot.absolutePath)
                put("XDG_CONFIG_HOME", workRoot.absolutePath)
                put("LD_LIBRARY_PATH", nativeDir)
                caCertDirectories()?.let { put("SSL_CERT_DIR", it) }
                putAll(extraEnv)
            }
        }

        val proc = pb.start()
        synchronized(processLock) {
            activeProcess = proc
        }

        // Ephemeral in-memory ring buffer of last 8 scrubbed stderr/stdout lines (zero disk logs).
        val stderrTail = Collections.synchronizedList(mutableListOf<String>())
        val socksListeningLatch = CountDownLatch(1)
        Thread {
            try {
                BufferedReader(InputStreamReader(proc.inputStream, StandardCharsets.UTF_8)).use { reader ->
                    while (true) {
                        val line = reader.readLine() ?: break
                        if (line.contains("socks5 server listening")) {
                            socksListeningLatch.countDown()
                        }
                        val scrubbed = scrubDiagnosticText(line)
                        if (scrubbed.isEmpty()) continue
                        synchronized(stderrTail) {
                            stderrTail.add(scrubbed)
                            if (stderrTail.size > 8) {
                                stderrTail.removeAt(0)
                            }
                        }
                    }
                }
            } catch (_: Exception) {
            } finally {
                socksListeningLatch.countDown()
            }
        }.apply {
            name = "azadi-core-drain"
            isDaemon = true
            start()
        }

        // Phase 1: Wait up to scanBudgetMs (9s cold / 4.5s warm for auto-MASQUE QUIC,
        // or 30-40s cold / 4.5s warm for H2) for Aether's internal scan + validation to
        // announce `socks5 server listening`.
        val scanBudgetMs = if (isWarmQuickAttempt && options.connectTimeoutMs <= 20000) {
            options.connectTimeoutMs.coerceIn(4500, waitTimeoutMs)
        } else {
            waitTimeoutMs
        }
        var socksReady = false
        val scanDeadline = System.currentTimeMillis() + scanBudgetMs
        while (System.currentTimeMillis() < scanDeadline) {
            if (isCancelled() || !isProcessAlive(proc)) break
            if (socksListeningLatch.await(250, TimeUnit.MILLISECONDS)) {
                socksReady = isProcessAlive(proc)
                break
            }
            if (HealthProber.isTcpPortOpenNow("127.0.0.1", socksPort)) {
                socksReady = true
                break
            }
        }
        if (!socksReady && !isCancelled() && isProcessAlive(proc)) {
            socksReady = HealthProber.isTcpPortOpenNow("127.0.0.1", socksPort)
        }

        // Phase 2: Give HealthProber its OWN fresh verification window ONLY when Aether
        // actually opened its local SOCKS5 listener (so a UDP-blocked QUIC timeout fails
        // fast in ~8-9s and immediately falls back to H2 instead of waiting 10s more).
        val isFastFailoverQuic = variant == "quic" &&
            options.enableH2Fallback &&
            options.aetherProtocol in setOf("masque_auto", "gool")
        val latencyMs = if (socksReady && !isCancelled() && isProcessAlive(proc)) {
            val verifyBudgetMs = if (isFastFailoverQuic) {
                4500
            } else if (isWarmQuickAttempt && options.connectTimeoutMs <= 20000) {
                options.connectTimeoutMs.coerceIn(4500, 10000)
            } else {
                10000
            }
            HealthProber.waitForSocks5Ready(
                host = "127.0.0.1",
                port = socksPort,
                timeoutMs = verifyBudgetMs,
                perAttemptTimeoutMs = if (isFastFailoverQuic) {
                    3500
                } else {
                    options.probeTimeoutMs.coerceIn(7000, 9000)
                },
                tcpGraceExtensionMs = if (isFastFailoverQuic) 0 else 5000,
                isProcessAlive = { isProcessAlive(proc) },
                isCancelled = isCancelled,
            )
        } else {
            null
        }
        if (latencyMs == null || isCancelled() || !isProcessAlive(proc)) {
            val exited = !isProcessAlive(proc)
            if (!isCancelled()) {
                val exitLabel = if (exited) {
                    try {
                        proc.exitValue().toString()
                    } catch (_: Exception) {
                        "-1"
                    }
                } else {
                    "timeout(${waitTimeoutMs}ms)"
                }
                val lastErr = synchronized(stderrTail) {
                    stderrTail.lastOrNull() ?: "no stderr output"
                }
                val probeErr = HealthProber.lastFailureDiagnostic?.let { " | probe=$it" } ?: ""
                val summary = summarizeSafeCmd(command)
                val diag = "${describeVariantStage(options, variant)} [$variant] failed | cmd=[$summary] | exitCode=$exitLabel$probeErr | stderr=$lastErr"
                lastDiagnostic = diag
                onDiagnosticLog?.invoke(diag)
                Log.w(TAG, diag)
            }
            stopActiveProcess()
            return null
        }

        return CoreProcessStartResult(
            latencyMs = latencyMs,
            socksPort = socksPort,
            activeVariant = variant,
        )
    }

    fun isActiveProcessAlive(): Boolean {
        val proc = synchronized(processLock) { activeProcess } ?: return false
        return isProcessAlive(proc)
    }

    /**
     * Blocks until the active child core process terminates (0 CPU wakeups while running).
     * Returns the process exit code, or null if no active process is tracked.
     */
    fun waitForActiveProcessExit(): Int? {
        val proc = synchronized(processLock) { activeProcess } ?: return null
        return proc.waitFor()
    }

    fun stopActiveProcess() {
        HealthProber.cancelActiveProbe()
        val proc = synchronized(processLock) {
            val current = activeProcess
            activeProcess = null
            current
        } ?: return

        try {
            proc.destroy()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                if (!proc.waitFor(200, TimeUnit.MILLISECONDS)) {
                    proc.destroyForcibly()
                }
            } else {
                Thread.sleep(120)
                if (isProcessAlive(proc)) {
                    proc.destroyForcibly()
                }
            }
        } catch (_: Exception) {
            try {
                proc.destroyForcibly()
            } catch (_: Exception) {
            }
        }
    }

    private fun buildCommandAndEnv(
        options: AetherStartOptions,
        variant: String,
        socksPort: Int,
        isWarmQuickAttempt: Boolean,
    ): Pair<List<String>, Map<String, String>>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !hasBinary("libaether.so")) {
            return null
        }

        val cleanEp = options.cleanWarpEndpoint?.trim()?.takeIf {
            it.isNotEmpty() && !it.any(Char::isWhitespace) && it.contains(':')
        }

        val effProto = when {
            options.engineKey == "aether_wg" -> "wireguard"
            options.aetherProtocol == "gool" -> "masque_auto"
            variant == "mim_h2" -> "mim"
            else -> options.aetherProtocol
        }

        val isWireguard = effProto == "wireguard"
        val useH2 = !isWireguard &&
            options.enableH2Fallback &&
            (variant != "quic" || effProto == "masque_h2")
        val useFragment = !isWireguard && (options.tlsFragmentEnabled || variant == "h2_frag")
        val fragSize = options.tlsFragmentSize.trim().takeIf { FRAGMENT_RANGE_RE.matches(it) } ?: "10-30"
        val fragDelay = options.tlsFragmentDelay.trim().takeIf { FRAGMENT_RANGE_RE.matches(it) } ?: "10-20"
        val scanMode = options.scanMode.trim().lowercase().takeIf { ALLOWED_SCAN_MODES.contains(it) } ?: "turbo"
        val baseNoise = options.dpiNoise.trim().lowercase().takeIf { ALLOWED_NOISE_PROFILES.contains(it) } ?: "firewall"
        val effNoise = if (!options.enableNoize) {
            "off"
        } else if (useH2 && baseNoise == "firewall") {
            "gfw"
        } else {
            baseNoise
        }
        val safeMasqueSni = sanitizeMasqueSniList(options.masqueSni)
        val ipFlag = when (options.ipPreference.trim().lowercase()) {
            "both" -> "--dual"
            "v6" -> "-6"
            else -> "-4"
        }

        // Hard guardrail: --gool is permanently excluded (`docs/08` §1).
        val protoArgs = when (effProto) {
            "wireguard" -> listOf("--wg")
            "mim" -> if (useH2) listOf("--mim", "--h2") else listOf("--mim")
            "masque_h3" -> listOf("--masque", "--h3")
            else -> if (useH2) listOf("--masque", "--h2") else listOf("--masque")
        }

        // On Cold Scan (no lastconn.toml or forced rescan), upgrade default `--turbo`
        // to `--scan balanced` ("collect a few, keep the fastest") so Aether locks onto
        // the lowest-RTT nearest PoP (e.g. Dubai/Fujairah) and caches it for quick reconnect.
        val isColdScan = !isWarmQuickAttempt
        val scanArgs = if (scanMode == "turbo") {
            if (isColdScan) listOf("--scan", "balanced") else listOf("--turbo")
        } else {
            listOf("--scan", scanMode)
        }
        val isFastFailoverQuic = !isWireguard &&
            !useH2 &&
            effProto == "masque_auto" &&
            options.enableH2Fallback
        val startupSecs = if (isFastFailoverQuic) "8" else "30"
        val validateSecs = if (isFastFailoverQuic) "4" else "10"

        val exitCountry = options.exitCountryCode.trim().uppercase()
        val effExitCountry = if (exitCountry.isNotEmpty() && exitCountry != "AUTO") {
            exitCountry
        } else if (effProto == "mim") {
            "!IR"
        } else {
            "auto"
        }

        val cfgTag = if (effProto in setOf("masque_auto", "masque_h3", "masque_h2")) {
            "masque"
        } else if (effProto == "wireguard") {
            "wg"
        } else {
            effProto
        }
        val configToml = File(workRoot, "aether-$cfgTag.toml")

        val safeUpstream = sanitizeUpstreamUrl(options.upstreamProxyUrl)
        val useQuick = options.quickReconnect && !options.forceGatewayRescan && variant != "h2_frag"

        val cmd = buildList {
            add(binaryFile("libaether.so").absolutePath)
            addAll(protoArgs)
            add(ipFlag)
            addAll(scanArgs)
            // Apply --noize strictly for QUIC/HTTP3 (or WireGuard); never pass --noize on TCP HTTP/2 (--h2).
            if (!useH2) {
                add("--noize")
                add(effNoise)
            }
            if (!isWireguard) {
                add("--masque-sni")
                add(safeMasqueSni)
                if (!useH2) {
                    if (options.enableQuicV2Opener) {
                        add("--opener")
                        add("quic-v2")
                    } else {
                        add("--no-quic-v2")
                    }
                }
                add("--startup-secs")
                add(startupSecs)
            }
            if (useFragment) {
                add("--fragment")
                add("--fragment-size")
                add(fragSize)
                add("--fragment-delay")
                add(fragDelay)
            }
            if (options.echEnabled) {
                add("--ech")
                add("auto")
                add("--enable-ech-grease")
            }
            if (cleanEp != null) {
                add(if (useH2) "--h2-peer" else "--peer")
                add(cleanEp)
            }
            add("--bind")
            add("127.0.0.1:$socksPort")
            if (effExitCountry != "auto") {
                add("--exit-loc")
                add(effExitCountry)
            }
            if (safeUpstream.isNotEmpty()) {
                add("--upstream")
                add(safeUpstream)
            }
            add("--config")
            add(configToml.absolutePath)
            add(if (useQuick) "--quick-reconnect" else "--no-quick-reconnect")
            add("--validate-secs")
            add(validateSecs)
        }

        return cmd to emptyMap()
    }

    private fun sanitizeUpstreamUrl(raw: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty() || trimmed.any { it.isWhitespace() || it.code < 0x20 || it == '"' }) {
            return ""
        }
        val lower = trimmed.lowercase()
        if (!lower.startsWith("socks5://") && !lower.startsWith("http://") && !lower.startsWith("https://")) {
            return ""
        }
        return trimmed
    }

    private fun summarizeSafeCmd(command: List<String>): String {
        val out = mutableListOf<String>()
        for (i in command.indices) {
            val token = command[i]
            when {
                i == 0 -> out.add(File(token).name)
                i > 0 && command[i - 1] == "--config" -> out.add(File(token).name)
                i > 0 && command[i - 1] == "--upstream" -> out.add("<upstream>")
                i > 0 && (command[i - 1] == "--peer" || command[i - 1] == "--h2-peer") -> out.add("<peer>")
                else -> out.add(token)
            }
        }
        return out.joinToString(" ")
    }

    private fun caCertDirectories(): String? {
        val dirs = listOf(
            "/apex/com.android.conscrypt/cacerts",
            "/system/etc/security/cacerts",
        ).filter { File(it).isDirectory }
        return if (dirs.isEmpty()) null else dirs.joinToString(":")
    }

    private fun isProcessAlive(proc: Process): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            proc.isAlive
        } else {
            try {
                proc.exitValue()
                false
            } catch (_: IllegalThreadStateException) {
                true
            }
        }
    }
}
