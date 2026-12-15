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
    final ingredients = _observedIngredients(_sections(vision.lines));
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

  // Keep section boundaries conservative. OCR sometimes interleaves the
  // ingredients column with manufacturer, price and address information.
  static final _sectionBoundary = RegExp(
    r'^\s*(?:contains|may\s+contain|nutrition(?:al)?|allergens?|serving\s+size|(?:every|each|per)\s*100|energy|protein|total\s+fat|carbohydrates?|mfg|lic\.?\s*no|net\s+(?:weight|wt|quantity)|mrp|batch|lot|best\s+before|use\s+by|expiry|storage|directions|customer\s+care|manufactur(?:ed|er|ing)|marketed\s+by|packed\s+by|imported\s+by|distributed\s+by|barcode|by)\b',
    caseSensitive: false,
  );

  static final _mixedMetadata = RegExp(
    r'\b(?:mfg\.?\s*by|by\s*:\s*\w+|(?:pvt|india)\s+ltd|(?:pin\s*code|registered office|consumer care|licence no|postal address)|manufactur(?:er|ing)\s+address|manufactured\s+by|marketed\s+by|packed\s+by|imported\s+by|distributed\s+by|customer\s+care|world\s+trade\s+cent(?:re|er)|(?:new\s+delhi|mumbai|pune|kolkata|chennai|bengaluru)\s*[-–]?\s*\d{3}\s*\d{3}|refer\s+(?:to\s+)?(?:the\s+)?(?:barcode|label)\s+(?:for|and)|for\s+manufacturer\s+address)\b',
    caseSensitive: false,
  );

  static final _declaration = RegExp(
    r'(?:^|[.;]\s*|\s+)(?:allergen(?:s| information| advice)?\s*[:\-]?\s*)?(may\s+(?:also\s+)?contain|contains)\b\s*[:\-]?\s*',
    caseSensitive: false,
  );
  static final _claim = RegExp(r'\b\w+\s+content\s+(?:above|below|at least|more than|less than)\b', caseSensitive: false);

  // ML Kit block order need not be reading order. Keep original lines intact
  // for review and work with spatially separated fragments for extraction.
  static List<ObservedLabelLine> _sections(List<ObservedLabelLine> lines) => [
    for (final line in lines)
      if (!line.truncated)
        if (line.fragments.isEmpty) line else ...line.fragments,
  ];

  static String _beforeDeclaration(String value) =>
      value.split(_declaration).first.split(_claim).first.trim();

  static bool _continuesIngredientColumn(
      ObservedLabelLine previous, ObservedLabelLine line, String previousText) {
    final sameBlock = line.block == previous.block && line.line == previous.line + 1;
    if (previous.left == null || previous.right == null ||
        previous.top == null || previous.bottom == null ||
        line.left == null || line.right == null || line.top == null || line.bottom == null) {
      return sameBlock;
    }
    final height = max(1, previous.bottom! - previous.top!);
    final gap = line.top! - previous.bottom!;
    // Same-row text is not a continuation. Scale the vertical limit to the
    // observed line height and require overlap of the text columns.
    if (line.top! <= previous.top! || gap < -height / 3 || gap > height * 2) {
      return false;
    }
    final overlap = min(previous.right!, line.right!) - max(previous.left!, line.left!);
    final narrower = min(previous.right! - previous.left!, line.right! - line.left!);
    final aligned = (previous.left! - line.left!).abs() <= height * 2;
    if (!aligned && (narrower <= 0 || overlap < narrower * 0.5)) return false;
    if (sameBlock) return true;
    // Crossing ML Kit blocks needs stronger evidence than nearby Y position.
    return aligned && overlap > 0 &&
        (previousText.endsWith(',') || previousText.endsWith(';') ||
         previousText.endsWith(':') || RegExp(r'\band$', caseSensitive: false).hasMatch(previousText) || RegExp(r'[\[(][^)\]]*$').hasMatch(previousText));
  }

  static String? _observedIngredientsRaw(List<ObservedLabelLine> lines) {
    final start = lines.indexWhere((line) =>
        RegExp(r'^\s*ingredients\b\s*:?', caseSensitive: false).hasMatch(line.text));
    if (start < 0) return null;
    final parts = <String>[];
    final first = lines[start].text.replaceFirst(
      RegExp(r'^\s*ingredients\b\s*:?\s*', caseSensitive: false), '',
    ).trim();
    // Do not promote a mixed-column OCR line (including its percentages)
    // to structured ingredients. The original OCR lines remain as evidence.
    if (_mixedMetadata.hasMatch(first)) return null;
    final prefix = _beforeDeclaration(first);
    if (prefix != first) return prefix.isEmpty ? null : prefix;
    if (first.isNotEmpty) parts.add(first);
    var previous = lines[start];
    for (var i = start + 1; i < lines.length && i <= start + 20; i++) {
      final line = lines[i];
      final value = line.text.trim();
      if (line.left != null && previous.right != null && line.left! >= previous.right!) continue;
      if (line.right != null && previous.left != null && line.right! <= previous.left!) continue;
      if (value.isEmpty || _sectionBoundary.hasMatch(value) ||
          _mixedMetadata.hasMatch(value)) {
        break;
      }
      if (!_continuesIngredientColumn(previous, line, previous.text.trim())) break;
      if (parts.join(' ').length + value.length > 4000) break;
      final ingredient = _beforeDeclaration(value);
      if (ingredient.isNotEmpty) parts.add(ingredient);
      if (ingredient != value) break;
      previous = line;
    }
    final raw = parts.join(' ').trim();
    return raw.isEmpty || _mixedMetadata.hasMatch(raw) ? null : raw;
  }

  static List<String> _observedIngredients(List<ObservedLabelLine> lines) {
    final raw = _observedIngredientsRaw(lines);
    return raw == null ? <String>[] : _splitTopLevel(raw, omitIncompleteGroup: true)
        .map((part) => part.trim()).where((part) => part.isNotEmpty).take(100).toList();
  }

  /// Commas inside an ingredient group are part of that printed group.
  static List<String> _splitTopLevel(String raw, {bool omitIncompleteGroup = false}) {
    final parts = <String>[];
    final current = StringBuffer();
    final closing = <String>[];
    const pairs = {'(': ')', '[': ']', '{': '}'};
    for (var i = 0; i < raw.length; i++) {
      final character = raw[i];
      if (character == ',' && i > 0 && i + 1 < raw.length &&
          RegExp(r'\d,\d').hasMatch(raw.substring(i - 1, i + 2))) {
        current.write(character);
        continue;
      }
      if (pairs.containsKey(character)) {
        closing.add(pairs[character]!);
      } else if (closing.isNotEmpty && character == closing.last) {
        closing.removeLast();
      } else if (omitIncompleteGroup && pairs.containsValue(character)) {
        return parts;
      } else if (closing.isEmpty && (character == ',' || character == ';')) {
        parts.add(current.toString());
        current.clear();
        continue;
      }
      current.write(character);
    }
    // An unfinished ingredient group is not a reliable structured ingredient.
    // Do not drop explicit allergen declarations even when brackets are incomplete.
    if (closing.isEmpty || !omitIncompleteGroup) parts.add(current.toString());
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
    final lines = _sections(vision.lines);
    final ingredientsRaw = _observedIngredientsRaw(lines);
    final ingredients = _observedIngredients(lines);
    final incompleteIngredients = ingredientsRaw != null &&
        (ingredientsRaw.endsWith(',') || ingredientsRaw.endsWith(';') ||
         _splitTopLevel(ingredientsRaw).length > ingredients.length);
    final ingredientHeadingObserved = lines.any((line) =>
        RegExp(r'^\s*ingredients\b', caseSensitive: false).hasMatch(line.text));
    final additives = FoodScanService.inspectAdditives(ingredients);
    final contains = <String>[];
    final mayContain = <String>[];
    var declarationObserved = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (RegExp(r'^\s*allergens?\b', caseSensitive: false).hasMatch(line.text)) declarationObserved = true;
      if (_mixedMetadata.hasMatch(line.text) ||
          RegExp(r'^\s*(every|each|per)\s*100', caseSensitive: false).hasMatch(line.text)) {
        continue;
      }
      final matches = _declaration.allMatches(line.text).toList();
      for (var k = 0; k < matches.length; k++) {
        final match = matches[k];
        var text = line.text.substring(match.end, k + 1 < matches.length
            ? matches[k + 1].start : line.text.length).trim();
        if (RegExp(r'^(?:no\b|less than|\d|added\b|per\b|permitted\b|natural\b|artificial\b|approx\w*\b)', caseSensitive: false).hasMatch(text)) continue;
        declarationObserved = true;
        for (var j = i + 1; j < lines.length && j <= i + 3 && k == matches.length - 1; j++) {
          final next = lines[j];
          if (text.isNotEmpty && !RegExp(r'(?:[,;]|\band)$', caseSensitive: false).hasMatch(text)) break;
          if (_sectionBoundary.hasMatch(next.text) || _mixedMetadata.hasMatch(next.text) ||
              !_continuesIngredientColumn(lines[j - 1], next, lines[j - 1].text.trim())) {
            break;
          }
          text = '$text ${next.text}'.trim();
        }
        final declaration = text.split(_claim).first.split(RegExp(r'\.\s+')).first
            .replaceFirst(RegExp(r'\.$'), '').trim();
        final values = _splitTopLevel(declaration)
            .map((part) => part.trim()).where((part) => part.isNotEmpty).take(20);
        (match.group(1)!.toLowerCase() == 'contains' ? contains : mayContain).addAll(values);
      }
    }
    final allergenStatus = contains.isNotEmpty || mayContain.isNotEmpty ? 'partial' :
        declarationObserved ? 'unreadable' : 'not_assessed';
    final preferenceMatches = LocalAllergenMatcher.match(
      ingredients: ingredients, preferences: allergies,
      contains: contains, mayContain: mayContain,
    );
    final nutrition = LocalNutritionParser.parse(lines);
    final unambiguous = catalog != null && catalog['ambiguous'] != true;
    final catalogName = unambiguous ? (catalog['productName'] as String?)?.trim() : null;
    final random = Random.secure();
    final scanId = List.generate(32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final now = DateTime.now();
    final usefulText = ingredients.isNotEmpty || nutrition != null || contains.isNotEmpty || mayContain.isNotEmpty;
    if (!usefulText && (catalogName == null || catalogName.isEmpty)) {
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
      allergenEvidenceStatus: allergenStatus,
      scannedAt: now,
      analysisEngine: 'local',
      storageOrigin: 'device',
      catalogVersion: catalogVersion,
      labelDetails: {
        'version': 2,
        'revision': 1,
        'coverage': {
          'ingredients': ingredients.isEmpty
              ? (ingredientHeadingObserved ? 'unreadable' : 'not_assessed') : 'partial',
          'nutrition': nutrition != null ? 'partial' :
              LocalNutritionParser.observed(lines) ? 'unreadable' : 'not_assessed',
          'allergens': allergenStatus,
        },
        'sourcePanels': [
          {'panelId': 'primary', 'panelType': 'primary', 'revision': 1, 'imageStorage': 'local_only',
            'capturedAt': now.toIso8601String()},
        ],
        // Composition must use the vetted ingredient list, not raw OCR text.
        if (incompleteIngredients) 'unreadableIngredientRows': true,
        'ingredientTreeFromObservedList': true,
        if (ingredientsRaw != null && ingredientsRaw.isNotEmpty) 'ingredientsRaw': ingredientsRaw,
        if (aliasCandidates.isNotEmpty) 'ingredientAliasCandidates': aliasCandidates,
        if (preferenceMatches.isNotEmpty)
          'preferenceMatches': [for (final match in preferenceMatches) match.toJson()],
        ...?nutrition,
        'identity': {
          'barcodeRaw': ?observedBarcode,
          'catalogMatchedBarcode': ?matchedBarcode,
          'barcodesObserved': [for (final barcode in vision.barcodes) barcode.value],
        },
        'catalogReferenceOnly': catalogName != null,
        'catalogReviewRequired': catalog?['requiresReview'] == true || catalog?['ambiguous'] == true,
        'ocrLines': [
          for (final line in vision.lines)
            {'text': line.text, 'block': line.block, 'line': line.line,
              if (line.truncated) 'truncated': true,
              if (line.fragments.isNotEmpty) 'fragments': [
                for (final f in line.fragments)
                  {'text': f.text, 'left': f.left, 'top': f.top, 'right': f.right, 'bottom': f.bottom},
              ],
              'left': line.left, 'top': line.top, 'right': line.right, 'bottom': line.bottom},
        ],
      },
    );
  }
}
