package com.praha.stream.media3

import androidx.media3.common.PlaybackException
import androidx.media3.datasource.HttpDataSource
import java.io.EOFException

/**
 * Ported from NuvioMobile's PlaybackErrorMessages.kt / PlaybackStallResume.kt.
 *
 * Media3 reports the cause of a failure only as an error code and a message, but the JS side can
 * show a much better sentence ("the link expired") and retry the right failures (a dropped
 * connection) when it knows the HTTP status and whether the source can be reopened.
 */
object PlaybackErrors {

    private val REOPENABLE_CODES = setOf(
        PlaybackException.ERROR_CODE_IO_UNSPECIFIED,
        PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED,
        PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT,
        PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE,
    )

    /** The HTTP status behind [error], when the request was answered, else null. */
    fun httpStatus(error: Throwable): Int? {
        var cause: Throwable? = error
        var depth = 0
        while (cause != null && depth < 8) {
            if (cause is HttpDataSource.InvalidResponseCodeException) return cause.responseCode
            cause = cause.cause
            depth++
        }
        return null
    }

    /**
     * True when reopening the same source at the current position can succeed: the connection
     * closed under a stream that was already playing, or the server no longer serves the byte
     * range it was reading.
     */
    fun isReopenable(error: PlaybackException): Boolean {
        if (error.errorCode in REOPENABLE_CODES) return true
        var cause: Throwable? = error.cause
        var depth = 0
        while (cause != null && depth < 8) {
            if (cause is EOFException) return true
            cause = cause.cause
            depth++
        }
        return false
    }
}
