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
        isCancelled: () -> Boolean,
    ): Int? {
        stopActiveProcess()

        val cmdEnv = buildCommandAndEnv(engineKey, socksPort, torBridges) ?: return null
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

        val portReady = HealthProber.waitForTcpPort(
            host = "127.0.0.1",
            port = socksPort,
            timeoutMs = connectTimeoutMs.coerceAtMost(6000),
            isProcessAlive = { isProcessAlive(proc) },
            isCancelled = isCancelled,
        )
        if (!portReady || isCancelled()) {
            stopActiveProcess()
            return null
        }

        val latencyMs = HealthProber.probeViaSocks5(
            host = "127.0.0.1",
            port = socksPort,
            timeoutMs = probeTimeoutMs.coerceAtLeast(4000),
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
    ): Pair<List<String>, Map<String, String>>? {
        return when (engineKey) {
            "aether_masque" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !hasBinary("libaether.so")) {
                    return null
                }
                val configToml = File(workRoot, "aether-masque.toml")
                val cmd = listOf(
                    binaryFile("libaether.so").absolutePath,
                    "--masque",
                    "-4",
                    "--scan", "balanced",
                    "--noize", "firewall",
                    "--bind", "127.0.0.1:$socksPort",
                    "--config", configToml.absolutePath,
                    "--quick-reconnect",
                    "--no-data-check",
                )
                cmd to emptyMap()
            }

            "aether_wg" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !hasBinary("libaether.so")) {
                    return null
                }
                val configToml = File(workRoot, "aether-wg.toml")
                val cmd = listOf(
                    binaryFile("libaether.so").absolutePath,
                    "--wg",
                    "-4",
                    "--scan", "balanced",
                    "--noize", "balanced",
                    "--bind", "127.0.0.1:$socksPort",
                    "--config", configToml.absolutePath,
                    "--quick-reconnect",
                    "--no-data-check",
                )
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
