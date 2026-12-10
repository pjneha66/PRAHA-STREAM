package com.praha.stream.media3

/**
 * User overrides for Media3's load control, sanitized per NuvioMobile's clamps.
 *
 * The RAM-tier profile stays the default; an enabled override only replaces
 * values and is itself clamped to a range no phone should suffer from. Cache
 * size is capped at the tier's disk budget, so the override can shrink the
 * cache but never grow it past what the device was sized for.
 */
data class PlaybackBufferSettings(
    val enabled: Boolean = false,
    val minBufferMs: Int = 15_000,
    val maxBufferMs: Int = 45_000,
    val bufferForPlaybackMs: Int = 5_000,
    val bufferForPlaybackAfterRebufferMs: Int = 3_000,
    val backBufferMs: Int = 10_000,
    val cacheSizeMb: Int = 0,
) {
    fun resolve(profile: BufferProfile): BufferProfile {
        if (!enabled) return profile
        val minMs = minBufferMs.coerceIn(MIN_DURATION_MS, MAX_DURATION_MS)
        val maxMs = maxBufferMs.coerceIn(minMs, MAX_DURATION_MS)
        return profile.copy(
            minBufferMs = minMs,
            maxBufferMs = maxMs,
            bufferForPlaybackMs = bufferForPlaybackMs.coerceIn(MIN_START_MS, minMs),
            bufferForPlaybackAfterRebufferMs =
                bufferForPlaybackAfterRebufferMs.coerceIn(MIN_START_MS, maxOf(minMs, MAX_REBUFFER_MS)),
            backBufferMs = backBufferMs.coerceIn(0, MAX_BACK_MS),
            cacheBytes = if (cacheSizeMb > 0) {
                cacheSizeMb.coerceIn(MIN_CACHE_MB, (profile.cacheBytes / MB).toInt().coerceAtLeast(MIN_CACHE_MB))
                    .toLong() * MB
            } else {
                profile.cacheBytes
            },
        )
    }

    companion object {
        private const val MB = 1024L * 1024L
        const val MIN_DURATION_MS = 5_000
        const val MAX_DURATION_MS = 300_000
        const val MIN_START_MS = 1_000
        const val MAX_REBUFFER_MS = 120_000
        const val MAX_BACK_MS = 120_000
        const val MIN_CACHE_MB = 64
    }
}
