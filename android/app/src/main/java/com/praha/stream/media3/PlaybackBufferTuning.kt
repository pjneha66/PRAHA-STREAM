package com.praha.stream.media3

import android.app.ActivityManager
import android.content.Context

/**
 * Ported from NuvioMobile's RAM-tiered buffer caps.
 *
 * The large read-ahead that makes torrent streaming smooth is also the fastest way to get a
 * low-end phone's player killed: the same 120 s buffer and 512 MiB cache that help a flagship
 * exhaust a 2 GB device. The tiers scale read-ahead, the retained back buffer and the disk cache
 * with the memory the device actually reports.
 */
data class BufferProfile(
    val minBufferMs: Int,
    val maxBufferMs: Int,
    val bufferForPlaybackMs: Int,
    val bufferForPlaybackAfterRebufferMs: Int,
    val backBufferMs: Int,
    val cacheBytes: Long,
)

object PlaybackBufferTuning {

    val LOW = BufferProfile(
        minBufferMs = 15_000,
        maxBufferMs = 30_000,
        bufferForPlaybackMs = 750,
        bufferForPlaybackAfterRebufferMs = 2_500,
        backBufferMs = 10_000,
        cacheBytes = 128L * 1024 * 1024,
    )

    val MID = BufferProfile(
        minBufferMs = 15_000,
        maxBufferMs = 45_000,
        bufferForPlaybackMs = 750,
        bufferForPlaybackAfterRebufferMs = 2_500,
        backBufferMs = 20_000,
        cacheBytes = 256L * 1024 * 1024,
    )

    val HIGH = BufferProfile(
        minBufferMs = 20_000,
        maxBufferMs = 120_000,
        bufferForPlaybackMs = 750,
        bufferForPlaybackAfterRebufferMs = 2_500,
        backBufferMs = 30_000,
        cacheBytes = 512L * 1024 * 1024,
    )

    private const val MB = 1024L * 1024L
    private const val MID_THRESHOLD_BYTES = 2_300L * MB
    private const val HIGH_THRESHOLD_BYTES = 4_800L * MB

    fun profileFor(context: Context): BufferProfile {
        val info = ActivityManager.MemoryInfo()
        return try {
            val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            manager.getMemoryInfo(info)
            tier(info.totalMem)
        } catch (e: Throwable) {
            // No memory figure is a guess; the smallest profile is the safe guess.
            LOW
        }
    }

    fun tier(totalMemoryBytes: Long): BufferProfile = when {
        totalMemoryBytes <= 0 -> LOW
        totalMemoryBytes < MID_THRESHOLD_BYTES -> LOW
        totalMemoryBytes < HIGH_THRESHOLD_BYTES -> MID
        else -> HIGH
    }
}
