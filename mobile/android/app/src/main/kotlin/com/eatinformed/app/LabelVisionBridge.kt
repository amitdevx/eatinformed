package com.eatinformed.app

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Runs bundled ML Kit once per bounded captured label; never starts on app boot. */
object LabelVisionBridge {
    fun attach(context: Context, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "read") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val rawPath = call.argument<String>("path")
            val file = rawPath?.let(::File)
            if (file == null || !file.isFile || file.parentFile?.canonicalFile != context.cacheDir.canonicalFile ||
                !file.name.matches(Regex("food_label_[a-zA-Z0-9_-]+\\.jpg")) ||
                file.length() !in 1L..(3 * 1024 * 1024).toLong()) {
                result.error("invalid_label", "Choose a valid captured label photo.", null)
                return@setMethodCallHandler
            }
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, bounds)
            if (bounds.outWidth !in 1..1600 || bounds.outHeight !in 1..1600 ||
                bounds.outWidth.toLong() * bounds.outHeight > 2_560_000L) {
                result.error("invalid_label", "Choose a smaller readable label photo.", null)
                return@setMethodCallHandler
            }
            val image = try {
                InputImage.fromFilePath(context, Uri.fromFile(file))
            } catch (_: Exception) {
                result.error("invalid_label", "This label photo could not be opened.", null)
                return@setMethodCallHandler
            }
            val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            recognizer.process(image)
                .addOnCompleteListener { textTask ->
                    recognizer.close()
                    val lines = if (textTask.isSuccessful) {
                        textTask.result.textBlocks.flatMapIndexed { blockIndex, block ->
                            block.lines.mapIndexed { lineIndex, line ->
                                val box = line.boundingBox
                                mapOf(
                                    "text" to line.text.take(300),
                                    "block" to blockIndex,
                                    "line" to lineIndex,
                                    "left" to box?.left,
                                    "top" to box?.top,
                                    "right" to box?.right,
                                    "bottom" to box?.bottom,
                                )
                            }
                        }.take(500)
                    } else emptyList()
                    val scanner = BarcodeScanning.getClient(
                        BarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_ALL_FORMATS).build(),
                    )
                    scanner.process(image).addOnCompleteListener { barcodeTask ->
                        scanner.close()
                        val barcodes = if (barcodeTask.isSuccessful) {
                            barcodeTask.result.take(20).mapNotNull { barcode ->
                                barcode.rawValue?.let { value ->
                                    mapOf("value" to value, "format" to barcode.format)
                                }
                            }
                        } else emptyList()
                        result.success(mapOf(
                            "lines" to lines,
                            "barcodes" to barcodes,
                            "ocrAvailable" to textTask.isSuccessful,
                            "barcodeAvailable" to barcodeTask.isSuccessful,
                        ))
                    }
                }
        }
    }
}
