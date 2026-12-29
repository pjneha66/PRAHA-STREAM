package com.praha.stream.download

import okhttp3.OkHttpClient
import java.net.Proxy
import java.util.concurrent.TimeUnit

/** The OkHttp client Hiki package downloads use (no proxy, bounded timeouts). */
internal object DownloadHttp {
    const val USER_AGENT = "PRAHA-STREAM"

    val client = OkHttpClient.Builder()
        .proxy(Proxy.NO_PROXY)
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()
}
