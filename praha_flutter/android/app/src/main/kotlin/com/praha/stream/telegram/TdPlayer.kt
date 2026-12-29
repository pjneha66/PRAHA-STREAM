package com.praha.stream.telegram

import android.content.Context
import android.view.View
import android.widget.FrameLayout
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONObject

/**
 * Media3 playing Telegram account videos (`hikari-td://file?id=…`) inside the
 * Flutter player: the same TdDataSourceFactory the download dialog uses, in a
 * platform view the Flutter screen drives over `praha/td`.
 */
@OptIn(UnstableApi::class)
class TdPlayerPlatformView(context: Context) : PlatformView, Player.Listener {
    private val player: ExoPlayer = ExoPlayer.Builder(context)
        .setMediaSourceFactory(DefaultMediaSourceFactory(TdDataSourceFactory(DefaultDataSource.Factory(context))))
        .build()
    private val playerView: PlayerView = PlayerView(context).apply {
        this.player = this@TdPlayerPlatformView.player
        useController = false
    }
    private val container = FrameLayout(context).apply {
        setBackgroundColor(android.graphics.Color.BLACK)
        addView(playerView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
    }

    private var error: String? = null
    private var ended = false

    init {
        player.addListener(this)
        active = this
    }

    override fun getView(): View = container

    override fun onPlayerError(e: PlaybackException) {
        error = e.message ?: "Could not play this Telegram video."
    }

    override fun onPlaybackStateChanged(state: Int) {
        if (state == Player.STATE_ENDED) ended = true
    }

    fun load(uri: String) {
        error = null
        ended = false
        player.setMediaItem(MediaItem.fromUri(uri))
        player.prepare()
        player.playWhenReady = true
    }

    fun play() {
        player.playWhenReady = true
        player.play()
    }

    fun pause() {
        player.playWhenReady = false
        player.pause()
    }

    fun seek(positionMs: Long) {
        player.seekTo(positionMs.coerceAtLeast(0))
    }

    fun release() {
        player.removeListener(this)
        runCatching { player.stop() }
        runCatching { player.clearMediaItems() }
        runCatching { player.release() }
        if (active === this) active = null
    }

    fun state(): JSONObject {
        val duration = player.duration
        return JSONObject()
            .put("positionMs", player.currentPosition.coerceAtLeast(0))
            .put("durationMs", if (duration > 0) duration else 0)
            .put("paused", !player.isPlaying)
            .put("ended", ended)
            .put("error", error ?: JSONObject.NULL)
    }

    override fun dispose() {
        release()
    }

    companion object {
        @Volatile
        private var active: TdPlayerPlatformView? = null

        fun load(uri: String) = active?.load(uri)
        fun play() = active?.play()
        fun pause() = active?.pause()
        fun seek(positionMs: Long) = active?.seek(positionMs)
        fun stop() {
            active?.pause()
            active?.seek(0)
        }
        fun state(): JSONObject = active?.state() ?: JSONObject().put("positionMs", 0).put("durationMs", 0)
            .put("paused", true).put("ended", false).put("error", JSONObject.NULL)
    }
}

class TdPlayerPlatformViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView = TdPlayerPlatformView(context)
}
