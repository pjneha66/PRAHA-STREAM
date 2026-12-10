package com.praha.stream.nowplaying

/**
 * What the lock-screen card shows. Kept in a singleton because the foreground
 * service outlives a single bridge call and both the service and the plugin
 * need the latest snapshot.
 */
data class NowPlayingPayload(
    val title: String,
    val subtitle: String?,
    val artworkUrl: String?,
    val isPlaying: Boolean,
    val positionMs: Long,
    val durationMs: Long,
)

object NowPlayingState {
    @Volatile
    var payload: NowPlayingPayload? = null
}
