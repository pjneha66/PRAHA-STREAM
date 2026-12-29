package com.praha.stream

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.speech.tts.TextToSpeech
import android.util.Rational
import com.praha.stream.nowplaying.NowPlayingPayload
import com.praha.stream.nowplaying.NowPlayingState
import com.praha.stream.nowplaying.PrahaNowPlayingService
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

class MainActivity : com.lagradost.cloudstream3.MainActivity() {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingSpeak: Triple<String, String, Double>? = null
    private var nowPlayingChannel: MethodChannel? = null

    private val nativeExecutor: ThreadPoolExecutor = ThreadPoolExecutor(
        4, 4, 30L, TimeUnit.SECONDS, LinkedBlockingQueue<Runnable>(64)
    )

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        com.lagradost.cloudstream3.CommonActivity.activity = this
    }

    private fun ensureTts() {
        if (tts != null) return
        tts = TextToSpeech(applicationContext) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            val pending = pendingSpeak
            pendingSpeak = null
            if (ttsReady && pending != null) speakNow(pending.first, pending.second, pending.third)
        }
    }

    private fun speakNow(text: String, language: String, rate: Double) {
        val engine = tts ?: return
        if (!ttsReady) {
            pendingSpeak = Triple(text, language, rate)
            return
        }
        try {
            engine.language = Locale.forLanguageTag(language)
        } catch (_: Exception) {
        }
        engine.setSpeechRate(rate.toFloat())
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "praha-dub")
    }

    private fun asJsonArray(value: Any?): JSONArray? {
        if (value == null) return null
        if (value is JSONArray) return value
        val list = value as? List<*> ?: return null
        return JSONArray(list)
    }

    private fun asJsonObject(value: Any?): JSONObject = when (value) {
        is JSONObject -> value
        is Map<*, *> -> JSONObject(value)
        is String -> JSONObject(value)
        else -> JSONObject()
    }

    /**
     * The native side of the Dart bridge: CloudStream extensions, Hikari
     * packages and the bundled TorrServer process. Every call blocks on native
     * or extension work, so it runs on a worker pool and answers on the UI
     * thread.
     */
    private fun dispatchNative(method: String, args: List<Any?>): Any? {
        fun str(i: Int) = args.getOrNull(i)?.toString() ?: ""
        fun bool(i: Int, def: Boolean) = args.getOrNull(i) as? Boolean ?: def
        return when (method) {
            "csRepositories" -> com.praha.stream.cloudstream.CsBridge.repositories().toString()
            "csAddRepository" -> com.praha.stream.cloudstream.CsBridge.addRepository(str(0)).toString()
            "csRemoveRepository" -> {
                com.praha.stream.cloudstream.CsBridge.removeRepository(str(0))
                null
            }
            "csRepoPlugins" -> com.praha.stream.cloudstream.CsBridge.repoPlugins(str(0)).toString()
            "csPlugins" -> com.praha.stream.cloudstream.CsBridge.plugins().toString()
            "csInstallPlugin" -> com.praha.stream.cloudstream.CsBridge.installPlugin(str(0), str(1))
            "csUninstallPlugin" -> {
                com.praha.stream.cloudstream.CsBridge.uninstallPlugin(str(0))
                null
            }
            "csUpdatePlugins" -> com.praha.stream.cloudstream.CsBridge.updateAll().toString()
            "csInstallMissing" -> com.praha.stream.cloudstream.CsBridge
                .installMissing(bool(0, false), asJsonArray(args.getOrNull(1))).toString()
            "csSideload" -> com.praha.stream.cloudstream.CsBridge.sideload(str(0))
            "csProviders" -> com.praha.stream.cloudstream.CsBridge.providers().toString()
            "csHome" -> com.praha.stream.cloudstream.CsBridge.home(asJsonArray(args.getOrNull(0))).toString()
            "csCatalogs" -> com.praha.stream.cloudstream.CsBridge.catalogs(asJsonArray(args.getOrNull(0))).toString()
            "csSetCatalogEnabled" -> {
                com.praha.stream.cloudstream.CsBridge.setCatalogEnabled(str(0), str(1), bool(2, true))
                null
            }
            "csSearch" -> com.praha.stream.cloudstream.CsBridge
                .search(str(0), asJsonArray(args.getOrNull(1))).toString()
            "csLoad" -> com.praha.stream.cloudstream.CsBridge.load(str(0), str(1)).toString()
            "csLinks" -> com.praha.stream.cloudstream.CsBridge.links(str(0), str(1)).toString()
            "csPrefetch" -> {
                com.praha.stream.cloudstream.CsBridge.prefetch(str(0), str(1))
                null
            }
            "csSettings" -> com.praha.stream.cloudstream.CsBridge.settings().toString()
            "csSetSettings" -> {
                com.praha.stream.cloudstream.CsBridge.setSettings(asJsonObject(args.getOrNull(0)))
                null
            }
            "csOpenPluginFile" -> com.praha.stream.cloudstream.CsBridge.pluginFile(str(0))
            "csJsDelivr" -> com.praha.stream.cloudstream.CsBridge.jsDelivr()
            "csSetJsDelivr" -> {
                com.praha.stream.cloudstream.CsBridge.setJsDelivr(bool(0, false))
                null
            }
            "hikiRepo", "hikiInstall", "hikiInstalled", "hikiSetEnabled", "hikiProviders",
            "hikiCatalogs", "hikiBrowse", "hikiDetails", "hikiStreams" ->
                com.praha.stream.hiki.HikiBridge.dispatch(this, method, JSONArray(args))
            "torrStart" -> com.praha.stream.torr.TorrServerHost
                .start(this, (args.getOrNull(0) as? Number)?.toInt()).toString()
            "torrStop" -> {
                com.praha.stream.torr.TorrServerHost.stop()
                null
            }
            "torrStatus" -> com.praha.stream.torr.TorrServerHost.status().toString()
            else -> throw IllegalArgumentException("Unknown native method: $method")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "praha/dub").setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> {
                    val services = packageManager.queryIntentServices(
                        Intent(TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE), 0
                    )
                    result.success(services.isNotEmpty())
                }
                "speak" -> {
                    val text = call.argument<String>("text") ?: ""
                    val language = call.argument<String>("language") ?: "en"
                    val rate = call.argument<Double>("rate") ?: 1.0
                    ensureTts()
                    speakNow(text, language, rate)
                    result.success(null)
                }
                "stop" -> {
                    tts?.stop()
                    pendingSpeak = null
                    result.success(null)
                }
                "googleVoice" -> {
                    val text = call.argument<String>("text") ?: ""
                    val language = call.argument<String>("language") ?: "en"
                    nativeExecutor.execute {
                        try {
                            val encoded = com.praha.stream.dub.GoogleDubVoice.synthesize(text, language)
                            runOnUiThread { result.success(encoded) }
                        } catch (t: Throwable) {
                            val message = t.cause?.message ?: t.message ?: "Google voice failed"
                            runOnUiThread { result.error("dub_voice", message, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        // Lock-screen / notification transport controls for the Flutter player.
        nowPlayingChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "praha/nowplaying")
        PrahaNowPlayingService.listener = { action, value ->
            runOnUiThread {
                val payload = HashMap<String, Any?>()
                payload["action"] = action
                if (value != null) payload["value"] = value
                nowPlayingChannel?.invokeMethod("control", payload)
            }
        }
        nowPlayingChannel?.setMethodCallHandler { call, result ->
            val args: Map<*, *> = call.arguments as? Map<*, *> ?: emptyMap<String, Any?>()
            when (call.method) {
                "show", "update" -> {
                    val title = args["title"]?.toString()?.trim().orEmpty()
                    if (title.isEmpty()) {
                        NowPlayingState.payload = null
                        PrahaNowPlayingService.hide(this)
                    } else {
                        NowPlayingState.payload = NowPlayingPayload(
                            title = title,
                            subtitle = args["subtitle"]?.toString()?.trim()?.takeIf { it.isNotEmpty() },
                            artworkUrl = args["artworkUrl"]?.toString()?.trim()?.takeIf { it.isNotEmpty() },
                            isPlaying = args["isPlaying"] == true,
                            positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L,
                            durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L,
                        )
                        PrahaNowPlayingService.publish(this)
                    }
                    result.success(null)
                }
                "hide" -> {
                    NowPlayingState.payload = null
                    PrahaNowPlayingService.hide(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "praha/ui").setMethodCallHandler { call, result ->
            when (call.method) {
                "pipAvailable" -> result.success(
                    Build.VERSION.SDK_INT >= 26 && packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                )
                "enterPip" -> {
                    if (Build.VERSION.SDK_INT >= 26) {
                        try {
                            val width = (call.argument<Number>("width") ?: 16).toInt().coerceAtLeast(1)
                            val height = (call.argument<Number>("height") ?: 9).toInt().coerceAtLeast(1)
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(width, height))
                                .build()
                            result.success(enterPictureInPictureMode(params))
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "praha/mpv-view", com.praha.stream.mpv.MpvPlatformViewFactory(applicationContext)
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "praha/mpv").setMethodCallHandler { call, result ->
            val engine = com.praha.stream.mpv.MpvEngine
            when (call.method) {
                "initialize" -> {
                    engine.initialize(applicationContext)
                    result.success(null)
                }
                "load" -> {
                    val url = call.argument<String>("url") ?: ""
                    val headers = HashMap<String, String>()
                    call.argument<Map<String, Any?>>("headers")?.forEach { (key, value) ->
                        if (value != null) headers[key] = value.toString()
                    }
                    val start = (call.argument<Number>("startSeconds") ?: 0).toDouble()
                    engine.load(url, headers, start)
                    result.success(null)
                }
                "play" -> {
                    engine.command("set", "pause", "no")
                    result.success(null)
                }
                "pause" -> {
                    engine.command("set", "pause", "yes")
                    result.success(null)
                }
                "seek" -> {
                    val ms = (call.argument<Number>("timeMs") ?: 0).toDouble()
                    val relative = call.argument<Boolean>("relative") ?: false
                    engine.command("seek", (ms / 1000.0).toString(), if (relative) "relative" else "absolute")
                    result.success(null)
                }
                "setVolume" -> {
                    val volume = call.argument<Number>("volume") ?: 100
                    engine.command("set", "volume", volume.toString())
                    result.success(null)
                }
                "setRate" -> {
                    val rate = call.argument<Number>("rate") ?: 1.0
                    engine.command("set", "speed", rate.toString())
                    result.success(null)
                }
                "stop" -> {
                    engine.stop()
                    result.success(null)
                }
                "release" -> {
                    engine.release()
                    result.success(null)
                }
                "state" -> result.success(engine.state().toString())
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "praha/native").setMethodCallHandler { call, result ->
            when (call.method) {
                "invoke" -> {
                    val method = call.argument<String>("method")
                    val args = call.argument<List<Any?>>("args") ?: emptyList()
                    if (method == null) {
                        result.error("bad_call", "Missing method name", null)
                        return@setMethodCallHandler
                    }
                    nativeExecutor.execute {
                        try {
                            val value = dispatchNative(method, args)
                            val encoded: Any? = when (value) {
                                is JSONArray -> value.toString()
                                is JSONObject -> value.toString()
                                else -> value
                            }
                            runOnUiThread { result.success(encoded) }
                        } catch (t: Throwable) {
                            val message = t.cause?.message ?: t.message ?: "Native call failed"
                            runOnUiThread { result.error("native_error", message, null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        PrahaNowPlayingService.listener = null
        PrahaNowPlayingService.hide(this)
        nowPlayingChannel = null
        super.onDestroy()
    }
}
