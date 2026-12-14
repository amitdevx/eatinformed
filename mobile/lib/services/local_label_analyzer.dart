import 'dart:io';
import 'dart:math';

import '../models/food_contracts.dart';
import 'catalog_lookup.dart';
import 'label_vision.dart';
import 'local_nutrition_parser.dart';

/// Builds an evidence-limited result. A barcode hit is a catalog reference, not a verified label.
class LocalLabelAnalyzer {
  LocalLabelAnalyzer._();
  static final instance = LocalLabelAnalyzer._();

  Future<FoodScanResult> analyze(File photo) async {
    final vision = await LabelVision.instance.read(photo);
    if (!vision.ocrAvailable && !vision.barcodeAvailable) {
      throw const FormatException('On-device reading is unavailable on this device.');
    }
    Map<String, dynamic>? catalog;
    for (final barcode in vision.barcodes) {
      if (RegExp(r'^[0-9]{8,14}$').hasMatch(barcode.value)) {
        try {
          catalog = await CatalogLookup.instance.barcode(barcode.value);
        } catch (_) {
          // A missing catalog never turns observed OCR evidence into a cloud request.
        }
        if (catalog != null) break;
      }
    }
    String? catalogVersion;
    try {
      catalogVersion = (await CatalogLookup.instance.installedRelease)?.version;
    } catch (_) {
      // The label result is still usable without a catalog.
    }
    return fromEvidence(vision, catalog: catalog, catalogVersion: catalogVersion);
  }

  static FoodScanResult fromEvidence(LabelVisionResult vision, {Map<String, dynamic>? catalog, String? catalogVersion}) {
    final observedBarcode = vision.barcodes.isEmpty ? null : vision.barcodes.first.value;
    final ingredientsLine = vision.lines
        .where((line) => RegExp(r'^\s*ingredients\s*:', caseSensitive: false).hasMatch(line.text))
        .firstOrNull;
    final ingredientsRaw = ingredientsLine?.text.replaceFirst(
      RegExp(r'^\s*ingredients\s*:\s*', caseSensitive: false), '',
    ).trim();
    final ingredients = ingredientsRaw == null || ingredientsRaw.isEmpty
        ? <String>[]
        : ingredientsRaw.split(',').map((part) => part.trim()).where((part) => part.isNotEmpty).take(100).toList();
    final nutrition = LocalNutritionParser.parse(vision.lines);
    final unambiguous = catalog != null && catalog['ambiguous'] != true;
    final catalogName = unambiguous && catalog != null ? (catalog['productName'] as String?)?.trim() : null;
    final random = Random.secure();
    final scanId = List.generate(32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final now = DateTime.now();
    if (vision.lines.isEmpty && catalogName == null) {
      throw const FormatException('No readable label or exact catalog match was found. Retake the photo.');
    }
    return FoodScanResult(
      scanId: scanId,
      productName: catalogName == null || catalogName.isEmpty ? 'Unidentified label' : catalogName,
      brand: unambiguous && catalog != null ? catalog['brand'] as String? : null,
      ingredients: ingredients,
      scannedAt: now,
      analysisEngine: 'local',
      storageOrigin: 'device',
      catalogVersion: catalogVersion,
      labelDetails: {
        'version': 2,
        'revision': 1,
        'coverage': {
          'ingredients': ingredients.isEmpty ? 'not_assessed' : 'partial',
          'nutrition': nutrition == null ? 'not_assessed' : 'partial',
          'allergens': 'not_assessed',
        },
        'sourcePanels': [
          {'panelId': 'primary', 'panelType': 'primary', 'revision': 1, 'imageStorage': 'local_only',
            'capturedAt': now.toIso8601String()},
        ],
        if (ingredientsRaw != null && ingredientsRaw.isNotEmpty) 'ingredientsRaw': ingredientsRaw,
        ...?nutrition,
        'identity': {if (observedBarcode != null) 'barcodeRaw': observedBarcode},
        'catalogReferenceOnly': catalogName != null,
        if (catalog != null) 'catalogReviewRequired': catalog['requiresReview'] == true || catalog['ambiguous'] == true,
        'ocrLines': [
          for (final line in vision.lines)
            {'text': line.text, 'block': line.block, 'line': line.line,
              'left': line.left, 'top': line.top, 'right': line.right, 'bottom': line.bottom},
        ],
      },
    );
  }
}
