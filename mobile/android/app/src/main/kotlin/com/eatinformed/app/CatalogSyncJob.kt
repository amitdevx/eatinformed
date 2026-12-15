package com.eatinformed.app

import android.app.Notification
import android.app.Activity
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Guards the network transfer as well as native activation across both entry points. */
object CatalogOperationGate {
    private var owner: String? = null

    @Synchronized fun begin(candidate: String): Boolean {
        if (owner != null) return false
        owner = candidate
        return true
    }

    @Synchronized fun end(candidate: String) {
        if (owner == candidate) owner = null
    }

    @Synchronized fun current(): String? = owner
}

/** One device-wide unmetered periodic catalog job. Personal data never enters this path. */
object CatalogSyncScheduler {
    private const val jobId = 12041
    private const val prefsName = "eatinformed_catalog_sync"
    val manifestUrl: String get() = BuildConfig.CATALOG_MANIFEST_URL
    private val intervals = setOf(1, 3, 7, 14, 30)

    fun attach(context: Context, channel: MethodChannel) {
        val app = context.applicationContext
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "manifestUrl" -> result.success(manifestUrl)
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33 && context is Activity &&
                        context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
                            android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        context.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 12041)
                    }
                    result.success(null)
                }
                "cancelBackground" -> result.success(CatalogSyncJob.requestCancel())
                "manualProgress" -> {
                    val stage = call.argument<String>("stage") ?: ""
                    val current = call.argument<Number>("current")?.toLong() ?: 0L
                    val total = call.argument<Number>("total")?.toLong() ?: 0L
                    result.success(recordManualProgress(app, stage, current, total))
                }
                "schedule" -> {
                    val days = call.argument<Int>("days") ?: 7
                    if (days !in intervals) {
                        result.error("invalid_interval", "Choose a supported catalog interval.", null)
                    } else {
                        val wifiOnly = call.argument<Boolean>("wifiOnly") ?: true
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        configure(app, enabled, days, wifiOnly)
                        result.success(status(app))
                    }
                }
                "activeMode" -> {
                    val mode = call.argument<String>("mode") ?: ""
                    if (mode !in setOf("local", "cloud", "hybrid")) {
                        result.error("invalid_mode", "Unknown analysis mode.", null)
                    } else {
                        setActiveMode(app, mode)
                        result.success(status(app))
                    }
                }
                "status" -> result.success(status(app))
                else -> result.notImplemented()
            }
        }
    }

    fun ensureScheduled(context: Context) {
        val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        if (!prefs.contains("enabled")) {
            val mode = prefs.getString("activeMode", "cloud") ?: "cloud"
            check(prefs.edit().putBoolean("enabled", false).putInt("days", 7)
                .putBoolean("wifiOnly", true).putString("activeMode", mode).commit()) {
                "Catalog schedule could not be saved."
            }
        } else if (prefs.getBoolean("enabled", false) &&
            prefs.getString("activeMode", "cloud") != "cloud") {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
            if (scheduler.allPendingJobs.none { it.id == jobId }) {
                schedule(context, prefs.getInt("days", 7), prefs.getBoolean("wifiOnly", true))
            }
        } else {
            (context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler).cancel(jobId)
        }
    }

    private fun setActiveMode(context: Context, mode: String) {
        val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        if (prefs.getString("activeMode", "cloud") == mode) return
        check(prefs.edit().putString("activeMode", mode).commit()) { "Catalog mode could not be saved." }
        val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        if (prefs.getBoolean("enabled", false) && mode != "cloud") {
            schedule(context, prefs.getInt("days", 7), prefs.getBoolean("wifiOnly", true))
        } else {
            CatalogSyncJob.requestCancel()
            scheduler.cancel(jobId)
        }
    }

    private fun configure(context: Context, enabled: Boolean, days: Int, wifiOnly: Boolean) {
        check(context.getSharedPreferences(prefsName, Context.MODE_PRIVATE).edit()
            .putBoolean("enabled", enabled).putInt("days", days).putBoolean("wifiOnly", wifiOnly).commit()) {
            "Catalog schedule could not be saved."
        }
        if (enabled && context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                .getString("activeMode", "cloud") != "cloud") schedule(context, days, wifiOnly)
        else {
            CatalogSyncJob.requestCancel()
            (context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler).cancel(jobId)
        }
    }

    private fun schedule(context: Context, days: Int, wifiOnly: Boolean) {
        val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
        val period = days * 24L * 60 * 60 * 1000
        val builder = JobInfo.Builder(jobId, ComponentName(context, CatalogSyncJob::class.java))
            .setPeriodic(period)
            .setPersisted(true)
            .setRequiredNetworkType(if (wifiOnly) JobInfo.NETWORK_TYPE_UNMETERED else JobInfo.NETWORK_TYPE_ANY)
        if (Build.VERSION.SDK_INT >= 26) builder.setRequiresBatteryNotLow(true).setRequiresStorageNotLow(true)
        check(scheduler.schedule(builder.build()) == JobScheduler.RESULT_SUCCESS) { "Catalog schedule was rejected." }
    }

    fun status(context: Context): Map<String, Any?> {
        val prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        val operation = CatalogOperationGate.current() ?: "idle"
        val rawStatus = prefs.getString("lastStatus", "never") ?: "never"
        val interrupted = operation == "idle" && rawStatus in setOf("check", "download", "verify", "extract", "activate")
        val scheduled = (context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler)
            .allPendingJobs.any { it.id == jobId }
        return mapOf(
            "notifications" to (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled(),
            "enabled" to prefs.getBoolean("enabled", false),
            "days" to prefs.getInt("days", 7),
            "wifiOnly" to prefs.getBoolean("wifiOnly", true),
            "activeMode" to prefs.getString("activeMode", "cloud"),
            "scheduled" to scheduled,
            "operation" to operation,
            "lastCheckedAt" to prefs.getLong("lastCheckedAt", 0L),
            "lastStatus" to if (interrupted) "interrupted" else rawStatus,
            "progressCurrent" to if (interrupted) 0L else prefs.getLong("progressCurrent", 0L),
            "progressTotal" to if (interrupted) 0L else prefs.getLong("progressTotal", 0L),
        )
    }

    private fun recordManualProgress(context: Context, stage: String, current: Long, total: Long): Boolean {
        if (CatalogOperationGate.current() != "manual" ||
            stage !in setOf("check", "download", "verify", "extract", "activate", "done", "unchanged", "failed", "cancelled") ||
            current < 0 || total < 0 || (total > 0 && current > total)) return false
        val edit = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE).edit()
            .putString("lastStatus", stage)
            .putLong("progressCurrent", current).putLong("progressTotal", total)
        if (stage in setOf("done", "unchanged", "failed", "cancelled")) {
            edit.putLong("lastCheckedAt", System.currentTimeMillis())
        }
        edit.apply()
        notifyCatalog(context, stage, current, total)
        return true
    }

    fun record(context: Context, state: String) {
        val edit = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE).edit()
            .putString("lastStatus", state)
            .putLong("progressCurrent", 0L).putLong("progressTotal", 0L)
        if (state == "removed") notifyCatalog(context, state)
        else if (state != "paused") edit.putLong("lastCheckedAt", System.currentTimeMillis())
        edit.apply()
    }
}

