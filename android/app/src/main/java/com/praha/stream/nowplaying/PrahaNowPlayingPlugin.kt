package com.praha.stream.nowplaying

import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin

/**
 * Bridge for the lock-screen / notification controls.
 *
 * Unlike the Media3 plugin this one is engine-agnostic: JS shows a card for
 * whichever native engine is playing, updates it from the playback snapshot,
 * and receives the OS's play/pause/seek presses back as `control` events.
 */
@CapacitorPlugin(name = "PrahaNowPlaying")
class PrahaNowPlayingPlugin : Plugin() {

    override fun load() {
        PrahaNowPlayingService.listener = { action, value ->
            val payload = JSObject().put("action", action)
            if (value != null) payload.put("value", value)
            notifyListeners("control", payload)
        }
    }

    override fun handleOnDestroy() {
        PrahaNowPlayingService.listener = null
        PrahaNowPlayingService.hide(context)
    }

    @PluginMethod
    fun show(call: PluginCall) {
        if (!applyPayload(call)) {
            PrahaNowPlayingService.hide(context)
            call.resolve()
            return
        }
        PrahaNowPlayingService.publish(context)
        call.resolve()
    }

    @PluginMethod
    fun update(call: PluginCall) {
        if (applyPayload(call)) PrahaNowPlayingService.publish(context)
        call.resolve()
    }

    @PluginMethod
    fun hide(call: PluginCall) {
        NowPlayingState.payload = null
        PrahaNowPlayingService.hide(context)
        call.resolve()
    }

    /** Returns false when the card would be empty, which means "hide it". */
    private fun applyPayload(call: PluginCall): Boolean {
        val title = call.getString("title")?.trim().orEmpty()
        if (title.isEmpty()) {
            NowPlayingState.payload = null
            return false
        }
        NowPlayingState.payload = NowPlayingPayload(
            title = title,
            subtitle = call.getString("subtitle")?.trim()?.takeIf(String::isNotEmpty),
            artworkUrl = call.getString("artworkUrl")?.trim()?.takeIf(String::isNotEmpty),
            isPlaying = call.getBoolean("isPlaying") == true,
            positionMs = call.getLong("positionMs") ?: 0L,
            durationMs = call.getLong("durationMs") ?: 0L,
        )
        return true
    }
}
