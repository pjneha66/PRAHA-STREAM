package com.praha.stream.nowplaying

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.praha.stream.MainActivity
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Lock-screen and notification controls for every native engine.
 *
 * Ported from NuvioMobile's PlayerNowPlayingService/Controller. The player
 * itself stays in JS (mpv or Media3), so the service never touches a player:
 * notification and headset buttons are forwarded to the bridge listener, which
 * calls the same play/pause/seek the on-screen controls use.
 */
class PrahaNowPlayingService : Service() {

    private var started = false
    private lateinit var mediaSession: MediaSession
    private var artworkUrl: String? = null
    private var artwork: Bitmap? = null
    /** Progress ticks arrive about once a second; only state changes re-post. */
    private var publishedMetadataKey: String? = null
    private var publishedNotificationKey: String? = null
    private val artworkExecutor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "praha-nowplaying-artwork").apply { isDaemon = true }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        createChannel(this)
        mediaSession = MediaSession(this, TAG).apply {
            setFlags(
                MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS,
            )
            setCallback(
                object : MediaSession.Callback() {
                    override fun onPlay() = dispatch("play", null)

                    override fun onPause() = dispatch("pause", null)

                    override fun onStop() = dispatch("pause", null)

                    override fun onSeekTo(pos: Long) = dispatch("seekTo", pos.coerceAtLeast(0L))

                    override fun onFastForward() = dispatch("seekBy", SEEK_STEP_MS)

                    override fun onRewind() = dispatch("seekBy", -SEEK_STEP_MS)
                },
                Handler(Looper.getMainLooper()),
            )
            setSessionActivity(contentIntent(this@PrahaNowPlayingService))
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val payload = NowPlayingState.payload
        if (payload == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        refresh(payload)
        if (!started) {
            try {
                val notification = buildNotification(payload)
                if (Build.VERSION.SDK_INT >= 29) {
                    startForeground(
                        NOTIFICATION_ID,
                        notification,
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                    )
                } else {
                    startForeground(NOTIFICATION_ID, notification)
                }
                started = true
            } catch (e: Throwable) {
                Log.w(TAG, "Unable to promote the now-playing service", e)
                stopSelf(startId)
                return START_NOT_STICKY
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        instance = null
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
        else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        runCatching { mediaSession.release() }
        artworkExecutor.shutdownNow()
        super.onDestroy()
    }

    /** Rebuilds the session metadata/state and the notification from the latest payload. */
    fun refreshNow() {
        val payload = NowPlayingState.payload ?: return
        refresh(payload)
    }

    private fun refresh(payload: NowPlayingPayload) {
        loadArtwork(payload.artworkUrl)
        val metadataKey = "${payload.title}|${payload.subtitle}|${payload.durationMs}|${artwork != null}"
        if (metadataKey != publishedMetadataKey) {
            publishedMetadataKey = metadataKey
            publishMetadata(payload)
        }
        publishPlaybackState(payload)
        val notificationKey = "${payload.title}|${payload.subtitle}|${payload.isPlaying}|${artwork != null}"
        if (notificationKey == publishedNotificationKey) return
        publishedNotificationKey = notificationKey
        runCatching {
            getSystemService(NotificationManager::class.java)?.notify(NOTIFICATION_ID, buildNotification(payload))
        }.onFailure { Log.w(TAG, "Unable to publish the now-playing notification", it) }
    }

    private fun publishMetadata(payload: NowPlayingPayload) {
        val builder = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, payload.title)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, payload.title)
        payload.subtitle?.let { subtitle ->
            builder.putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle)
            builder.putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, subtitle)
        }
        if (payload.durationMs > 0) {
            builder.putLong(MediaMetadata.METADATA_KEY_DURATION, payload.durationMs)
        }
        val art = artwork?.takeIf { !it.isRecycled }
        val metadata = if (art != null) {
            MediaMetadata.Builder(builder.build())
                .putBitmap(MediaMetadata.METADATA_KEY_ART, art)
                .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, art)
                .putBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON, art)
                .build()
        } else {
            builder.build()
        }
        runCatching { mediaSession.setMetadata(metadata) }
    }

    private fun publishPlaybackState(payload: NowPlayingPayload) {
        val state = when {
            payload.durationMs > 0 && payload.positionMs >= payload.durationMs - 1_000 -> PlaybackState.STATE_STOPPED
            payload.isPlaying -> PlaybackState.STATE_PLAYING
            else -> PlaybackState.STATE_PAUSED
        }
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_FAST_FORWARD or
            PlaybackState.ACTION_REWIND or
            PlaybackState.ACTION_STOP
        runCatching {
            mediaSession.setPlaybackState(
                PlaybackState.Builder()
                    .setActions(actions)
                    .setState(
                        state,
                        payload.positionMs.coerceAtLeast(0L),
                        if (payload.isPlaying) 1f else 0f,
                        SystemClock.elapsedRealtime(),
                    )
                    .build(),
            )
        }
    }

    private fun loadArtwork(urlString: String?) {
        if (urlString == artworkUrl) return
        artworkUrl = urlString
        artwork = null
        if (urlString.isNullOrBlank()) return
        artworkExecutor.execute {
            val bitmap = runCatching { downloadArtwork(urlString) }
                .onFailure { Log.w(TAG, "Failed to load now-playing artwork", it) }
                .getOrNull()
                ?: return@execute
            Handler(Looper.getMainLooper()).post {
                if (artworkUrl != urlString || instance !== this@PrahaNowPlayingService) return@post
                artwork = bitmap
                dispatchRefresh()
            }
        }
    }

    private fun dispatchRefresh() {
        val main = Handler(Looper.getMainLooper())
        if (Looper.myLooper() == Looper.getMainLooper()) refreshNow() else main.post { refreshNow() }
    }

    private fun buildNotification(payload: NowPlayingPayload): Notification {
        val app = applicationContext
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(app, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(app)
        }
        val playPause = if (payload.isPlaying) {
            Notification.Action.Builder(
                android.R.drawable.ic_media_pause,
                "Pause",
                actionIntent(app, ACTION_PAUSE, 2),
            ).build()
        } else {
            Notification.Action.Builder(
                android.R.drawable.ic_media_play,
                "Play",
                actionIntent(app, ACTION_PLAY, 2),
            ).build()
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(payload.title)
            .setContentText(payload.subtitle)
            .setLargeIcon(artwork?.takeIf { !it.isRecycled })
            .setContentIntent(contentIntent(app))
            .setCategory(Notification.CATEGORY_TRANSPORT)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(payload.isPlaying)
            .setShowWhen(false)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_rew,
                    "Rewind 10 seconds",
                    actionIntent(app, ACTION_REWIND, 1),
                ).build(),
            )
            .addAction(playPause)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_ff,
                    "Forward 10 seconds",
                    actionIntent(app, ACTION_FAST_FORWARD, 3),
                ).build(),
            )
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2),
            )
            .build()
    }

    private fun dispatch(action: String, value: Long?) {
        listener?.invoke(action, value)
    }

    companion object {
        private const val TAG = "PrahaNowPlaying"
        private const val CHANNEL_ID = "praha_playback"
        private const val NOTIFICATION_ID = 0x5052
        private const val SEEK_STEP_MS = 10_000L

        private const val ACTION_PLAY = "com.praha.stream.nowplaying.PLAY"
        private const val ACTION_PAUSE = "com.praha.stream.nowplaying.PAUSE"
        private const val ACTION_REWIND = "com.praha.stream.nowplaying.REWIND"
        private const val ACTION_FAST_FORWARD = "com.praha.stream.nowplaying.FAST_FORWARD"

        @Volatile private var instance: PrahaNowPlayingService? = null

        /** Set by PrahaNowPlayingPlugin; receives play/pause/seek from the OS. */
        @Volatile var listener: ((String, Long?) -> Unit)? = null

        fun publish(context: Context) {
            val app = context.applicationContext
            val current = instance
            if (current != null) {
                Handler(Looper.getMainLooper()).post { current.refreshNow() }
                return
            }
            val intent = Intent(app, PrahaNowPlayingService::class.java)
            runCatching {
                if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(intent)
                else app.startService(intent)
            }.onFailure { Log.w(TAG, "Unable to start the now-playing service", it) }
        }

        fun hide(context: Context) {
            val app = context.applicationContext
            instance?.let { service -> Handler(Looper.getMainLooper()).post { service.stopSelf() } }
            runCatching {
                app.getSystemService(NotificationManager::class.java)?.cancel(NOTIFICATION_ID)
            }
        }

        internal fun dispatchAction(action: String?) {
            when (action) {
                ACTION_PLAY -> listener?.invoke("play", null)
                ACTION_PAUSE -> listener?.invoke("pause", null)
                ACTION_REWIND -> listener?.invoke("seekBy", -SEEK_STEP_MS)
                ACTION_FAST_FORWARD -> listener?.invoke("seekBy", SEEK_STEP_MS)
            }
        }

        private fun actionIntent(context: Context, action: String, requestCode: Int): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                requestCode,
                Intent(context, PrahaNowPlayingActionReceiver::class.java).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

        internal fun contentIntent(context: Context): PendingIntent {
            val launch = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            return PendingIntent.getActivity(
                context,
                0,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun createChannel(context: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Playback", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Media playback controls"
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                },
            )
        }

        private const val MAX_ARTWORK_BYTES = 12 * 1024 * 1024
        private const val MAX_ARTWORK_EDGE_PX = 1_024

        private fun downloadArtwork(urlString: String): Bitmap? {
            val connection = (URL(urlString).openConnection() as HttpURLConnection).apply {
                connectTimeout = 10_000
                readTimeout = 15_000
                instanceFollowRedirects = true
                requestMethod = "GET"
                setRequestProperty("Accept", "image/*")
            }
            return try {
                connection.connect()
                if (connection.responseCode !in 200..299) return null
                val bytes = connection.inputStream.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                    var total = 0
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        total += read
                        if (total > MAX_ARTWORK_BYTES) return null
                        output.write(buffer, 0, read)
                    }
                    output.toByteArray()
                }
                decodeSampledBitmap(bytes, MAX_ARTWORK_EDGE_PX)
            } finally {
                connection.disconnect()
            }
        }

        private fun decodeSampledBitmap(bytes: ByteArray, maxEdgePx: Int): Bitmap? {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sampleSize = 1
            while (bounds.outWidth / sampleSize > maxEdgePx || bounds.outHeight / sampleSize > maxEdgePx) {
                sampleSize *= 2
            }
            val options = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        }
    }
}

class PrahaNowPlayingActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        PrahaNowPlayingService.dispatchAction(intent.action)
    }
}
