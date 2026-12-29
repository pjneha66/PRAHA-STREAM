package com.praha.stream

import android.content.Intent
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingSpeak: Triple<String, String, Double>? = null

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
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}
