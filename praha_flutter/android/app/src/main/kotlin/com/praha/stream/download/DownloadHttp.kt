package com.praha.stream.download

import okhttp3.Dns
import okhttp3.OkHttpClient
import java.io.IOException
import java.net.InetAddress
import java.net.Proxy
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit

internal object DownloadHttp {
    const val USER_AGENT = "PRAHA-STREAM"

    /** This device, its network, and the addresses that only exist inside one. */
    @JvmStatic
    fun isPrivateAddress(address: InetAddress?): Boolean {
        if (address == null) return true
        if (address.isAnyLocalAddress || address.isLoopbackAddress || address.isLinkLocalAddress ||
            address.isSiteLocalAddress || address.isMulticastAddress
        ) return true
        val bytes = address.address
        if (bytes != null && bytes.size == 4) {
            val a = bytes[0].toInt() and 0xff
            val b = bytes[1].toInt() and 0xff
            if (a == 0) return true
            if (a == 172 && b in 16..31) return true
            if (a == 100 && b in 64..127) return true
            if (a >= 224) return true
        }
        return false
    }

    val client = OkHttpClient.Builder()
        .proxy(Proxy.NO_PROXY)
        .dns { hostname ->
            Dns.SYSTEM.lookup(hostname).also { addresses ->
                if (addresses.any { isPrivateAddress(it) }) throw UnknownHostException("Private download host")
            }
        }
        .addNetworkInterceptor { chain ->
            // Numeric hosts can skip the DNS callback.
            val request = chain.request()
            val address = chain.connection()?.route()?.socketAddress?.address
            if (isPrivateAddress(address) || request.url.username.isNotEmpty() ||
                request.url.password.isNotEmpty()) throw IOException("Blocked download address")
            chain.proceed(request)
        }
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()
}
