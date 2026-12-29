package com.praha.stream.mpv

import android.content.Context
import android.view.Surface
import com.edde746.mpv.MpvEvent
import com.edde746.mpv.MpvPlayer
import com.edde746.mpv.MpvPlayerConfig
import com.edde746.mpv.PropertyChange
import com.edde746.mpv.PropertyFormat
import org.json.JSONObject
import java.util.concurrent.LinkedBlockingQueue

/**
 * libmpv, from the mpv-android AAR (`com.edde746.mpv.MpvPlayer`).
 *
 * The engine is the same one the full app ships: its option set is the one
 * VyseTV's player uses (kept below with the same reasoning), driven over a
 * single thread because libmpv's client API is not thread-safe for commands.
 * The Flutter side renders one SurfaceView (the platform view) and polls
 * [state] for the time bar.
 */
object MpvEngine {
    private val queue = LinkedBlockingQueue<Runnable>()
    private val thread: Thread = Thread({
        while (true) {
            val task = try {
                queue.take()
            } catch (_: InterruptedException) {
                break
            }
            runCatching { task.run() }
        }
    }, "praha-mpv").apply {
        isDaemon = true
        start()
    }

    @Volatile private var player: MpvPlayer? = null
    @Volatile private var surface: Surface? = null
    @Volatile private var surfaceGeneration = 0L
    @Volatile private var surfaceWidth = 0
    @Volatile private var appliedWidth = 0
    @Volatile private var appliedHeight = 0
    @Volatile private var surfaceHeight = 0
    @Volatile private var position = 0.0
    @Volatile private var duration = 0.0
    @Volatile private var paused = true
    @Volatile private var loaded = false
    @Volatile private var ended = false
    @Volatile private var error: String? = null

    private fun post(task: () -> Unit) {
        if (Thread.currentThread() === thread) task() else queue.put(Runnable { task() })
    }

    private val listener = object : MpvPlayer.Listener {
        override fun onPropertyChange(change: PropertyChange) {
            when (change.name) {
                "time-pos" -> (change as? PropertyChange.Double)?.let { position = it.value }
                "duration" -> (change as? PropertyChange.Double)?.let { duration = it.value }
                "pause" -> (change as? PropertyChange.Flag)?.let { paused = it.value }
            }
        }

        override fun onEvent(event: MpvEvent) {
            when (event) {
                is MpvEvent.FileLoaded -> {
                    loaded = true
                    ended = false
                    error = null
                }
                is MpvEvent.EndFile -> {
                    ended = true
                    if (event.reason?.name == "ERROR") {
                        error = event.errorMessage ?: "mpv could not play that stream"
                    }
                }
                else -> {}
            }
        }
    }

    private fun configure(config: MpvPlayerConfig) {
        // The GL path: it renders subtitles/OSD in the video plane, so one
        // SurfaceView is enough for the platform view. gpu is first as the
        // battle-tested GLES renderer on Android; vo=mediacodec only accepts
        // decoder buffers and wants a sibling OSD plane.
        config.setOption("vo", "gpu,gpu-next")
        config.setOption("gpu-context", "android")
        config.setOption("opengl-es", "yes")
        config.setOption("hwdec", "mediacodec,mediacodec-copy")
        config.setOption("hwdec-codecs", "h264,hevc,mpeg2video,vp8,vp9,av1")
        config.setOption("vd-lavc-film-grain", "cpu")
        config.setOption("ao", "audiotrack,opensles")
        config.setOption("audio-exclusive", "no")
        config.setOption("keep-open", "yes")
        config.setOption("idle", "yes")
        config.setOption("ytdl", "no")
        for (name in UNUSED_BUILTIN_SCRIPT_OPTIONS) config.setOption(name, "no")
        config.setOption("cache", "yes")
        config.setOption("demuxer-max-bytes", "128MiB")
        config.setOption("demuxer-max-back-bytes", "64MiB")
        config.setOption("force-seekable", "yes")
        config.setLogLevel("warn")
    }

