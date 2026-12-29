package com.praha.stream

import com.hikari.app.HikariApp
import com.praha.stream.cloudstream.CsApp
import com.praha.stream.cloudstream.CsPluginManager
import kotlinx.coroutines.launch

/**
 * Gives CloudStream extensions a real Application (upstream's CloudStreamApp)
 * and loads whatever extensions are already installed, off the main thread.
 */
class PrahaApplication : HikariApp() {
    override fun onCreate() {
        super.onCreate()
        CsApp.init(this)
        CsApp.scope.launch {
            runCatching { CsPluginManager.loadAll() }
        }
    }
}