class CatalogSyncJob : JobService() {
    companion object {
        @Volatile private var activeCancellation: AtomicBoolean? = null

        fun requestCancel(): Boolean {
            val active = activeCancellation ?: return false
            active.set(true)
            return true
        }
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val cancelled = AtomicBoolean(false)
    private val main = Handler(Looper.getMainLooper())
    private var lastNotifiedAt = 0L
    private var lastStage = ""

    override fun onStartJob(params: JobParameters): Boolean {
        if (!CatalogOperationGate.begin("background")) return false
        cancelled.set(false)
        activeCancellation = cancelled
        worker.execute {
            var retry = false
            try {
                val outcome = checkAndInstall()
                CatalogSyncScheduler.record(this, outcome)
                notifyCatalog(this, outcome)
            } catch (_: Exception) {
                retry = !cancelled.get()
                CatalogSyncScheduler.record(this, if (cancelled.get()) "cancelled" else "failed")
                notifyCatalog(this, if (cancelled.get()) "cancelled" else "failed")
            } finally {
                if (activeCancellation === cancelled) activeCancellation = null
                CatalogOperationGate.end("background")
                main.post { jobFinished(params, retry) }
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        cancelled.set(true)
        return true
    }

    private fun checkAndInstall(): String {
        val prefs = getSharedPreferences("eatinformed_catalog_sync", Context.MODE_PRIVATE)
        if (prefs.getString("activeMode", "cloud") == "cloud" || !prefs.getBoolean("enabled", false)) {
            return "paused"
        }
        if (prefs.getBoolean("wifiOnly", true)) {
            val manager = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            if (manager.getNetworkCapabilities(manager.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) != true) {
                return "paused"
            }
        }
        notifyProgress("check", 0, 0)
        val source = URL(CatalogSyncScheduler.manifestUrl)
        val manifestBytes = boundedGet(source, 16_384)
        val manifest = JSONObject(String(manifestBytes, Charsets.UTF_8))
        val schemaVersion = manifest.optLong("schemaVersion", -1)
        check(schemaVersion >= 0) { "Catalog schema version is missing." }
        val version = manifest.getString("version")
        check(version.matches(Regex("[A-Za-z0-9][A-Za-z0-9._-]{0,63}"))) { "Invalid catalog version." }
        val archiveUrl = URL(manifest.getString("archiveUrl"))
        val expected = CatalogSyncScheduler.manifestUrl.removeSuffix("latest.json") + "releases/$version/catalog.zip"
        check(archiveUrl.toString() == expected) { "Untrusted catalog release URL." }
        val minimum = manifest.getString("minimumAppVersion")
        val installedApp = packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
        check(isCompatible(installedApp, minimum)) { "Catalog needs a newer app." }
        val published = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
            isLenient = false
        }.parse(manifest.getString("publishedAt"))!!.time
        val active = File(noBackupFilesDir, "eatinformed_catalog/active.db")
        CatalogInstaller.recover(active.parentFile!!)
        val installed = CatalogInstaller.installedRelease(active.parentFile!!)
        val archiveBytes = manifest.getLong("archiveBytes")
        val databaseBytes = manifest.getLong("databaseBytes")
        if (installed != null && installed["version"] != version) {
            check(published > installed["publishedAtMillis"] as Long) { "Catalog release is older." }
        }
        val productCount = manifest.getLong("productCount")
        val aliasCount = manifest.getLong("aliasCount")
        val hash = manifest.getString("sha256")
        check(archiveBytes in 1L..50_000_000L && databaseBytes in 1L..(512L * 1024 * 1024)) { "Invalid catalog sizes." }
        check(productCount in 1L..10_000_000L && aliasCount in 1L..10_000_000L &&
            hash.matches(Regex("[a-f0-9]{64}"))) { "Invalid catalog metadata." }
        if (CatalogSwap.unchanged(installed?.get("version") as? String, version) {
                CatalogInstaller.isReadableRelease(active.parentFile!!, databaseBytes)
            }) return "unchanged"
        val free = CatalogInstaller.space(this, active)["availableBytes"] ?: 0
        check(free >= archiveBytes + databaseBytes + 64L * 1024 * 1024) { "Insufficient storage." }
        val token = ByteArray(12).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
        val archive = File(cacheDir, "catalog_$token.zip")
        try {
            download(archiveUrl, archive, archiveBytes)
            check(!cancelled.get()) { "Catalog check cancelled." }
            check(prefs.getString("activeMode", "cloud") != "cloud" && prefs.getBoolean("enabled", false)) {
                "Catalog checks are paused in Cloud mode."
            }
            val result = CatalogInstaller.install(this, active, archive.path, version, hash, archiveBytes,
                databaseBytes, productCount, aliasCount, schemaVersion, published, cancelled) { stage, current, total ->
                notifyProgress(stage, current, total)
            }
            return if (result["unchanged"] == true) "unchanged" else "updated"
        } finally {
            archive.delete()
        }
    }

    private fun isCompatible(current: String, minimum: String): Boolean {
        val pattern = Regex("\\d+\\.\\d+\\.\\d+")
        if (!pattern.matches(current) || !pattern.matches(minimum)) return false
        val a = current.split('.').map { it.toInt() }
        val b = minimum.split('.').map { it.toInt() }
        for (i in 0..2) if (a[i] != b[i]) return a[i] > b[i]
        return true
    }

    private fun boundedGet(url: URL, limit: Int): ByteArray {
        val connection = (url.openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 20_000
            instanceFollowRedirects = false
        }
        try {
            check(connection.responseCode == 200 && connection.contentLengthLong <= limit) { "Catalog manifest unavailable." }
            connection.inputStream.use { input ->
                val output = java.io.ByteArrayOutputStream()
                val buffer = ByteArray(4096)
                val started = SystemClock.elapsedRealtime()
                while (true) {
                    check(!cancelled.get()) { "Catalog check cancelled." }
                    check(SystemClock.elapsedRealtime() - started <= 30_000L) { "Catalog manifest check timed out." }
                    val n = input.read(buffer)
                    if (n < 0) break
                    check(output.size() + n <= limit) { "Catalog manifest too large." }
                    output.write(buffer, 0, n)
                }
                return output.toByteArray()
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun download(url: URL, file: File, expected: Long) {
        val connection = (url.openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = 30_000
            instanceFollowRedirects = false
        }
        try {
            check(connection.responseCode == 200 &&
                (connection.contentLengthLong < 0 || connection.contentLengthLong == expected)) { "Catalog download unavailable." }
            connection.inputStream.use { input ->
                file.outputStream().use { output ->
                    val buffer = ByteArray(128 * 1024)
                    var bytes = 0L
                    val started = SystemClock.elapsedRealtime()
                    while (true) {
                        check(!cancelled.get()) { "Catalog download cancelled." }
                        check(SystemClock.elapsedRealtime() - started <= 5L * 60 * 1000) {
                            "Catalog download timed out."
                        }
                        val n = input.read(buffer)
                        if (n < 0) break
                        bytes += n
                        check(bytes <= expected) { "Catalog download exceeded declared size." }
                        output.write(buffer, 0, n)
                        notifyProgress("download", bytes, expected)
                    }
                    check(bytes == expected) { "Incomplete catalog download." }
                }
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun notifyProgress(stage: String, current: Long, total: Long) {
        if (cancelled.get()) return
        val now = System.currentTimeMillis()
        if (stage == lastStage && now - lastNotifiedAt < 1500 && total > 0 && current < total) return
        lastStage = stage
        lastNotifiedAt = now
        getSharedPreferences("eatinformed_catalog_sync", Context.MODE_PRIVATE).edit()
            .putString("lastStatus", stage)
            .putLong("progressCurrent", current)
            .putLong("progressTotal", total).apply()
        notifyCatalog(this, stage, current, total)
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}

// Notification denial or a channel failure never changes the install outcome.
private fun notifyCatalog(context: Context, stage: String, current: Long = 0, total: Long = 0) {
    val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    val active = stage in setOf("check", "download", "verify", "extract", "activate")
    try {
        if (!active) manager.cancel(12041)
        if (!manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
            android.content.pm.PackageManager.PERMISSION_GRANTED) return
        val title = when (stage) {
            "check" -> "Checking for catalog updates"
            "download" -> "Downloading food catalog"
            "verify" -> "Verifying catalog download"
            "extract" -> "Extracting food catalog"
            "activate" -> "Installing food catalog"
            "updated", "done" -> "Offline catalog is ready"
            "failed" -> "Catalog update needs attention"
            else -> return
        }
        val channel = "catalog_updates"
        val builder = Notification.Builder(context).setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title).setOnlyAlertOnce(true).setOngoing(active).setAutoCancel(!active)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel, "Catalog updates", NotificationManager.IMPORTANCE_LOW))
            builder.setChannelId(channel)
        }
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { intent ->
            builder.setContentIntent(android.app.PendingIntent.getActivity(context, 12041, intent,
                android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT))
        }
        if (active) {
            val progress = if (total > 0) ((current * 1000) / total).toInt().coerceIn(0, 1000) else 0
            builder.setProgress(1000, progress, total <= 0)
            if (total > 0) builder.setContentText("${progress / 10}%")
        } else if (stage == "failed") builder.setContentText("Retry in Settings → Catalog sync.")
        manager.notify(12041, builder.build())
    } catch (_: RuntimeException) {
        // Settings retains the current status even if notifications are unavailable.
    }
}
