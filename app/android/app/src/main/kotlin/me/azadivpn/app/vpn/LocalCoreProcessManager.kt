package me.azadivpn.app.vpn

import android.content.Context
import android.os.Build
import android.util.Base64
import android.util.Log
import me.azadivpn.app.BuildConfig
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.charset.StandardCharsets

/**
 * Manages W^X-compliant child processes (`libaether.so`, `liblyrebird.so`,
 * `libpsiphon.so`) unpacked into `applicationInfo.nativeLibraryDir`.
 */
class LocalCoreProcessManager(private val context: Context) {
    companion object {
        private const val TAG = "AzadiCore"
        private const val PREFS_NAME = "azadi_core_hints"
        private const val KEY_PREFERRED_MASQUE_VARIANT = "preferred_masque_variant"
    }

    private val processLock = Any()
    private var activeProcess: Process? = null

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

    fun hasPsiphonCredentials(): Boolean =
        BuildConfig.PSIPHON_PROPAGATION_CHANNEL_ID.isNotBlank() &&
            BuildConfig.PSIPHON_SPONSOR_ID.isNotBlank() &&
            hasBinary("libpsiphon.so")

    fun startCore(
        engineKey: String,
        socksPort: Int,
        torBridges: List<String>,
        connectTimeoutMs: Int,
        probeTimeoutMs: Int,
        cleanWarpEndpoint: String? = null,
        isCancelled: () -> Boolean,
        onStageUpdate: ((String) -> Unit)? = null,
    ): Int? {
        if (engineKey == "aether_masque") {
            val order = buildMasqueVariantOrder()
            for ((index, variant) in order.withIndex()) {
                if (isCancelled()) return null
                val stageLabel = when (variant) {
                    "h2" -> "Aether MASQUE (HTTP/2)"
                    "h2_frag" -> "Aether MASQUE (HTTP/2+Frag)"
                    else -> "Aether MASQUE"
                }
                onStageUpdate?.invoke(stageLabel)
                val (subKey, waitBudgetMs) = when (variant) {
                    "h2" -> "aether_masque_h2" to 19000
                    "h2_frag" -> "aether_masque_h2_frag" to 21000
                    else -> "aether_masque_quic" to 11000
                }
                Log.i(TAG, "attempt variant=$subKey index=$index/${order.size}")
                val latency = startSingleAttempt(
                    engineKey = subKey,
                    socksPort = socksPort,
                    torBridges = torBridges,
                    waitTimeoutMs = waitBudgetMs,
                    probeTimeoutMs = probeTimeoutMs,
                    cleanWarpEndpoint = cleanWarpEndpoint,
                    allowQuickReconnect = variant != "h2_frag",
                    isCancelled = isCancelled,
                )
                if (latency != null) {
                    savePreferredMasqueVariant(variant)
                    Log.i(TAG, "ready variant=$subKey latency_ms=$latency")
                    return latency
                }
                Log.w(TAG, "failed variant=$subKey")
            }
            return null
        }

        val label = when (engineKey) {
            "aether_wg" -> "Aether WireGuard"
            "psiphon" -> "Psiphon"
            "tor" -> "Tor (Lyrebird)"
            else -> engineKey
        }
        onStageUpdate?.invoke(label)
        Log.i(TAG, "attempt engine=$engineKey")
        val waitBudgetMs = if (engineKey == "aether_wg") {
            connectTimeoutMs.coerceIn(3000, 26000)
        } else {
            connectTimeoutMs.coerceIn(3000, 60000)
        }
        val latency = startSingleAttempt(
            engineKey = engineKey,
            socksPort = socksPort,
            torBridges = torBridges,
            waitTimeoutMs = waitBudgetMs,
            probeTimeoutMs = probeTimeoutMs,
            cleanWarpEndpoint = cleanWarpEndpoint,
            allowQuickReconnect = true,
            isCancelled = isCancelled,
        )
        if (latency != null) {
            Log.i(TAG, "ready engine=$engineKey latency_ms=$latency")
        } else {
            Log.w(TAG, "failed engine=$engineKey")
        }
        return latency
    }

