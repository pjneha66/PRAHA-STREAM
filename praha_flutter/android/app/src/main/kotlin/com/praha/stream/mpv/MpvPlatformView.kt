package com.praha.stream.mpv

import android.content.Context
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** The Flutter platform view that hosts mpv's video surface. */
class MpvPlatformView(context: Context, private val appContext: Context) : PlatformView, SurfaceHolder.Callback {
    private val surfaceView = SurfaceView(context)
    private val container = FrameLayout(context).apply {
        setBackgroundColor(android.graphics.Color.BLACK)
        addView(surfaceView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
    }

    init {
        surfaceView.holder.addCallback(this)
    }

    override fun getView(): View = container

    override fun surfaceCreated(holder: SurfaceHolder) {
        val surface = holder.surface.takeIf { it.isValid } ?: return
        MpvEngine.initialize(appContext)
        MpvEngine.attach(surface, surfaceView.width.coerceAtLeast(1), surfaceView.height.coerceAtLeast(1))
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        MpvEngine.resize(width, height)
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        MpvEngine.detach()
    }

    override fun dispose() {
        surfaceView.holder.removeCallback(this)
        MpvEngine.detach()
    }
}

class MpvPlatformViewFactory(private val appContext: Context) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        MpvPlatformView(context, appContext)
}
