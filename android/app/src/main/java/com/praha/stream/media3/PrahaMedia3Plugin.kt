package com.praha.stream.media3

import android.content.Context
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.SurfaceView
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.TrackSelectionParameters
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.datasource.cronet.CronetDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import com.praha.stream.dub.DubVoiceCut
import com.praha.stream.dub.VoiceCutProcessor
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.SubtitleView
import com.getcapacitor.JSArray
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin
import org.chromium.net.CronetEngine
import java.io.File
import java.util.concurrent.Executors

/**
 * Capacitor bridge for Media3 / ExoPlayer.
 *
 * This is the second playback engine. mpv is the default because it decodes
 * everything (DTS, TrueHD, Dolby Vision) and renders ASS subtitles with libass.
 * Media3 is the fallback for the cases where the platform decoder is the better
 * citizen: hardware decoding on low-end phones, and the tunnels some TVs want.
 *
 * It is deliberately NOT a port of VyseTV's `ExoPlayerCore.kt` (4,662 lines).
 * That file imports `com.vyse.libass.*` for its ASS pipeline and a Flutter
 * overlay helper, neither of which exists here, and this host cannot compile
 * native code (see docs/NATIVE-BUILD-CONSTRAINTS.md). What is kept is the part
 * that matters for compatibility: Cronet for the header-protected CDNs, the
 * track-override plumbing, a generous load control for torrent read-ahead, and
 * upstream's load path for smooth on-demand playback — a disk cache, a retained
 * 30 s back buffer and a ±300 ms seek tolerance.
 *
 * Subtitle rendering uses Media3's own `SubtitleView`, so SRT/VTT and plain SSA
 * render fine but ASS positioning and typesetting do not. That is acceptable
 * because mpv is the default engine and handles ASS properly; Media3 is the
 * fallback.
 */
@UnstableApi
@CapacitorPlugin(name = "PrahaMedia3")
class PrahaMedia3Plugin : Plugin() {

    private var player: ExoPlayer? = null
    private var videoContainer: FrameLayout? = null
    private var videoFrame: AspectRatioFrameLayout? = null
    private var surfaceView: SurfaceView? = null
    private var subtitleView: SubtitleView? = null
    private var cronetEngine: CronetEngine? = null
    private var mediaCache: SimpleCache? = null

    // Settings are pushed from JS before playback starts. The fields are read
    // once per buildPlayer/cache creation, i.e. once per native session.
    @Volatile private var nightMode = NightMode.OFF
    @Volatile private var bufferSettings = PlaybackBufferSettings()

