package me.azadivpn.app.vpn

import android.content.Context
import android.os.Build
import android.util.Base64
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
    private val processLock = Any()
    private var activeProcess: Process? = null

    @Volatile
    private var preferMasqueH2: Boolean = false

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
    ): Int? {
        if (engineKey == "aether_masque") {
            val order = if (preferMasqueH2) listOf("h2", "quic") else listOf("quic", "h2")
            for (variant in order) {
                if (isCancelled()) return null
                val latency = startSingleAttempt(
                    engineKey = if (variant == "h2") "aether_masque_h2" else "aether_masque_quic",
                    socksPort = socksPort,
                    torBridges = torBridges,
                    waitTimeoutMs = if (variant == "h2") 24000 else 13000,
                    probeTimeoutMs = probeTimeoutMs,
                    cleanWarpEndpoint = cleanWarpEndpoint,
                    isCancelled = isCancelled,
                )
                if (latency != null) {
                    preferMasqueH2 = (variant == "h2")
                    return latency
                }
            }
            return null
        }

        return startSingleAttempt(
            engineKey = engineKey,
            socksPort = socksPort,
            torBridges = torBridges,
            waitTimeoutMs = connectTimeoutMs.coerceIn(3000, 60000),
            probeTimeoutMs = probeTimeoutMs,
            cleanWarpEndpoint = cleanWarpEndpoint,
            isCancelled = isCancelled,
        )
    }

    private fun startSingleAttempt(
        engineKey: String,
        socksPort: Int,
        torBridges: List<String>,
        waitTimeoutMs: Int,
        probeTimeoutMs: Int,
        cleanWarpEndpoint: String? = null,
        isCancelled: () -> Boolean,
    ): Int? {
        stopActiveProcess()

        val cmdEnv = buildCommandAndEnv(engineKey, socksPort, torBridges, cleanWarpEndpoint) ?: return null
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
            perAttemptTimeoutMs = probeTimeoutMs.coerceIn(3500, 6000),
            isProcessAlive = { isProcessAlive(proc) },
            isCancelled = isCancelled,
        )
        if (latencyMs == null || isCancelled() || !isProcessAlive(proc)) {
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
    ): Pair<List<String>, Map<String, String>>? {
        val cleanEp = cleanWarpEndpoint?.trim()?.takeIf {
            it.isNotEmpty() && !it.any(Char::isWhitespace) && it.contains(':')
        }
        return when (engineKey) {
            "aether_masque_quic", "aether_masque_h2" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !hasBinary("libaether.so")) {
                    return null
                }
                val configToml = File(workRoot, "aether-masque.toml")
                val useH2 = engineKey == "aether_masque_h2"
                val cmd = buildList {
                    add(binaryFile("libaether.so").absolutePath)
                    add("--masque")
                    if (useH2) {
                        add("--h2")
                        add("--fragment")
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
                    add(if (useH2) "22" else "9")
                    add("--bind")
                    add("127.0.0.1:$socksPort")
                    add("--config")
                    add(configToml.absolutePath)
                    add("--quick-reconnect")
                    add("--validate-secs")
                    add("5")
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
                    add("5")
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
                val torDir = File(workRoot, "tor-state").apply { mkdirs() }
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
