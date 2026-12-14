import 'dart:io';
import 'dart:math';

import '../models/food_contracts.dart';
import 'catalog_lookup.dart';
import 'food_scan_service.dart';
import 'label_vision.dart';
import 'local_allergen_matcher.dart';
import 'local_nutrition_parser.dart';

/// Builds an evidence-limited result. A barcode hit is a catalog reference, not a verified label.
class LocalLabelAnalyzer {
  LocalLabelAnalyzer._();
  static final instance = LocalLabelAnalyzer._();

  Future<FoodScanResult> analyze(File photo, {required List<String> allergies}) async {
    final vision = await LabelVision.instance.read(photo);
    if (!vision.ocrAvailable && !vision.barcodeAvailable) {
      throw const FormatException('On-device reading is unavailable on this device.');
    }
    Map<String, dynamic>? catalog;
    String? matchedBarcode;
    for (final barcode in vision.barcodes) {
      if (RegExp(r'^[0-9]{8,14}$').hasMatch(barcode.value)) {
        try {
          catalog = await CatalogLookup.instance.barcode(barcode.value);
        } catch (_) {
          // A missing catalog never turns observed OCR evidence into a cloud request.
        }
        if (catalog != null) {
          matchedBarcode = barcode.value;
          break;
        }
      }
    }
    String? catalogVersion;
    try {
      catalogVersion = (await CatalogLookup.instance.installedRelease)?.version;
    } catch (_) {
      // The label result is still usable without a catalog.
    }
    final ingredients = _observedIngredients(vision.lines);
    final aliases = <Map<String, dynamic>>[];
    if (catalogVersion != null) {
      for (final ingredient in ingredients.take(40)) {
        try {
          final matches = await CatalogLookup.instance.alias(ingredient);
          if (matches.isNotEmpty) {
            aliases.add({'observed': ingredient, 'candidates': matches});
          }
        } catch (_) {
          break;
        }
      }
    }
    try {
      await FoodScanService.ensureAdditiveCatalogLoaded();
    } catch (_) {
      // Explicit codes can still be reported as unrecognized when the bundled index fails.
    }
    return fromEvidence(vision, catalog: catalog, catalogVersion: catalogVersion,
        matchedBarcode: matchedBarcode, aliasCandidates: aliases, allergies: allergies);
  }

  static String? _observedIngredientsRaw(List<ObservedLabelLine> lines) {
    final start = lines.indexWhere((line) =>
        RegExp(r'^\s*ingredients\b\s*:?', caseSensitive: false).hasMatch(line.text));
    if (start < 0) return null;
    final parts = <String>[];
    final first = lines[start].text.replaceFirst(
      RegExp(r'^\s*ingredients\b\s*:?\s*', caseSensitive: false), '',
    ).trim();
    if (first.isNotEmpty) {
      parts.add(first);
    }
    var previous = lines[start];
    for (var i = start + 1; i < lines.length && i <= start + 5; i++) {
      final line = lines[i];
      if (RegExp(r'^\s*(contains|may contain|nutrition|allergens?|serving size|per\s+100)\b',
          caseSensitive: false).hasMatch(line.text)) {
        break;
      }
      final nearby = previous.top != null && previous.bottom != null && line.top != null &&
          line.top! >= previous.top! && line.top! - previous.bottom! <= 40;
      if (!nearby && (line.block != previous.block || line.line <= previous.line)) {
        break;
      }
      final value = line.text.trim();
      if (value.isEmpty) {
        break;
      }
      parts.add(value);
      previous = line;
    }
    final raw = parts.join(' ').trim();
    return raw.isEmpty ? null : raw;
  }

  static List<String> _observedIngredients(List<ObservedLabelLine> lines) {
    final raw = _observedIngredientsRaw(lines);
    return raw == null ? <String>[] : _splitTopLevel(raw)
        .map((part) => part.trim()).where((part) => part.isNotEmpty).take(100).toList();
  }

  /// Commas inside an ingredient group are part of that printed group.
  static List<String> _splitTopLevel(String raw) {
    final parts = <String>[];
    final current = StringBuffer();
    final closing = <String>[];
    const pairs = {'(': ')', '[': ']', '{': '}'};
    for (final rune in raw.runes) {
      final character = String.fromCharCode(rune);
      if (pairs.containsKey(character)) {
        closing.add(pairs[character]!);
      } else if (closing.isNotEmpty && character == closing.last) {
        closing.removeLast();
      } else if (closing.isEmpty && (character == ',' || character == ';')) {
        parts.add(current.toString());
        current.clear();
        continue;
      }
      current.write(character);
    }
    parts.add(current.toString());
    return parts;
  }

