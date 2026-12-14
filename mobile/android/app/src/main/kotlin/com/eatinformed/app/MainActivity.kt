package com.eatinformed.app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var openChannel: MethodChannel? = null
    private var startupReported = false

    override fun getFlutterShellArgs(): FlutterShellArgs {
        val args = super.getFlutterShellArgs()
        if (GraphicsMode.compat(this)) args.add(GraphicsMode.DISABLE_IMPELLER)
        return args
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        CatalogBridge.attach(this, MethodChannel(messenger, "eatinformed/catalog"))
        CatalogSyncScheduler.attach(this, MethodChannel(messenger, "eatinformed/catalog_sync"))
        window.decorView.post { runCatching { CatalogSyncScheduler.ensureScheduled(this) } }
        LabelVisionBridge.attach(this, MethodChannel(messenger, "eatinformed/label_vision"))

        MethodChannel(messenger, "eatinformed/graphics").setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(
                    mapOf("compat" to GraphicsMode.compat(this)),
                )
                "set" -> {
                    result.success(null)
                    val on = call.argument<Boolean>("compat") ?: false
                    window.decorView.postDelayed({ GraphicsMode.setAndRestart(this, on) }, 150)
                }
                else -> result.notImplemented()
            }
        }

        val open = MethodChannel(messenger, "eatinformed/open")
        open.setMethodCallHandler { call, result ->
            if (call.method != "take") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            result.success(takeOpen(intent))
        }
        openChannel = open

        MethodChannel(messenger, "eatinformed/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "reportStartupFullyDrawn" -> {
                    if (!startupReported) {
                        reportFullyDrawn()
                        startupReported = true
                    }
                    result.success(null)
                }
                "isWatch" -> result.success(packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH))
                "packageDiagnostics" -> {
                    val info = if (Build.VERSION.SDK_INT >= 28)
                        packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                    else packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                    val signature = if (Build.VERSION.SDK_INT >= 28)
                        info.signingInfo?.apkContentsSigners?.firstOrNull()
                    else info.signatures?.firstOrNull()
                    val fingerprint = signature?.let {
                        MessageDigest.getInstance("SHA-256").digest(it.toByteArray())
                            .joinToString(":") { byte -> "%02X".format(byte) }
                    }
                    result.success(mapOf(
                        "versionName" to info.versionName,
                        "versionCode" to if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong(),
                        "internetPermission" to (checkSelfPermission(android.Manifest.permission.INTERNET) == PackageManager.PERMISSION_GRANTED),
                        "signingSha256" to fingerprint,
                    ))
                }
                "isLowEnd" -> {
                    val am = getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                    val info = android.app.ActivityManager.MemoryInfo()
                    am.getMemoryInfo(info)
                    result.success(am.isLowRamDevice || info.totalMem < 3_500_000_000L)
                }
                "maxRefresh" -> result.success(maxRefreshRate())
                "setHighRefresh" -> {
                    setHighRefresh(call.argument<Boolean>("on") ?: false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        BackupBridge.attach(this, MethodChannel(messenger, BackupBridge.CHANNEL))
        AppIconBridge.attach(this, MethodChannel(messenger, AppIconBridge.CHANNEL))
        AuthBridge.attach(this, MethodChannel(messenger, AuthBridge.CHANNEL))

        MethodChannel(messenger, "eatinformed/app_settings").setMethodCallHandler { call, result ->
            if (call.method != "open") {
                result.notImplemented()
            } else {
                try {
                    val settingsIntent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = Uri.fromParts("package", packageName, null)
                    }
                    startActivity(settingsIntent)
                    result.success(true)
                } catch (_: Exception) {
                    result.error("settings_unavailable", "Could not open app settings", null)
                }
            }
        }
    }

    private fun currentDisplay(): android.view.Display? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else @Suppress("DEPRECATION") windowManager.defaultDisplay

    private fun maxRefreshRate(): Double {
        val d = currentDisplay() ?: return 60.0
        return d.supportedModes.maxOfOrNull { it.refreshRate.toDouble() } ?: d.refreshRate.toDouble()
    }

    private fun setHighRefresh(on: Boolean) {
        val d = currentDisplay() ?: return
        val params = window.attributes
        if (on) {
            val now = d.mode
            val best = d.supportedModes
                .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            params.preferredDisplayModeId = best.modeId
            params.preferredRefreshRate = best.refreshRate
        } else {
            params.preferredDisplayModeId = 0
            params.preferredRefreshRate = 0f
        }
        window.attributes = params
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (BackupBridge.onActivityResult(this, requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        openChannel = null
        AuthBridge.detach()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val open = takeOpen(intent)
        if (open != null) {
            openChannel?.invokeMethod("open", open)
        }
    }

    private fun takeOpen(intent: Intent?): String? {
        val route = intent?.getStringExtra(OPEN_EXTRA)
            ?: intent?.getStringExtra(LEGACY_OPEN_EXTRA)
            ?: return null
        intent?.removeExtra(OPEN_EXTRA)
        intent?.removeExtra(LEGACY_OPEN_EXTRA)
        return route
    }

    companion object {
        private const val OPEN_EXTRA = "eatinformed_open"
        private const val LEGACY_OPEN_EXTRA = "gymmane_open"
    }
}
