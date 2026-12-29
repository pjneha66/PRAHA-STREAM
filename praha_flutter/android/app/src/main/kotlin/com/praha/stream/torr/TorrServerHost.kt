package com.praha.stream.torr

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The bundled TorrServer executable, managed from Dart.
 *
 * Port of the React app's PrahaTorrServerPlugin: the Go binary ships in
 * `jniLibs/<abi>/libtorrserver.so`. With `useLegacyPackaging = true` Android
 * extracts it to `nativeLibraryDir` with the executable bit set, so it can be
 * launched directly with ProcessBuilder — no shell, no root, no download at
 * runtime. Only the process lifecycle lives here; the REST calls are made from
 * Dart against 127.0.0.1.
 */
object TorrServerHost {
    private const val BINARY_NAME = "libtorrserver.so"
    private const val MIN_BINARY_BYTES = 1024 * 1024
    private const val MAX_LOG_LINES = 120

    private val running = AtomicBoolean(false)
    private val executor = Executors.newCachedThreadPool { runnable ->
        Thread(runnable, "praha-torrserver").apply { isDaemon = true }
    }

    @Volatile private var process: Process? = null
    @Volatile private var activePort = 0
    @Volatile private var activePid = -1
    @Volatile private var binaryPath: String? = null
    private val logLines = ArrayDeque<String>()

    fun start(context: Context, requestedPort: Int?): JSONObject {
        if (running.get()) {
            return JSONObject()
                .put("port", activePort)
                .put("pid", activePid)
                .put("alreadyRunning", true)
        }
        val libDir = context.applicationInfo.nativeLibraryDir
        val binary = File(libDir, BINARY_NAME)
        if (!binary.exists() || binary.length() < MIN_BINARY_BYTES) {
            throw IllegalStateException("TorrServer binary is missing from $libDir")
        }
        binary.setExecutable(true, false)
        binary.setReadable(true, false)

        val dataDir = File(context.filesDir, "torrserver_data").apply { mkdirs() }
        val port = requestedPort?.takeIf { it in 1..65535 } ?: findFreePort()
        if (port <= 0) throw IllegalStateException("Could not find a free local TCP port for TorrServer")

        synchronized(logLines) { logLines.clear() }

        val builder = ProcessBuilder(
            binary.absolutePath,
            "-p", port.toString(),
            "-d", dataDir.absolutePath,
        ).redirectErrorStream(true)

        val started = builder.start()
        process = started
        activePort = port
        activePid = processPid(started)
        binaryPath = binary.absolutePath
        running.set(true)
        try {
            File(dataDir, "torrserver.pid").writeText(activePid.toString())
        } catch (_: Exception) {
        }
        executor.execute { drainOutput(started) }
        return JSONObject()
            .put("port", port)
            .put("pid", activePid)
            .put("binaryPath", binary.absolutePath)
            .put("dataDir", dataDir.absolutePath)
    }

    fun stop() {
        val current = process
        running.set(false)
        process = null
        activePort = 0
        activePid = -1
        try {
            if (current != null) {
                current.destroy()
                try {
                    current.waitFor(1500, java.util.concurrent.TimeUnit.MILLISECONDS)
                } catch (_: InterruptedException) {
                    Thread.currentThread().interrupt()
                }
                if (current.isAlive) current.destroyForcibly()
            }
        } catch (_: Exception) {
        }
    }

    fun status(): JSONObject {
        val current = process
        val alive = running.get() && current != null && current.isAlive
        if (!alive) {
            running.set(false)
            process = null
            activePort = 0
            activePid = -1
        }
        val result = JSONObject()
        result.put("running", alive)
        result.put("port", activePort)
        result.put("pid", activePid)
        result.put("binaryPath", binaryPath ?: JSONObject.NULL)
        val snapshot = synchronized(logLines) { logLines.toList() }
        result.put("logs", JSONArray(snapshot))
        return result
    }

    private fun processPid(started: Process): Int = try {
        val method = started.javaClass.getMethod("pid")
        (method.invoke(started) as Long).toInt()
    } catch (_: Throwable) {
        -1
    }

    private fun findFreePort(): Int = try {
        ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { it.localPort }
    } catch (_: Exception) {
        -1
    }

    private fun drainOutput(started: Process) {
        try {
            BufferedReader(InputStreamReader(started.inputStream)).useLines { lines ->
                lines.forEach { line ->
                    synchronized(logLines) {
                        logLines.addLast(line)
                        while (logLines.size > MAX_LOG_LINES) logLines.removeFirst()
                    }
                }
            }
        } catch (_: Exception) {
        }
        if (process === started) {
            running.set(false)
            process = null
            activePort = 0
            activePid = -1
        }
    }
}