    private fun buildMasqueVariantOrder(): List<String> {
        val hasIdentity = File(workRoot, "aether-masque-masque.toml").isFile
        return when (preferredMasqueVariant) {
            // Only start directly with fragmented TLS after an identity file already exists,
            // avoiding TLS fragmentation stalls against WARP registration APIs on cold start.
            "h2_frag" -> if (hasIdentity) {
                listOf("h2_frag", "h2", "quic")
            } else {
                listOf("h2", "h2_frag", "quic")
            }
            "h2" -> listOf("h2", "h2_frag", "quic")
            else -> listOf("quic", "h2", "h2_frag")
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
        engineKey: String,
        socksPort: Int,
        torBridges: List<String>,
        waitTimeoutMs: Int,
        probeTimeoutMs: Int,
        cleanWarpEndpoint: String? = null,
        allowQuickReconnect: Boolean = true,
        isCancelled: () -> Boolean,
    ): Int? {
        stopActiveProcess()

        val cmdEnv = buildCommandAndEnv(
            engineKey = engineKey,
            socksPort = socksPort,
            torBridges = torBridges,
            cleanWarpEndpoint = cleanWarpEndpoint,
            allowQuickReconnect = allowQuickReconnect,
        ) ?: return null
        val (command, extraEnv) = cmdEnv

        val pb = ProcessBuilder(command).apply {
            directory(workRoot)
            redirectErrorStream(true)
            environment().apply {
                put("HOME", workRoot.absolutePath)
                put("TMPDIR", tmpRoot.absolutePath)
                put("XDG_CONFIG_HOME", workRoot.absolutePath)
                caCertDirectories()?.let { put("SSL_CERT_DIR", it) }
                putAll(extraEnv)
            }
        }

        val proc = pb.start()
        synchronized(processLock) {
            activeProcess = proc
        }

        // Drain stdout/stderr cleanly in a daemon thread without retaining PII or traffic logs.
        Thread {
            try {
                proc.inputStream.use { stream ->
                    val buffer = ByteArray(1024)
                    while (stream.read(buffer) != -1) {
                        // Intentionally discarded for strict zero-logs compliance.
                    }
                }
            } catch (_: Exception) {
            }
        }.apply {
            name = "azadi-core-drain"
            isDaemon = true
            start()
        }

        val latencyMs = HealthProber.waitForSocks5Ready(
            host = "127.0.0.1",
            port = socksPort,
            timeoutMs = waitTimeoutMs,
            perAttemptTimeoutMs = probeTimeoutMs.coerceIn(3000, 5000),
            isProcessAlive = { isProcessAlive(proc) },
            isCancelled = isCancelled,
        )
        if (latencyMs == null || isCancelled() || !isProcessAlive(proc)) {
            if (!isProcessAlive(proc)) {
                val exit = try {
                    proc.exitValue()
                } catch (_: Exception) {
                    -1
                }
                Log.w(TAG, "process exited early engine=$engineKey code=$exit")
            }
            stopActiveProcess()
            return null
        }

        return latencyMs
    }

    fun isActiveProcessAlive(): Boolean {
        val proc = synchronized(processLock) { activeProcess } ?: return false
        return isProcessAlive(proc)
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
                if (!proc.waitFor(450, java.util.concurrent.TimeUnit.MILLISECONDS)) {
                    proc.destroyForcibly()
                }
            } else {
                Thread.sleep(150)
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
        engineKey: String,
        socksPort: Int,
        torBridges: List<String>,
        cleanWarpEndpoint: String? = null,
        allowQuickReconnect: Boolean = true,
    ): Pair<List<String>, Map<String, String>>? {
        val cleanEp = cleanWarpEndpoint?.trim()?.takeIf {
            it.isNotEmpty() && !it.any(Char::isWhitespace) && it.contains(':')
        }
        return when (engineKey) {
            "aether_masque_quic", "aether_masque_h2", "aether_masque_h2_frag" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !hasBinary("libaether.so")) {
                    return null
                }
                val configToml = File(workRoot, "aether-masque.toml")
                val useH2 = engineKey != "aether_masque_quic"
                val useFragment = engineKey == "aether_masque_h2_frag"
                val cmd = buildList {
                    add(binaryFile("libaether.so").absolutePath)
                    add("--masque")
                    if (useH2) {
                        add("--h2")
                        if (useFragment) {
                            add("--fragment")
                        }
                    }
                    if (cleanEp != null) {
                        add(if (useH2) "--h2-peer" else "--peer")
                        add(cleanEp)
                    }
                    add("-4")
                    add("--turbo")
                    add("--noize")
                    add(if (useH2) "gfw" else "firewall")
                    add("--startup-secs")
                    add(if (useH2) "17" else "9")
                    add("--bind")
                    add("127.0.0.1:$socksPort")
                    add("--config")
                    add(configToml.absolutePath)
                    add(if (allowQuickReconnect) "--quick-reconnect" else "--no-quick-reconnect")
                    add("--validate-secs")
                    add(if (useH2) "8" else "7")
                }
                cmd to emptyMap()
            }

            "aether_wg" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !hasBinary("libaether.so")) {
                    return null
                }
                val configToml = File(workRoot, "aether-wg.toml")
                val cmd = buildList {
                    add(binaryFile("libaether.so").absolutePath)
                    add("--wg")
                    if (cleanEp != null) {
                        add("--peer")
                        add(cleanEp)
                    }
                    add("-4")
                    add("--turbo")
                    add("--noize")
                    add("balanced")
                    add("--bind")
                    add("127.0.0.1:$socksPort")
                    add("--config")
                    add(configToml.absolutePath)
                    add("--quick-reconnect")
                    add("--validate-secs")
                    add("8")
                }
                cmd to emptyMap()
            }

            "tor" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                    !hasBinary("libaether.so") ||
                    !hasBinary("liblyrebird.so")
                ) {
                    return null
                }
                val torDir = File(workRoot, "tor-state").apply {
                    mkdirs()
                    setReadable(false, false)
                    setWritable(false, false)
                    setExecutable(false, false)
                    setReadable(true, true)
                    setWritable(true, true)
                    setExecutable(true, true)
                }
                val bridgeFile = File(workRoot, "tor-bridges.txt")
                bridgeFile.writeText(torBridges.joinToString("\n"), StandardCharsets.UTF_8)

                val lyrebirdPath = binaryFile("liblyrebird.so").absolutePath
                val ptSpec = listOf(
                    "obfs4=$lyrebirdPath",
                    "snowflake=$lyrebirdPath",
                    "webtunnel=$lyrebirdPath",
                    "meek_lite=$lyrebirdPath",
                ).joinToString(";")

                val cmd = listOf(
                    binaryFile("libaether.so").absolutePath,
                    "--tor-only",
                    "--bind", "127.0.0.1:$socksPort",
                    "--tor-dir", torDir.absolutePath,
                    "--tor-bridge-file", bridgeFile.absolutePath,
                )
                val env = mapOf(
                    "AETHER_TOR_PT" to ptSpec,
                    "AETHER_TOR_PT_DIR" to context.applicationInfo.nativeLibraryDir,
                    "AETHER_TOR_BRIDGES" to "auto",
                    "AETHER_TOR_STALL_SECS" to "18",
                    "AETHER_TOR_DIRECT_SECS" to "30",
                )
                cmd to env
            }

            "psiphon" -> {
                if (!hasPsiphonCredentials()) return null
                val psiphonDir = File(workRoot, "psiphon-state").apply { mkdirs() }
                val configFile = File(workRoot, "psiphon-config.json")
                configFile.writeText(
                    buildPsiphonConfigJson(
                        socksPort = socksPort,
                        dataRootDir = psiphonDir.absolutePath,
                        propagationChannelId = BuildConfig.PSIPHON_PROPAGATION_CHANNEL_ID,
                        sponsorId = BuildConfig.PSIPHON_SPONSOR_ID,
                    ),
                    StandardCharsets.UTF_8,
                )
                val cmd = listOf(
                    binaryFile("libpsiphon.so").absolutePath,
                    "-config", configFile.absolutePath,
                    "-dataRootDirectory", psiphonDir.absolutePath,
                )
                cmd to emptyMap()
            }

            else -> null
        }
    }

    private fun buildPsiphonConfigJson(
        socksPort: Int,
        dataRootDir: String,
        propagationChannelId: String,
        sponsorId: String,
    ): String {
        val listUrl = "https://s3.amazonaws.com//psiphon/web/mjr4-p23r-puwl/server_list_compressed"
        val encodedUrl = Base64.encodeToString(
            listUrl.toByteArray(StandardCharsets.UTF_8),
            Base64.NO_WRAP,
        )
        val serverListEntry = JSONObject().put("URL", encodedUrl)
        val root = JSONObject()
            .put("PropagationChannelId", propagationChannelId)
            .put("SponsorId", sponsorId)
            .put("ClientPlatform", "Android_azadi")
            .put("ClientVersion", BuildConfig.VERSION_CODE.toString())
            .put("DataRootDirectory", dataRootDir)
            .put("LocalSocksProxyPort", socksPort)
            .put("DisableLocalHTTPProxy", true)
            .put("EmitDiagnosticNotices", false)
            .put("EmitBytesTransferred", false)
            .put("RemoteServerListURLs", JSONArray().put(serverListEntry))
        return root.toString(2)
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