    /** Cronet does its own threading; one small executor keeps callbacks off the UI thread. */
    private val cronetExecutor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "praha-cronet").apply { isDaemon = true }
    }

    private var pendingSeekMs: Long? = null
    private var lastCues: CueGroup? = null
    private val progressHandler = Handler(Looper.getMainLooper())
    private val progressUpdate = object : Runnable {
        override fun run() {
            if (player?.isPlaying != true) return
            emitProgress()
            progressHandler.postDelayed(this, 500L)
        }
    }

    // ── Lifecycle ──────────────────────────────────────────────────────────

    @PluginMethod
    fun initialize(call: PluginCall) {
        activity.runOnUiThread {
            try {
                if (player == null) {
                    player = buildPlayer(context)
                }
                call.resolve(JSObject().put("initialized", player != null))
            } catch (e: Throwable) {
                call.reject("Could not initialise Media3: ${e.message}")
            }
        }
    }

    @PluginMethod
    fun destroy(call: PluginCall) {
        activity.runOnUiThread {
            releasePlayer()
            call.resolve()
        }
    }

    private fun buildPlayer(context: Context): ExoPlayer {
        val profile = effectiveProfile(context)

        val cronet = try {
            CronetEngine.Builder(context)
                .enableQuic(true)
                .enableHttp2(true)
                .build()
        } catch (e: Throwable) {
            // Embedded Cronet can fail to load on a stripped ROM. Falling back to
            // the platform HTTP stack is much better than refusing to play.
            null
        }
        cronetEngine = cronet

        // Cronet is what lets Media3 send the per-stream headers the scrapers
        // need (Referer, Origin, Cookie). The platform HttpURLConnection path
        // works too but silently drops some of them on redirect, which is the
        // exact failure mode that makes a working scraper look dead.
        val network = UserAgentFallbackDataSource.Factory(
            networkFactory(DEFAULT_UA, emptyMap()),
            networkFactory(UserAgentFallback.FALLBACK_USER_AGENT, emptyMap()),
        )

        val baseFactory = HlsParameterSetInitDataSource.Factory(
            DefaultDataSource.Factory(context, network),
        )

        val renderers = object : DefaultRenderersFactory(context) {
            override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink =
                DefaultAudioSink.Builder(context)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .setAudioProcessors(
                        arrayOf(
                            VoiceCutProcessor(),
                            NightModeAudioProcessor { nightMode },
                        ),
                    )
                    .build()
        }
            .setEnableDecoderFallback(true)
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER)

        // Torrent streaming is read-ahead heavy: the next chunk can take a
        // second to arrive, so a short buffer starves and stalls. The caps come
        // from the device's RAM tier: the flagship numbers crash a 2 GB phone.
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                profile.minBufferMs,
                profile.maxBufferMs,
                profile.bufferForPlaybackMs,
                profile.bufferForPlaybackAfterRebufferMs,
            )
            // Upstream keeps a back buffer behind the playhead: seeking back
            // within that window is served from memory instead of the network.
            .setBackBuffer(profile.backBufferMs, true)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()

        val exo = ExoPlayer.Builder(context, renderers)
            .setMediaSourceFactory(DefaultMediaSourceFactory(baseFactory))
            .setLoadControl(loadControl)
            .build()

        exo.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                val name = when (state) {
                    Player.STATE_IDLE -> "idle"
                    Player.STATE_BUFFERING -> "buffering"
                    Player.STATE_READY -> "ready"
                    Player.STATE_ENDED -> "ended"
                    else -> "unknown"
                }
                notifyListeners("playbackState", JSObject().put("state", name))
                if (state == Player.STATE_READY) {
                    pendingSeekMs?.let { target ->
                        pendingSeekMs = null
                        exo.seekTo(target)
                    }
                }
                if (state == Player.STATE_ENDED) {
                    notifyListeners("ended", JSObject().put("ended", true))
                }
                emitProgress()
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                notifyListeners("playing", JSObject().put("playing", isPlaying))
                progressHandler.removeCallbacks(progressUpdate)
                if (isPlaying) progressHandler.post(progressUpdate)
                else emitProgress()
            }

            override fun onPlayerError(error: PlaybackException) {
                val payload = JSObject()
                    .put("message", error.message ?: "Playback failed")
                    .put("code", error.errorCodeName)
                    .put("reopenable", PlaybackErrors.isReopenable(error))
                PlaybackErrors.httpStatus(error)?.let { payload.put("httpStatus", it) }
                notifyListeners("error", payload)
            }

            override fun onTracksChanged(tracks: Tracks) {
                notifyListeners("tracksChanged", JSObject().put("tracks", describeTracks(tracks)))
            }

            override fun onVideoSizeChanged(videoSize: VideoSize) {
                updateVideoAspect(videoSize)
                notifyListeners(
                    "videoSize",
                    JSObject()
                        .put("width", videoSize.width)
                        .put("height", videoSize.height)
                        .put("pixelRatio", videoSize.pixelWidthHeightRatio.toDouble()),
                )
            }

            override fun onCues(cueGroup: CueGroup) {
                // Forwarded so the JS side can render subtitles in the DOM when
                // the native SubtitleView is not being used (picture-in-picture).
                lastCues = cueGroup
                subtitleView?.setCues(cueGroup.cues)
                val text = cueGroup.cues.joinToString("\n") { it.text?.toString() ?: "" }
                notifyListeners("cues", JSObject().put("text", text))
            }
        })

        return exo
    }

    /**
     * One network stack per request set. The headers are applied to Cronet as
     * well as the platform stack: they used to be set only on the fallback,
     * which is never used while Cronet loads, so Referer/Origin were silently
     * dropped on every stream.
     */
    private fun networkFactory(userAgent: String, headers: Map<String, String>): DataSource.Factory {
        val cronet = cronetEngine?.let { engine ->
            val properties = HashMap(headers).apply { put("User-Agent", userAgent) }
            CronetDataSource.Factory(engine, cronetExecutor)
                .setConnectionTimeoutMs(15_000)
                .setReadTimeoutMs(20_000)
                .setDefaultRequestProperties(properties)
        }
        if (cronet != null) return cronet
        return DefaultHttpDataSource.Factory()
            .setAllowCrossProtocolRedirects(true)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
            .setUserAgent(userAgent)
            .apply { if (headers.isNotEmpty()) setDefaultRequestProperties(headers) }
    }

    private fun releasePlayer() {
        DubVoiceCut.target = 0f
        DubVoiceCut.works = false
        progressHandler.removeCallbacks(progressUpdate)
        try {
            player?.release()
        } catch (_: Throwable) {
            // Already released.
        }
        player = null
        try {
            mediaCache?.release()
        } catch (_: Throwable) {
            // Already released.
        }
        mediaCache = null
        try {
            cronetEngine?.shutdown()
        } catch (_: Throwable) {
        }
        cronetEngine = null
        removeOverlayViews()
    }

    // ── Surface ────────────────────────────────────────────────────────────

    @PluginMethod
    fun attachSurface(call: PluginCall) {
        val x = call.getInt("x") ?: 0
        val y = call.getInt("y") ?: 0
        val width = call.getInt("width") ?: 0
        val height = call.getInt("height") ?: 0

        activity.runOnUiThread {
            try {
                val webView = bridge.webView
                val parent = webView.parent as? ViewGroup
                    ?: run {
                        call.reject("WebView has no parent container.")
                        return@runOnUiThread
                    }

                if (videoContainer == null) {
                    val container = FrameLayout(context).apply { setBackgroundColor(Color.BLACK) }
                    val frame = AspectRatioFrameLayout(context)
                    val match = ViewGroup.LayoutParams.MATCH_PARENT
                    container.addView(frame, FrameLayout.LayoutParams(match, match, Gravity.CENTER))
                    val surface = SurfaceView(context)
                    frame.addView(surface, FrameLayout.LayoutParams(match, match))
                    surfaceView = surface

                    // Subtitles are a sibling above the surface but below the
                    // WebView, so the page's own controls stay clickable.
                    val subs = SubtitleView(context)
                    subs.setStyle(
                        CaptionStyleCompat(
                            Color.WHITE,
                            Color.TRANSPARENT,
                            Color.TRANSPARENT,
                            CaptionStyleCompat.EDGE_TYPE_OUTLINE,
                            Color.BLACK,
                            null,
                        ),
                    )
                    subs.setFractionalTextSize(1f)
                    subs.setBottomPaddingFraction(0.08f)
                    frame.addView(subs, FrameLayout.LayoutParams(match, match))
                    subtitleView = subs
                    videoFrame = frame
                    videoContainer = container
                    parent.addView(container, 0)
                    player?.videoSize?.let(::updateVideoAspect)
                }

                videoContainer?.let { updateSurfaceRect(it, x, y, width, height) }
                bindSurface()
                // The surface is added behind the WebView, so an opaque WebView
                // covers it. MainActivity sets an opaque backdrop; the native
                // session has to make it transparent or the video never shows.
                webView.setBackgroundColor(Color.TRANSPARENT)
                call.resolve(JSObject().put("attached", true))
            } catch (e: Throwable) {
                call.reject("Could not attach the video surface: ${e.message}")
            }
        }
    }

    @PluginMethod
    fun setSurfaceRect(call: PluginCall) {
        val x = call.getInt("x") ?: 0
        val y = call.getInt("y") ?: 0
        val width = call.getInt("width") ?: 0
        val height = call.getInt("height") ?: 0

        activity.runOnUiThread {
            val container = videoContainer
            if (container == null) {
                call.reject("No surface attached.")
                return@runOnUiThread
            }
            updateSurfaceRect(container, x, y, width, height)
            call.resolve()
        }
    }

    @PluginMethod
    fun detachSurface(call: PluginCall) {
        activity.runOnUiThread {
            try {
                player?.clearVideoSurface()
            } catch (_: Throwable) {
            }
            removeOverlayViews()
            // Restore the opaque app backdrop the activity installed, so every
            // screen after the player looks the same as before.
            bridge.webView?.setBackgroundColor(OPAQUE_BACKDROP)
            call.resolve()
        }
    }

    private fun updateSurfaceRect(view: android.view.View, x: Int, y: Int, width: Int, height: Int) {
        val params = view.layoutParams as? ViewGroup.MarginLayoutParams ?: return
        params.width = width
        params.height = height
        params.leftMargin = x
        params.topMargin = y
        view.layoutParams = params
        view.requestLayout()
    }

    private fun bindSurface() {
        val exo = player ?: return
        val surface = surfaceView ?: return
        exo.setVideoSurfaceView(surface)
    }

    private fun updateVideoAspect(size: VideoSize) {
        val ratio = if (size.height > 0) size.width * size.pixelWidthHeightRatio / size.height else 0f
        videoFrame?.setAspectRatio(ratio)
    }

    private fun removeOverlayViews() {
        videoContainer?.let { view -> (view.parent as? ViewGroup)?.removeView(view) }
        videoContainer = null
        videoFrame = null
        surfaceView = null
        subtitleView = null
    }

    // ── Loading ────────────────────────────────────────────────────────────

    @PluginMethod
    fun load(call: PluginCall) {
        val url = call.getString("url")
        if (url.isNullOrBlank()) {
            call.reject("load needs a url.")
            return
        }
        val headers = call.getObject("headers")
        val startMs = call.data.optLong("startMs", 0L)
        val autoPlay = call.getBoolean("autoPlay") ?: true
        val isLive = call.getBoolean("isLive") ?: false
        val mimeType = call.getString("mimeType")

        activity.runOnUiThread {
            try {
                val exo = player ?: run {
                    call.reject("Call initialize first.")
                    return@runOnUiThread
                }

                // Media3 reads headers off the MediaItem, not the player, so the
                // data source factory has to be rebuilt per item to keep them.
                // A User-Agent header from the caller is dropped: the factories
                // set it themselves, and a per-stream UA must not defeat the
                // 403/428 fallback.
                val headerMap = HashMap<String, String>()
                headers?.let { obj ->
                    obj.keys().forEach { key ->
                        if (!key.equals("User-Agent", ignoreCase = true)) {
                            headerMap[key] = obj.optString(key, "")
                        }
                    }
                }

                val network = UserAgentFallbackDataSource.Factory(
                    networkFactory(DEFAULT_UA, headerMap),
                    networkFactory(UserAgentFallback.FALLBACK_USER_AGENT, headerMap),
                )
                val hlsAware = HlsParameterSetInitDataSource.Factory(
                    DefaultDataSource.Factory(context, network),
                )
                // Upstream's online player reads through a disk cache (SimpleCache
                // + CacheDataSource). Re-opening, seeking within watched material
                // and short reconnect gaps then come off disk instead of the CDN.
                // Live is excluded: its window slides, so writing it churns the
                // cache without ever being read back.
                val dataSource = if (isLive) hlsAware else cachedDataSource(hlsAware)

                val builder = MediaItem.Builder().setUri(url)
                resolveMimeType(mimeType, url)?.let { builder.setMimeType(it) }

                // The headers live on the data source, so the source has to be
                // rebuilt for each item. setMediaSourceFactory only exists on the
                // Builder, hence constructing the source directly here from the
                // real item — an empty MediaItem would play nothing.
                val source = DefaultMediaSourceFactory(dataSource)
                    .createMediaSource(builder.build())
                pendingSeekMs = null
                if (startMs > 0 && !isLive) exo.setMediaSource(source, startMs)
                else exo.setMediaSource(source)
                exo.playWhenReady = autoPlay

                // Upstream seeks with ±300 ms tolerance: the player jumps to the
                // nearest position it can decode without a fresh fetch instead of
                // demanding an exact frame. Live sits at the edge instead.
                exo.setSeekParameters(
                    if (isLive) SeekParameters.CLOSEST_SYNC
                    else SeekParameters(VOD_SEEK_TOLERANCE_US, VOD_SEEK_TOLERANCE_US)
                )

                exo.prepare()
                bindSurface()
                call.resolve()
            } catch (e: Throwable) {
                call.reject("Media3 could not load the stream: ${e.message}")
            }
        }
    }

    /**
     * VOD reads through one LRU disk cache. A cache that cannot be opened (a
     * stale instance still holds the folder) degrades to plain network playback
     * rather than failing the stream; corrupt entries never fail a load either.
     */
    private fun cachedDataSource(base: DataSource.Factory): DataSource.Factory {
        val cache = mediaCache ?: runCatching {
            SimpleCache(
                File(context.cacheDir, "media3-cache"),
                LeastRecentlyUsedCacheEvictor(effectiveProfile(context).cacheBytes),
                StandaloneDatabaseProvider(context),
            )
        }.onFailure { android.util.Log.w("media3", "Media cache unavailable: $it") }.getOrNull()
            ?: return base
        mediaCache = cache
        return CacheDataSource.Factory()
            .setCache(cache)
            .setUpstreamDataSourceFactory(base)
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
    }

    /**
     * Media3 sniffs the container from the URL extension, which fails for the
     * query-string streams the scrapers hand back. Passing the type explicitly
     * avoids a pointless probe request.
     */
    private fun resolveMimeType(hint: String?, url: String): String? {
        val lower = hint?.lowercase() ?: ""
        if (lower.isNotEmpty()) {
            return when (lower) {
                "hls", "m3u8", "application/x-mpegurl", "application/vnd.apple.mpegurl" ->
                    MimeTypes.APPLICATION_M3U8
                "dash", "mpd", "application/dash+xml" -> MimeTypes.APPLICATION_MPD
                "mp4", "video/mp4" -> MimeTypes.VIDEO_MP4
                "mkv", "video/x-matroska" -> MimeTypes.VIDEO_MATROSKA
                "webm", "video/webm" -> MimeTypes.VIDEO_WEBM
                "ts", "mpegts", "video/mp2t" -> MimeTypes.VIDEO_MP2T
                else -> null
            }
        }
        val path = url.substringBefore('?').lowercase()
        return when {
            path.endsWith(".m3u8") -> MimeTypes.APPLICATION_M3U8
            path.endsWith(".mpd") -> MimeTypes.APPLICATION_MPD
            path.endsWith(".mkv") -> MimeTypes.VIDEO_MATROSKA
            path.endsWith(".webm") -> MimeTypes.VIDEO_WEBM
            path.endsWith(".ts") -> MimeTypes.VIDEO_MP2T
            path.endsWith(".mp4") -> MimeTypes.VIDEO_MP4
            else -> null
        }
    }

    // ── Transport ──────────────────────────────────────────────────────────

    @PluginMethod
    fun play(call: PluginCall) {
        activity.runOnUiThread {
            player?.playWhenReady = true
            call.resolve()
        }
    }

    @PluginMethod
    fun pause(call: PluginCall) {
        activity.runOnUiThread {
            player?.playWhenReady = false
            call.resolve()
        }
    }

    @PluginMethod
    fun stop(call: PluginCall) {
        activity.runOnUiThread {
            player?.stop()
            call.resolve()
        }
    }

    @PluginMethod
    fun seek(call: PluginCall) {
        val timeMs = call.data.optLong("timeMs", 0L)
        val absolute = call.getBoolean("absolute") ?: true
        activity.runOnUiThread {
            val exo = player ?: run {
                call.reject("Call initialize first.")
                return@runOnUiThread
            }
            if (absolute) {
                if (exo.playbackState == Player.STATE_IDLE) pendingSeekMs = timeMs
                else exo.seekTo(timeMs)
            } else {
                exo.seekTo((exo.currentPosition + timeMs).coerceAtLeast(0))
            }
            call.resolve()
        }
    }

    @PluginMethod
    fun setDubDialogueCut(call: PluginCall) {
        val enabled = call.getBoolean("enabled") == true
        val works = DubVoiceCut.works && player != null
        DubVoiceCut.target = if (enabled && works) 0.94f else 0f
        call.resolve(JSObject().put("works", works))
    }

    @PluginMethod
    fun setVolume(call: PluginCall) {
        val volume = call.getInt("volume") ?: 100
        activity.runOnUiThread {
            // Media3 takes 0..1, the UI works in 0..100 (and allows up to 130).
            player?.volume = (volume.coerceIn(0, 130) / 100f).coerceAtMost(1f)
            call.resolve()
        }
    }

    @PluginMethod
    fun setRate(call: PluginCall) {
        val rate = call.getDouble("rate") ?: 1.0
        activity.runOnUiThread {
            player?.setPlaybackSpeed(rate.toFloat().coerceIn(0.25f, 4f))
            call.resolve()
        }
    }

    @PluginMethod
    fun setMute(call: PluginCall) {
        val muted = call.getBoolean("muted") ?: false
        activity.runOnUiThread {
            player?.volume = if (muted) 0f else 1f
            call.resolve()
        }
    }

    @PluginMethod
    fun setNightMode(call: PluginCall) {
        nightMode = NightMode.fromSettingValue(call.getString("mode"))
        call.resolve()
    }

    /**
     * Values are clamped here as well as in JS: the bridge is also reachable
     * from a stale page, and a load control with min > max throws.
     */
    @PluginMethod
    fun setBufferSettings(call: PluginCall) {
        bufferSettings = PlaybackBufferSettings(
            enabled = call.getBoolean("enabled") == true,
            minBufferMs = call.getInt("minBufferMs") ?: 15_000,
            maxBufferMs = call.getInt("maxBufferMs") ?: 45_000,
            bufferForPlaybackMs = call.getInt("bufferForPlaybackMs") ?: 5_000,
            bufferForPlaybackAfterRebufferMs = call.getInt("bufferForPlaybackAfterRebufferMs") ?: 3_000,
            backBufferMs = call.getInt("backBufferMs") ?: 10_000,
            cacheSizeMb = call.getInt("cacheSizeMb") ?: 0,
        )
        call.resolve()
    }

    private fun effectiveProfile(context: Context): BufferProfile =
        bufferSettings.resolve(PlaybackBufferTuning.profileFor(context))

    // ── Tracks ─────────────────────────────────────────────────────────────

    @PluginMethod
    fun getTracks(call: PluginCall) {
        activity.runOnUiThread {
            val exo = player ?: run {
                call.reject("Call initialize first.")
                return@runOnUiThread
            }
            try {
                call.resolve(JSObject().put("tracks", describeTracks(exo.currentTracks)))
            } catch (e: Throwable) {
                call.reject("Could not read tracks: ${e.message}")
            }
        }
    }

    private fun describeTracks(tracks: Tracks): JSArray {
        val array = JSArray()
        var index = 0
        for (group in tracks.groups) {
            val type = when (group.type) {
                C.TRACK_TYPE_AUDIO -> "audio"
                C.TRACK_TYPE_TEXT -> "sub"
                C.TRACK_TYPE_VIDEO -> "video"
                else -> "other"
            }
            for (i in 0 until group.length) {
                val format = group.getTrackFormat(i)
                array.put(
                    JSObject()
                        .put("id", index)
                        .put("type", type)
                        .put("title", format.label ?: "")
                        .put("lang", format.language ?: "")
                        .put("codec", format.sampleMimeType ?: "")
                        .put("selected", group.isTrackSelected(i))
                        .put("external", format.id?.startsWith("external") ?: false),
                )
                index++
            }
        }
        return array
    }

    @PluginMethod
    fun selectTrack(call: PluginCall) {
        val type = call.getString("type") ?: "audio"
        val id = call.getInt("id") ?: -1

        activity.runOnUiThread {
            val exo = player ?: run {
                call.reject("Call initialize first.")
                return@runOnUiThread
            }
            try {
                val trackType = when (type) {
                    "audio" -> C.TRACK_TYPE_AUDIO
                    "sub" -> C.TRACK_TYPE_TEXT
                    "video" -> C.TRACK_TYPE_VIDEO
                    else -> C.TRACK_TYPE_AUDIO
                }

                val builder = exo.trackSelectionParameters.buildUpon()
                if (id < 0) {
                    // -1 means "off" for subtitles and "auto" for audio/video.
                    if (trackType == C.TRACK_TYPE_TEXT) {
                        builder.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                    } else {
                        builder.clearOverridesOfType(trackType)
                    }
                } else {
                    val target = findTrackGroup(exo.currentTracks, trackType, id)
                    if (target == null) {
                        call.reject("No $type track with id $id.")
                        return@runOnUiThread
                    }
                    builder.setTrackTypeDisabled(trackType, false)
                    builder.setOverrideForType(TrackSelectionOverride(target.group.mediaTrackGroup, target.indexInGroup))
                }
                exo.trackSelectionParameters = builder.build()
                call.resolve()
            } catch (e: Throwable) {
                call.reject("Could not select the $type track: ${e.message}")
            }
        }
    }

    private data class LocatedTrack(
        val group: androidx.media3.common.Tracks.Group,
        val indexInGroup: Int,
    )

    /**
     * The JS side sees one flat list, so an id has to be mapped back to the
     * (group, index) pair Media3's override API wants.
     */
    private fun findTrackGroup(tracks: Tracks, trackType: Int, flatId: Int): LocatedTrack? {
        var index = 0
        for (group in tracks.groups) {
            if (group.type != trackType) {
                // Still count these: ids are global across every track type.
                index += group.length
                continue
            }
            for (i in 0 until group.length) {
                if (index == flatId) return LocatedTrack(group, i)
                index++
            }
        }
        return null
    }

    @PluginMethod
    fun addSubtitle(call: PluginCall) {
        val url = call.getString("url")
        if (url.isNullOrBlank()) {
            call.reject("addSubtitle needs a url.")
            return
        }
        activity.runOnUiThread {
            try {
                val exo = player ?: run {
                    call.reject("Call initialize first.")
                    return@runOnUiThread
                }
                val current = exo.currentMediaItem ?: run {
                    call.reject("No media loaded.")
                    return@runOnUiThread
                }

                val subConfig = MediaItem.SubtitleConfiguration.Builder(android.net.Uri.parse(url))
                    .setMimeType(subtitleMimeType(url))
                    .setLanguage("und")
                    .setSelectionFlags(C.SELECTION_FLAG_DEFAULT)
                    .build()

                // Replacing the item restarts playback, so carry the position
                // across — losing the user's place when they pick a subtitle is
                // a bug, not an acceptable cost.
                val position = exo.currentPosition
                val wasPlaying = exo.playWhenReady

                val rebuilt = current.buildUpon().setSubtitleConfigurations(listOf(subConfig)).build()
                exo.setMediaItem(rebuilt, position)
                exo.playWhenReady = wasPlaying
                exo.prepare()
                call.resolve()
            } catch (e: Throwable) {
                call.reject("Could not add the subtitle: ${e.message}")
            }
        }
    }

    private fun subtitleMimeType(url: String): String {
        val path = url.substringBefore('?').lowercase()
        return when {
            path.endsWith(".srt") -> MimeTypes.APPLICATION_SUBRIP
            path.endsWith(".vtt") -> MimeTypes.TEXT_VTT
            path.endsWith(".ssa") || path.endsWith(".ass") -> MimeTypes.TEXT_SSA
            else -> MimeTypes.APPLICATION_SUBRIP
        }
    }

    // ── Stats ──────────────────────────────────────────────────────────────

    @PluginMethod
    fun getStats(call: PluginCall) {
        activity.runOnUiThread {
            val exo = player ?: run {
                call.reject("Call initialize first.")
                return@runOnUiThread
            }
            val stats = JSObject()
                .put("positionMs", exo.currentPosition)
                .put("durationMs", if (exo.duration > 0) exo.duration else 0)
                .put("bufferedMs", exo.bufferedPosition)
                .put("bitrate", exo.currentTracks.groups.sumOf { group ->
                    if (group.type == C.TRACK_TYPE_VIDEO && group.length > 0) {
                        group.getTrackFormat(0).bitrate
                    } else 0
                })
                .put("droppedFrames", exo.videoDecoderCounters?.droppedBufferCount ?: 0)
                .put("isLive", exo.isCurrentMediaItemLive)
                .put("paused", !exo.playWhenReady)
            call.resolve(stats)
        }
    }

    private fun emitProgress() {
        val exo = player ?: return
        notifyListeners(
            "progress",
            JSObject()
                .put("positionMs", exo.currentPosition)
                .put("durationMs", if (exo.duration > 0) exo.duration else 0)
                .put("bufferedMs", exo.bufferedPosition),
        )
    }

    override fun handleOnPause() {
        // A backgrounded activity must not keep decoding; Android kills the
        // process rather than let that happen, and the WebView keeps the
        // position anyway so resuming is cheap.
        activity.runOnUiThread {
            if (player?.playWhenReady == true) {
                player?.pause()
                notifyListeners("pausedForBackground", JSObject().put("paused", true))
            }
        }
    }

    override fun handleOnDestroy() {
        releasePlayer()
        cronetExecutor.shutdownNow()
    }

    private companion object {
        /** The activity's opaque backdrop; detach restores exactly this. */
        val OPAQUE_BACKDROP = Color.parseColor("#090A0C")

        /** Desktop Chrome UA; some CDNs 403 on a WebView UA. */
        const val DEFAULT_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"

        /** Upstream's SeekParameters tolerance (300 ms) for on-demand playback. */
        const val VOD_SEEK_TOLERANCE_US = 300_000L
    }
}
