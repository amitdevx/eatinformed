package com.eatinformed.app

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteException
import android.os.StatFs
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipFile

/** Installs only the two known reference-catalog members. All calls run on CatalogBridge's worker. */
object CatalogInstaller {
    private const val margin = 64L * 1024 * 1024
    private val versionPattern = Regex("[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
    private val hashPattern = Regex("[a-f0-9]{64}")

    fun space(context: Context, active: File): Map<String, Long> {
        val available = StatFs(context.noBackupFilesDir.path).availableBytes
        return mapOf("availableBytes" to available, "installedBytes" to (active.takeIf { it.isFile }?.length() ?: 0L))
    }

    @Synchronized fun installedRelease(dir: File): Map<String, Any>? {
        if (!File(dir, "active.db").isFile || !File(dir, "active.attribution").isFile) return null
        val lines = File(dir, "active.version").takeIf { it.isFile }?.readLines() ?: return null
        val version = lines.firstOrNull()?.takeIf { versionPattern.matches(it) } ?: return null
        return mapOf("version" to version, "publishedAtMillis" to (lines.getOrNull(1)?.toLongOrNull() ?: 0L))
    }

    /** Cheap readiness probe, not a substitute for full install validation. */
    @Synchronized fun isReadableRelease(dir: File, expectedBytes: Long? = null): Boolean {
        return try {
            val active = File(dir, "active.db")
            if (installedRelease(dir) == null ||
                (expectedBytes != null && active.length() != expectedBytes)) return false
            SQLiteDatabase.openDatabase(
                active.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
            ).use { db ->
                val probes = listOf(
                    "SELECT code, product_name, brands, ingredients_text, allergens_tags, traces_tags, additives_tags, nova_group, nutriscore_grade, requires_review, quality_status FROM products LIMIT 1",
                    "SELECT code, gtin14 FROM barcode_gtin14 LIMIT 1",
                    "SELECT alias_norm, ingredient_id, ingredient_name, match_status, source FROM ingredient_aliases LIMIT 1",
                )
                probes.all { query -> db.rawQuery(query, null).use { it.moveToFirst() } }
            }
        } catch (_: Exception) {
            false
        }
    }

    @Synchronized fun recover(dir: File) {
        val active = File(dir, "active.db")
        val previous = File(dir, "previous.db")
        val activeVersion = File(dir, "active.version")
        val previousVersion = File(dir, "previous.version")
        val stagedVersion = File(dir, "staged.version")
        val activeAttribution = File(dir, "active.attribution")
        val stagedAttribution = File(dir, "staged.attribution")
        val activation = File(dir, "activation.pending")
        val stagedReady = File(dir, "staged.ready")
        if (activation.isFile) {
            val stagedDb = File(dir, "staged.db")
            val previousAttribution = File(dir, "previous.attribution")
            val stagedDatabaseAvailable = stagedDb.isFile || (stagedReady.isFile && active.isFile)
            if (stagedDatabaseAvailable && stagedReady.isFile && stagedVersion.isFile && stagedAttribution.isFile) {
                if (active.isFile && !previous.isFile) check(active.renameTo(previous)) {
                    "Could not preserve the previous catalog during recovery."
                }
                if (activeVersion.isFile && !previousVersion.isFile) check(activeVersion.renameTo(previousVersion)) {
                    "Could not preserve previous catalog version."
                }
                if (activeAttribution.isFile && !previousAttribution.isFile) check(activeAttribution.renameTo(previousAttribution)) {
                    "Could not preserve previous catalog attribution."
                }
                if (stagedDb.isFile) {
                    if (active.isFile && previous.isFile) check(active.delete()) { "Could not replace interrupted catalog activation." }
                    check(stagedDb.renameTo(active)) { "Could not activate the staged catalog." }
                }
                if (activeVersion.isFile) check(activeVersion.delete()) { "Could not replace stale catalog version." }
                check(stagedVersion.renameTo(activeVersion)) {
                    "Could not activate staged catalog version."
                }
                if (activeAttribution.isFile) check(activeAttribution.delete()) { "Could not replace stale attribution." }
                check(stagedAttribution.renameTo(activeAttribution)) {
                    "Could not activate staged catalog attribution."
                }
            } else {
                if (previous.isFile) {
                    check(previousVersion.isFile && previousAttribution.isFile) {
                        "Previous catalog metadata is incomplete; recovery stopped without deleting it."
                    }
                    if (active.isFile) check(active.delete()) { "Could not discard interrupted catalog." }
                    check(previous.renameTo(active)) { "Could not restore the previous catalog." }
                    check(previousVersion.copyTo(activeVersion, overwrite = true).length() > 0) {
                        "Could not restore catalog version."
                    }
                    check(previousAttribution.copyTo(activeAttribution, overwrite = true).length() > 0) {
                        "Could not restore catalog attribution."
                    }
                } else if (active.isFile) {
                    // No previous release existed; discard the incomplete first install.
                    check(active.delete()) { "Could not discard incomplete catalog." }
                    activeVersion.delete()
                    activeAttribution.delete()
                } else {
                    activeVersion.delete()
                    activeAttribution.delete()
                }
            }
            check(!active.isFile || (activeVersion.isFile && activeAttribution.isFile)) {
                "Catalog recovery did not restore a complete release."
            }
            check(activation.delete()) { "Could not clear catalog activation marker." }
            stagedReady.delete()
        }
        if (!activation.exists() && !active.exists() && previous.isFile) {
            check(previous.renameTo(active)) { "Could not restore the previous catalog." }
            if (previousVersion.isFile) check(previousVersion.renameTo(activeVersion)) {
                "Could not restore previous catalog version."
            }
            File(dir, "previous.attribution").takeIf { it.isFile }?.let {
                check(it.renameTo(activeAttribution)) { "Could not restore previous catalog attribution." }
            }
        }
    }

    /** User-requested catalog removal touches only controlled reference-data files. */
    @Synchronized fun remove(dir: File) {
        for (name in listOf("active.db", "active.version", "active.attribution",
            "previous.db", "previous.version", "previous.attribution",
            "staged.db", "staged.version", "staged.attribution", "staged.ready", "activation.pending")) {
            val file = File(dir, name)
            check(!file.exists() || file.delete()) { "Could not remove downloaded catalog." }
        }
    }

    @Synchronized fun install(
        context: Context,
        active: File,
        rawPath: String,
        version: String,
        expectedHash: String,
        archiveBytes: Long,
        databaseBytes: Long,
        productCount: Long,
        aliasCount: Long,
        schemaVersion: Long,
        publishedAtMillis: Long,
        cancelled: AtomicBoolean,
        progress: (String, Long, Long) -> Unit,
    ): Map<String, Any> {
        require(versionPattern.matches(version) && hashPattern.matches(expectedHash)) { "Invalid catalog release." }
        require(archiveBytes in 1L..50_000_000L && databaseBytes in 1L..(512L * 1024 * 1024)) { "Invalid catalog sizes." }
        require(productCount in 1L..10_000_000L && aliasCount in 1L..10_000_000L && publishedAtMillis > 0) {
            "Invalid catalog metadata."
        }
        val archive = File(rawPath)
        require(archive.isFile && archive.canonicalFile.parentFile == context.cacheDir.canonicalFile &&
            archive.name.matches(Regex("catalog_[a-f0-9]{24}\\.zip")) && archive.length() == archiveBytes) {
            "Invalid staged catalog archive."
        }
        val dir = active.parentFile!!
        check(dir.isDirectory || dir.mkdirs()) { "Catalog storage is unavailable." }
        recover(dir)
        val installed = installedRelease(dir)
        if (installed?.get("version") == version && isReadableRelease(dir, databaseBytes)) {
            archive.delete()
            return mapOf("version" to version, "databaseBytes" to active.length(), "unchanged" to true)
        }
        if (installed != null && installed["version"] != version) {
            check(publishedAtMillis > (installed["publishedAtMillis"] as Long)) { "The catalog release is older than the installed version." }
        }
        check(StatFs(dir.path).availableBytes >= databaseBytes + margin) { "Not enough free storage for a safe catalog update." }
        val staged = File(dir, "staged.db")
        val stagedVersion = File(dir, "staged.version")
        val activation = File(dir, "activation.pending")
        val stagedReady = File(dir, "staged.ready")
        var activationCommitted = false
        try {
            staged.delete()
            stagedVersion.delete()
            stagedReady.delete()
            File(dir, "staged.attribution").delete()
            val digest = MessageDigest.getInstance("SHA-256")
            archive.inputStream().buffered().use { input ->
                val buffer = ByteArray(128 * 1024)
                var readBytes = 0L
                while (true) {
                    check(!cancelled.get()) { "Catalog update cancelled." }
                    val n = input.read(buffer)
                    if (n < 0) break
                    digest.update(buffer, 0, n)
                    readBytes += n
                    check(readBytes <= archiveBytes) { "Catalog archive exceeded its declared size." }
                    progress("verify", readBytes, archiveBytes)
                }
            }
            val actualHash = digest.digest().joinToString("") { "%02x".format(it) }
            check(actualHash == expectedHash) { "Catalog checksum mismatch." }
            ZipFile(archive).use { zip ->
                val enumeration = zip.entries()
                val entries = mutableListOf<java.util.zip.ZipEntry>()
                while (enumeration.hasMoreElements()) {
                    check(entries.size < 2) { "Unexpected catalog archive contents." }
                    entries.add(enumeration.nextElement())
                }
                check(entries.size == 2 && entries.map { it.name }.toSet() ==
                    setOf("eatinformed_offline.db", "ATTRIBUTION.txt")) { "Unexpected catalog archive contents." }
                val database = zip.getEntry("eatinformed_offline.db")
                val attribution = zip.getEntry("ATTRIBUTION.txt")
                check(!database.isDirectory && database.size == databaseBytes &&
                    !attribution.isDirectory && attribution.size in 1L..8192L) { "Invalid catalog members." }
                zip.getInputStream(database).use { input ->
                    FileOutputStream(staged).use { output ->
                        val buffer = ByteArray(128 * 1024)
                        var written = 0L
                        while (true) {
                            check(!cancelled.get()) { "Catalog update cancelled." }
                            val n = input.read(buffer)
                            if (n < 0) break
                            written += n
                            check(written <= databaseBytes) { "Catalog database exceeded its declared size." }
                            output.write(buffer, 0, n)
                            progress("extract", written, databaseBytes)
                        }
                        check(written == databaseBytes) { "Incomplete catalog database." }
                        output.fd.sync()
                    }
                }
                // Validate the attribution member too; it is published beside the database after activation.
                zip.getInputStream(attribution).use { input ->
                    val bytes = ByteArray(attribution.size.toInt())
                    var read = 0
                    while (read < bytes.size) {
                        val n = input.read(bytes, read, bytes.size - read)
                        check(n > 0) { "Incomplete attribution." }
                        read += n
                    }
                    check(input.read() == -1) { "Invalid attribution." }
                    File(dir, "staged.attribution").writeBytes(bytes)
                }
            }
            validate(staged, productCount, aliasCount, schemaVersion)
            check(!cancelled.get()) { "Catalog update cancelled." }
            FileOutputStream(stagedVersion).use { output ->
                output.write("$version\n$publishedAtMillis\n".toByteArray(Charsets.UTF_8))
                output.fd.sync()
            }
            FileOutputStream(stagedReady).use { output ->
                output.write(byteArrayOf(1))
                output.fd.sync()
            }
            val previous = File(dir, "previous.db")
            val previousVersion = File(dir, "previous.version")
            val previousAttribution = File(dir, "previous.attribution")
            val activeAttribution = File(dir, "active.attribution")
            progress("activate", 0, 0)
            check(activation.createNewFile()) { "Catalog activation is already pending." }
            FileOutputStream(activation, false).use { it.fd.sync() }
            for (file in listOf(previous, previousVersion, previousAttribution)) {
                check(!file.exists() || file.delete()) { "Could not clear an old rollback file." }
            }
            if (active.isFile) {
                check(active.renameTo(previous)) { "Could not preserve the previous catalog." }
                File(dir, "active.version").takeIf { it.isFile }?.let {
                    check(it.renameTo(previousVersion)) { "Could not preserve the previous catalog version." }
                }
                activeAttribution.takeIf { it.isFile }?.let {
                    check(it.renameTo(previousAttribution)) { "Could not preserve the previous attribution." }
                }
            }
            if (!staged.renameTo(active)) {
                error("Could not activate the new catalog.")
            }
            if (!stagedVersion.renameTo(File(dir, "active.version"))) {
                error("Could not record catalog version.")
            }
            if (!File(dir, "staged.attribution").renameTo(activeAttribution)) {
                error("Could not publish attribution.")
            }
            check(activation.delete()) { "Could not finish catalog activation." }
            activationCommitted = true
            stagedReady.delete()
            progress("done", databaseBytes, databaseBytes)
            return mapOf("version" to version, "databaseBytes" to databaseBytes)
        } catch (error: Exception) {
            if (activation.isFile) {
                try {
                    recover(dir)
                    activationCommitted = !activation.exists()
                } catch (recoveryError: Exception) {
                    error.addSuppressed(recoveryError)
                }
            }
            throw error
        } finally {
            if (activationCommitted || !activation.isFile) {
                staged.delete()
                stagedVersion.delete()
                stagedReady.delete()
                File(dir, "staged.attribution").delete()
            }
            archive.delete()
        }
    }

    private fun validate(path: File, expectedProducts: Long, expectedAliases: Long, expectedSchemaVersion: Long) {
        SQLiteDatabase.openDatabase(
            path.path, null, SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
        ).use { db ->
            db.rawQuery("PRAGMA user_version", null).use { cursor ->
                check(cursor.moveToFirst() && cursor.getLong(0) == expectedSchemaVersion) {
                    "Catalog schema version does not match its manifest."
                }
            }
            try {
                db.rawQuery("PRAGMA quick_check", null).use { cursor ->
                    check(cursor.moveToFirst()) { "Catalog integrity check returned no result." }
                    do {
                        val result = cursor.getString(0)
                        check(result == "ok" || result.contains("no such module: fts5", ignoreCase = true)) {
                            "Catalog integrity check failed."
                        }
                    } while (cursor.moveToNext())
                }
            } catch (error: SQLiteException) {
                // Android's platform SQLite lacks FTS5. The downloaded archive
                // was SHA-256 verified, and the release helper ran quick_check
                // with FTS5 before publication. Still verify every lookup table,
                // index, and declared count below on this device.
                if (!error.message.orEmpty().contains("no such module: fts5", ignoreCase = true)) {
                    throw error
                }
            }
            val required = mapOf(
                "products" to setOf("code", "product_name", "brands", "ingredients_text",
                    "allergens_tags", "traces_tags", "additives_tags", "nova_group",
                    "nutriscore_grade", "requires_review", "quality_status"),
                "barcode_gtin14" to setOf("code", "gtin14"),
                "ingredient_aliases" to setOf("alias_norm", "ingredient_id", "ingredient_name",
                    "match_status", "source"),
            )
            for ((table, fields) in required) {
                db.rawQuery("SELECT type FROM sqlite_master WHERE name = ? LIMIT 1", arrayOf(table)).use { cursor ->
                    check(cursor.moveToFirst() && cursor.getString(0) == "table") {
                        "Catalog table is missing: $table."
                    }
                }
                val present = mutableMapOf<String, String>()
                db.rawQuery("PRAGMA table_info($table)", null).use { cursor ->
                    while (cursor.moveToNext()) present[cursor.getString(1)] = cursor.getString(2)
                }
                check(present.keys.containsAll(fields)) { "Catalog schema is incompatible: $table." }
                val textFields = when (table) {
                    "products" -> setOf("code")
                    "barcode_gtin14" -> setOf("gtin14", "code")
                    else -> setOf("alias_norm")
                }
                check(textFields.all { field ->
                    val declared = present[field].orEmpty().uppercase(Locale.ROOT)
                    listOf("CHAR", "CLOB", "TEXT").any { declared.contains(it) }
                }) { "Catalog identifiers must retain leading zeros: $table." }
            }
            val requiredIndexes = mapOf(
                "products" to "code",
                "barcode_gtin14" to "gtin14",
                "ingredient_aliases" to "alias_norm",
            )
            for ((table, field) in requiredIndexes) {
                var indexed = false
                db.rawQuery("PRAGMA index_list($table)", null).use { indexes ->
                    while (indexes.moveToNext()) {
                        val indexName = indexes.getString(1)
                        if (!indexName.matches(Regex("[A-Za-z0-9_]+"))) continue
                        db.rawQuery("PRAGMA index_info($indexName)", null).use { columns ->
                            while (columns.moveToNext()) {
                                if (columns.getInt(0) == 0 && columns.getString(2) == field) indexed = true
                            }
                        }
                    }
                }
                check(indexed) { "Catalog lookup index is missing: $table.$field." }
            }
            for ((table, expected) in listOf("products" to expectedProducts, "ingredient_aliases" to expectedAliases)) {
                db.rawQuery("SELECT COUNT(*) FROM $table", null).use { cursor ->
                    check(cursor.moveToFirst() && cursor.getLong(0) == expected) { "Catalog count mismatch: $table." }
                }
            }
        }
    }
}