    private fun ensurePlayer(context: Context): MpvPlayer {
        player?.let { return it }
        val created = MpvPlayer.create(context.applicationContext, listener, -1L) { configure(this) }
        created.observeProperty("time-pos", PropertyFormat.Double)
        created.observeProperty("duration", PropertyFormat.Double)
        created.observeProperty("pause", PropertyFormat.Flag)
        player = created
        return created
    }

    fun initialize(context: Context) {
        post { runCatching { ensurePlayer(context) } }
    }

    fun attach(newSurface: Surface, width: Int, height: Int) {
        surface = newSurface
        surfaceWidth = width
        surfaceHeight = height
        surfaceGeneration += 1
        val generation = surfaceGeneration
        post {
            val mpv = player ?: return@post
            val video = surface?.takeIf { it.isValid } ?: return@post
            runCatching {
                mpv.attachSurfaces(video, null, generation, 0, "gpu")
                if (surfaceWidth > 0 && surfaceHeight > 0) {
                    mpv.setProperty("android-surface-size", "${surfaceWidth}x$surfaceHeight")
                    appliedWidth = surfaceWidth
                    appliedHeight = surfaceHeight
                }
                mpv.setProperty("vid", "auto")
            }.onFailure { error = "Could not attach the video surface: ${it.message}" }
        }
    }

    fun resize(width: Int, height: Int) {
        if (width <= 0 || height <= 0) return
        surfaceWidth = width
        surfaceHeight = height
        post {
            val mpv = player ?: return@post
            if (width == appliedWidth && height == appliedHeight) return@post
            runCatching {
                mpv.setProperty("android-surface-size", "${width}x$height")
                appliedWidth = width
                appliedHeight = height
            }
        }
    }

    fun detach() {
        surface = null
        surfaceGeneration += 1
        post {
            runCatching { player?.setProperty("vid", "no") }
        }
    }

    fun load(url: String, headers: Map<String, String>, startSeconds: Double) {
        post {
            val mpv = player ?: return@post
            loaded = false
            ended = false
            error = null
            position = 0.0
            duration = 0.0
            runCatching {
                if (headers.isNotEmpty()) {
                    val fields = headers.entries.joinToString(",") { "${it.key}: ${it.value}" }
                    mpv.setProperty("http-header-fields", fields)
                }
                if (startSeconds > 0) mpv.setProperty("start", "+$startSeconds") else mpv.setProperty("start", "none")
                mpv.command("loadfile", url, "replace")
            }.onFailure { error = "mpv could not load the stream: ${it.message}" }
        }
    }

    /** Reads one mpv property synchronously through the engine thread. */
    fun getProperty(name: String): String? {
        val future = java.util.concurrent.CompletableFuture<String?>()
        post {
            val mpv = player
            future.complete(runCatching { mpv?.getString(name) }.getOrNull())
        }
        return try {
            future.get(900, java.util.concurrent.TimeUnit.MILLISECONDS)
        } catch (_: Exception) {
            null
        }
    }

    fun command(vararg args: String) {
        post {
            val mpv = player ?: return@post
            runCatching { mpv.command(*args) }.onFailure { error = "mpv command failed: ${it.message}" }
        }
    }

    fun stop() {
        post {
            loaded = false
            ended = false
            runCatching { player?.command("stop") }
        }
    }

    fun release() {
        post {
            runCatching { player?.close() }
            player = null
            surface = null
            loaded = false
            ended = false
            position = 0.0
            duration = 0.0
        }
    }

    fun state(): JSONObject = JSONObject().apply {
        put("position", position)
        put("duration", duration)
        put("paused", paused)
        put("loaded", loaded)
        put("ended", ended)
        put("error", error ?: JSONObject.NULL)
    }

    private val UNUSED_BUILTIN_SCRIPT_OPTIONS = listOf(
        "load-stats-overlay",
        "load-console",
        "load-auto-profiles",
        "load-select",
        "load-positioning",
        "load-commands",
        "load-context-menu",
    )
}
