package com.eatinformed.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import kotlin.system.exitProcess

object GraphicsMode {
    const val DISABLE_IMPELLER = "--enable-impeller=false"
    private const val PREFS = "gymmane_graphics"
    private const val KEY_MODE = "mode"

    fun mode(context: Context): String =
        prefs(context).getString(KEY_MODE, "auto") ?: "auto"

    fun compat(context: Context): Boolean = when (mode(context)) {
        "compat" -> true
        "normal" -> false
        else -> true
    }

    fun setAndRestart(activity: Activity, compat: Boolean) {
        val mode = if (compat) "compat" else "normal"
        prefs(activity).edit().putString(KEY_MODE, mode).commit()
        val launch = activity.packageManager.getLaunchIntentForPackage(activity.packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        activity.startActivity(launch)
        activity.finishAffinity()
        exitProcess(0)
    }

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

}
