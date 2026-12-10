package com.praha.stream.media3

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.TransferListener

/**
 * Ported from NuvioMobile's PlayerPlaybackNetworking.kt.
 *
 * A few CDNs answer 403/428 to the desktop Chrome UA the player normally sends but serve a small
 * set of player UAs. This wrapper retries the request once with that fallback UA, and remembers
 * (bounded to [UserAgentFallback.MAX_HOSTS] hosts) which hosts needed it so later segments go
 * straight to the UA that works instead of paying a failed request each time.
 */
object UserAgentFallback {

    const val FALLBACK_USER_AGENT = "PRAHAPlayer/1.0 (Android; Media3)"

    /** Statuses that mean "we do not serve this client", not "this file is gone". */
    val RETRY_STATUSES = setOf(403, 428)

    const val MAX_HOSTS = 64

    private val hosts = LinkedHashMap<String, Boolean>(16, 0.75f)

    @Synchronized
    fun remembers(host: String): Boolean = host.isNotEmpty() && hosts.containsKey(host)

    @Synchronized
    fun remember(host: String) {
        if (host.isEmpty()) return
        hosts.remove(host)
        hosts[host] = true
        while (hosts.size > MAX_HOSTS) {
            val oldest = hosts.keys.firstOrNull() ?: break
            hosts.remove(oldest)
        }
    }
}

@OptIn(UnstableApi::class)
internal class UserAgentFallbackDataSource(
    private val primaryFactory: DataSource.Factory,
    private val fallbackFactory: DataSource.Factory,
) : DataSource {

    private var active: DataSource? = null
    private val transferListeners = ArrayList<TransferListener>()

    override fun addTransferListener(transferListener: TransferListener) {
        transferListeners += transferListener
        active?.addTransferListener(transferListener)
    }

    override fun open(dataSpec: DataSpec): Long {
        val host = dataSpec.uri.host.orEmpty()
        val primaryIsFallback = UserAgentFallback.remembers(host)
        val factory = if (primaryIsFallback) fallbackFactory else primaryFactory
        try {
            return start(factory, dataSpec)
        } catch (e: HttpDataSource.InvalidResponseCodeException) {
            if (primaryIsFallback || e.responseCode !in UserAgentFallback.RETRY_STATUSES) throw e
            close()
            UserAgentFallback.remember(host)
            return start(fallbackFactory, dataSpec)
        }
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        val source = active ?: return C.RESULT_END_OF_INPUT
        return source.read(buffer, offset, length)
    }

    override fun getUri(): Uri? = active?.uri

    override fun getResponseHeaders(): Map<String, List<String>> = active?.responseHeaders ?: emptyMap()

    override fun close() {
        val source = active
        active = null
        source?.close()
    }

    private fun start(factory: DataSource.Factory, dataSpec: DataSpec): Long {
        val source = factory.createDataSource()
        transferListeners.forEach(source::addTransferListener)
        active = source
        return source.open(dataSpec)
    }

    class Factory(
        private val primaryFactory: DataSource.Factory,
        private val fallbackFactory: DataSource.Factory,
    ) : DataSource.Factory {
        override fun createDataSource(): DataSource =
            UserAgentFallbackDataSource(primaryFactory, fallbackFactory)
    }
}
