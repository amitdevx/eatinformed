import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'food_scan_service.dart' show prepareVisionPhoto;

class ObservedLabelLine {
  const ObservedLabelLine(this.text, this.block, this.line, this.left, this.top, this.right, this.bottom, {this.fragments = const [], this.truncated = false});

  final List<ObservedLabelLine> fragments;
  final bool truncated;

  final String text;
  final int block;
  final int line;
  final int? left;
  final int? top;
  final int? right;
  final int? bottom;
}

class ObservedBarcode {
  const ObservedBarcode(this.value, this.format);
  final String value;
  final int format;
}

class LabelVisionResult {
  const LabelVisionResult({required this.lines, required this.barcodes, required this.ocrAvailable, required this.barcodeAvailable});
  final List<ObservedLabelLine> lines;
  final List<ObservedBarcode> barcodes;
  final bool ocrAvailable;
  final bool barcodeAvailable;
}

/// A single bounded, on-device OCR/barcode pass over the captured photo.
class LabelVision {
  LabelVision._();
  static final instance = LabelVision._();
  static const _channel = MethodChannel('eatinformed/label_vision');

  Future<LabelVisionResult> read(File photo) async {
    final size = await photo.length();
    if (size < 1 || size > 20 * 1024 * 1024) {
      throw const FormatException('Choose a smaller label photo.');
    }
    final bytes = await photo.readAsBytes();
    final jpeg = await compute(prepareVisionPhoto, bytes);
    final dir = await getTemporaryDirectory();
    final random = Random.secure();
    final token = List.generate(12, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final normalized = File('${dir.path}/food_label_$token.jpg');
    try {
      await normalized.writeAsBytes(jpeg, flush: true);
      final result = await _channel.invokeMethod<Map<Object?, Object?>>('read', {'path': normalized.path});
      if (result == null) throw const FormatException('No OCR result was returned.');
      final rawLines = result['lines'];
      final rawBarcodes = result['barcodes'];
      return LabelVisionResult(
        lines: [
          for (final item in rawLines is List ? rawLines : const [])
            if (item is Map && item['text'] is String)
              ObservedLabelLine(
                item['text'] as String,
                (item['block'] as num?)?.toInt() ?? 0,
                (item['line'] as num?)?.toInt() ?? 0,
                (item['left'] as num?)?.toInt(),
                (item['top'] as num?)?.toInt(),
                (item['right'] as num?)?.toInt(),
                (item['bottom'] as num?)?.toInt(),
                truncated: item['truncated'] == true,
                fragments: [
                  for (final part in (item['fragments'] as List? ?? const []).whereType<Map>())
                    ObservedLabelLine(part['text'] as String, item['block'] as int, item['line'] as int,
                        part['left'] as int, part['top'] as int, part['right'] as int, part['bottom'] as int),
                ],
              ),
        ],
        barcodes: [
          for (final item in rawBarcodes is List ? rawBarcodes : const [])
            if (item is Map && item['value'] is String)
              ObservedBarcode(item['value'] as String, (item['format'] as num?)?.toInt() ?? 0),
        ],
        ocrAvailable: result['ocrAvailable'] == true,
        barcodeAvailable: result['barcodeAvailable'] == true,
      );
    } finally {
      if (await normalized.exists()) await normalized.delete();
    }
  }
}
