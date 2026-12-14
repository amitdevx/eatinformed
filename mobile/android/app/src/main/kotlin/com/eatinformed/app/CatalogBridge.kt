package com.eatinformed.app

import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.text.Normalizer
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Read-only access to the active, device-wide reference catalog. */
object CatalogBridge {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val cancelled = AtomicBoolean(false)

    fun attach(context: Context, channel: MethodChannel) {
        val catalog = File(context.noBackupFilesDir, "eatinformed_catalog/active.db")
        channel.setMethodCallHandler { call, result ->
            val method = call.method
            if (method == "cancelInstall") {
                cancelled.set(true)
                result.success(null)
                return@setMethodCallHandler
            }
            if (method == "beginInstall") {
                if (!CatalogOperationGate.begin("manual")) {
                    result.error("catalog_busy", "Another catalog update is running.", null)
                    return@setMethodCallHandler
                }
                cancelled.set(false)
                result.success(null)
                return@setMethodCallHandler
            }
            if (method == "endInstall") {
                CatalogOperationGate.end("manual")
                result.success(null)
                return@setMethodCallHandler
            }
            if (method !in setOf("ready", "barcode", "alias", "search", "space", "install", "installedRelease", "appVersion", "attribution", "remove")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (method == "remove" && !CatalogOperationGate.begin("remove")) {
                result.error("catalog_busy", "Wait for the catalog update to finish before removal.", null)
                return@setMethodCallHandler
            }
            val value = call.argument<String>("value")?.trim().orEmpty()
            worker.execute {
                try {
                    if (method != "remove") CatalogInstaller.recover(catalog.parentFile!!)
                    val output: Any? = if (method == "appVersion") {
                        context.packageManager.getPackageInfo(context.packageName, 0).versionName
                    } else if (method == "space") {
                        CatalogInstaller.space(context, catalog)
                    } else if (method == "installedRelease") {
                        CatalogInstaller.installedRelease(catalog.parentFile!!)
                    } else if (method == "remove") {
                        cancelled.set(true)
                        CatalogInstaller.remove(catalog.parentFile!!)
                        null
                    } else if (method == "attribution") {
                        File(catalog.parentFile, "active.attribution").takeIf { it.isFile && it.length() in 1L..8192L }
                            ?.readText(Charsets.UTF_8)
                    } else if (method == "install") {
                        CatalogInstaller.install(
                            context,
                            catalog,
                            call.argument<String>("path") ?: "",
                            call.argument<String>("version") ?: "",
                            call.argument<String>("sha256") ?: "",
                            call.argument<Number>("archiveBytes")?.toLong() ?: 0L,
                            call.argument<Number>("databaseBytes")?.toLong() ?: 0L,
                            call.argument<Number>("productCount")?.toLong() ?: 0L,
                            call.argument<Number>("aliasCount")?.toLong() ?: 0L,
                            call.argument<Number>("schemaVersion")?.toLong() ?: -1L,
                            call.argument<Number>("publishedAtMillis")?.toLong() ?: 0L,
                            cancelled,
                        ) { stage, current, total ->
                            main.post { channel.invokeMethod("progress", mapOf("stage" to stage, "current" to current, "total" to total)) }
                        }
                    } else if (method == "ready") {
                        if (!catalog.isFile || CatalogInstaller.installedRelease(catalog.parentFile!!) == null ||
                            !File(catalog.parentFile, "active.attribution").isFile) false else try {
                            SQLiteDatabase.openDatabase(
                                catalog.path, null,
                                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
                            ).use { db ->
                                listOf("products", "ingredient_aliases", "barcode_gtin14").all { table ->
                                    db.rawQuery("SELECT 1 FROM $table LIMIT 1", null).use { it.moveToFirst() }
                                }
                            }
                        } catch (_: SQLiteException) {
                            false
                        }
                    } else {
                        if (!catalog.isFile) throw IllegalStateException("Catalog is not installed.")
                        SQLiteDatabase.openDatabase(
                            catalog.path, null,
                            SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
                        ).use { db ->
                            when (method) {
                                "barcode" -> barcode(db, value)
                                "alias" -> alias(db, value)
                                else -> search(db, value)
                            }
                        }
                    }
                    main.post { result.success(output) }
                } catch (error: Exception) {
                    main.post { result.error("catalog_unavailable", error.message ?: "Catalog lookup failed.", null) }
                } finally {
                    if (method == "remove") CatalogOperationGate.end("remove")
                }
            }
        }
    }

    private fun barcode(db: SQLiteDatabase, code: String): Map<String, Any?>? {
        if (!code.matches(Regex("[0-9]{8,14}"))) return null
        val candidates = mutableListOf<String>()
        db.rawQuery("SELECT code FROM products WHERE code = ? LIMIT 2", arrayOf(code)).use { cursor ->
            while (cursor.moveToNext()) candidates.add(cursor.getString(0))
        }
        if (candidates.isEmpty()) {
            db.rawQuery(
                "SELECT code FROM barcode_gtin14 WHERE gtin14 = ? LIMIT 2",
                arrayOf(code.padStart(14, '0')),
            ).use { cursor ->
                while (cursor.moveToNext()) candidates.add(cursor.getString(0))
            }
        }
        if (candidates.isEmpty()) return null
        val product = product(db, candidates.first()) ?: return null
        return product + mapOf("ambiguous" to (candidates.size > 1), "observedBarcode" to code)
    }

    private fun product(db: SQLiteDatabase, code: String): Map<String, Any?>? {
        db.rawQuery(
            """SELECT p.code, p.product_name, p.brands, p.ingredients_text,
                p.allergens_tags, p.traces_tags, p.additives_tags, p.nova_group,
                p.nutriscore_grade, p.requires_review, p.quality_status
                FROM products p WHERE p.code = ? LIMIT 1""",
            arrayOf(code),
        ).use { cursor ->
            if (!cursor.moveToFirst()) return null
            return mapOf(
                "code" to cursor.getString(0),
                "productName" to cursor.getString(1),
                "brand" to cursor.getString(2),
                "ingredientsText" to cursor.getString(3),
                "allergensTags" to cursor.getString(4),
                "tracesTags" to cursor.getString(5),
                "additivesTags" to cursor.getString(6),
                "novaGroup" to if (cursor.isNull(7)) null else cursor.getInt(7),
                "nutriscoreGrade" to cursor.getString(8),
                "requiresReview" to (cursor.getInt(9) != 0),
                "qualityStatus" to cursor.getString(10),
                "source" to "catalog",
            )
        }
    }

    private fun alias(db: SQLiteDatabase, raw: String): List<Map<String, String?>> {
        val term = Normalizer.normalize(raw.lowercase(Locale.ROOT), Normalizer.Form.NFKD)
            .replace(Regex("\\p{M}+"), "")
            .replace(Regex("[^\\p{L}\\p{N}]+"), " ")
            .trim()
        if (term.isEmpty() || term.length > 80) return emptyList()
        val matches = mutableListOf<Map<String, String?>>()
        db.rawQuery(
            "SELECT ingredient_id, ingredient_name, match_status, source FROM ingredient_aliases WHERE alias_norm = ? LIMIT 20",
            arrayOf(term),
        ).use { cursor ->
            while (cursor.moveToNext()) {
                matches.add(mapOf(
                    "ingredientId" to cursor.getString(0),
                    "name" to cursor.getString(1),
                    "matchStatus" to cursor.getString(2),
                    "source" to cursor.getString(3),
                ))
            }
        }
        return matches
    }

    private fun search(db: SQLiteDatabase, raw: String): List<Map<String, String?>> {
        val term = raw.trim().take(60)
        if (term.isEmpty()) return emptyList()
        val codes = mutableListOf<String>()
        try {
            db.rawQuery(
                "SELECT code FROM products_fts WHERE products_fts MATCH ? LIMIT 20",
                arrayOf("\"${term.replace("\"", "\"\"")}\""),
            ).use { cursor -> while (cursor.moveToNext()) codes.add(cursor.getString(0)) }
        } catch (_: SQLiteException) {
            val escaped = term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
            db.rawQuery(
                "SELECT code FROM products WHERE product_name LIKE ? ESCAPE '\\' LIMIT 20",
                arrayOf("%$escaped%"),
            ).use { cursor -> while (cursor.moveToNext()) codes.add(cursor.getString(0)) }
        }
        return codes.mapNotNull { code ->
            db.rawQuery("SELECT product_name, brands FROM products WHERE code = ?", arrayOf(code)).use { cursor ->
                if (!cursor.moveToFirst()) null else mapOf(
                    "code" to code,
                    "productName" to cursor.getString(0),
                    "brand" to cursor.getString(1),
                )
            }
        }
    }
}
