package com.eatinformed.app

import android.app.Application
import android.os.Trace
import io.flutter.FlutterInjector

class EatInformedApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        if (!GraphicsMode.compat(this)) return
        Trace.beginSection("EatInformed Flutter loader")
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(this)
            loader.ensureInitializationComplete(this, arrayOf(GraphicsMode.DISABLE_IMPELLER))
        } catch (e: Throwable) {
        } finally {
            Trace.endSection()
        }
    }
}