  static FoodScanResult fromEvidence(LabelVisionResult vision, {Map<String, dynamic>? catalog,
      String? catalogVersion, String? matchedBarcode,
      List<Map<String, dynamic>> aliasCandidates = const [],
      List<String> allergies = const []}) {
    if (matchedBarcode != null && !vision.barcodes.any((barcode) => barcode.value == matchedBarcode)) {
      throw ArgumentError.value(matchedBarcode, 'matchedBarcode', 'Barcode was not observed in this photo.');
    }
    final observedBarcode = matchedBarcode ?? (vision.barcodes.isEmpty ? null : vision.barcodes.first.value);
    final ingredientsRaw = _observedIngredientsRaw(vision.lines);
    final ingredients = _observedIngredients(vision.lines);
    final additives = FoodScanService.inspectAdditives(ingredients);
    final contains = <String>[];
    final mayContain = <String>[];
    for (final line in vision.lines) {
      final match = RegExp(r'^\s*(contains|may contain)\s*:\s*(.+)$', caseSensitive: false)
          .firstMatch(line.text);
      if (match == null) continue;
      final values = _splitTopLevel(match.group(2)!)
          .map((part) => part.trim()).where((part) => part.isNotEmpty).take(20);
      (match.group(1)!.toLowerCase() == 'contains' ? contains : mayContain).addAll(values);
    }
    final preferenceMatches = LocalAllergenMatcher.match(
      ingredients: ingredients, preferences: allergies,
      contains: contains, mayContain: mayContain,
    );
    final nutrition = LocalNutritionParser.parse(vision.lines);
    final unambiguous = catalog != null && catalog['ambiguous'] != true;
    final catalogName = unambiguous ? (catalog['productName'] as String?)?.trim() : null;
    final random = Random.secure();
    final scanId = List.generate(32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final now = DateTime.now();
    final usefulText = ingredients.isNotEmpty || nutrition != null || contains.isNotEmpty || mayContain.isNotEmpty;
    if (!usefulText && catalogName == null) {
      throw const FormatException('No readable label or exact catalog match was found. Retake the photo.');
    }
    return FoodScanResult(
      scanId: scanId,
      productName: catalogName == null || catalogName.isEmpty ? 'Unidentified label' : catalogName,
      brand: unambiguous ? catalog['brand'] as String? : null,
      ingredients: ingredients,
      additives: [for (final entry in additives.matchedEntries) entry.name,
        ...additives.unrecognizedCodes],
      warnings: [for (final match in preferenceMatches) match.message],
      containsStatements: contains,
      mayContainStatements: mayContain,
      allergenEvidenceStatus: contains.isNotEmpty || mayContain.isNotEmpty ? 'partial' : 'not_assessed',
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
          'allergens': contains.isNotEmpty || mayContain.isNotEmpty ? 'partial' : 'not_assessed',
        },
        'sourcePanels': [
          {'panelId': 'primary', 'panelType': 'primary', 'revision': 1, 'imageStorage': 'local_only',
            'capturedAt': now.toIso8601String()},
        ],
        if (ingredientsRaw != null && ingredientsRaw.isNotEmpty) 'ingredientsRaw': ingredientsRaw,
        if (aliasCandidates.isNotEmpty) 'ingredientAliasCandidates': aliasCandidates,
        if (preferenceMatches.isNotEmpty)
          'preferenceMatches': [for (final match in preferenceMatches) match.toJson()],
        ...?nutrition,
        'identity': {
          'barcodeRaw': ?observedBarcode,
          if (matchedBarcode != null) 'catalogMatchedBarcode': matchedBarcode,
          'barcodesObserved': [for (final barcode in vision.barcodes) barcode.value],
        },
        'catalogReferenceOnly': catalogName != null,
        'catalogReviewRequired': catalog?['requiresReview'] == true || catalog?['ambiguous'] == true,
        'ocrLines': [
          for (final line in vision.lines)
            {'text': line.text, 'block': line.block, 'line': line.line,
              'left': line.left, 'top': line.top, 'right': line.right, 'bottom': line.bottom},
        ],
      },
    );
  }
}
