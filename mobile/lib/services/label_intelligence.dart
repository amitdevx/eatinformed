import 'dart:math' as math;

import '../models/food_contracts.dart';
import 'food_scan_service.dart';

enum LabelValueQualifier {
  exact,
  lessThan,
  lessEqual,
  greaterThan,
  approximate,
  range,
  trace,
  unknown,
}

enum LabelPrepState { asSold, asPrepared, unknown }

enum LabelColumnBasis { per100g, per100mL, serving, pack, unit, other, unknown }

enum LabelColumnKind { amount, referencePercent }

class ParsedLabelQuantity {
  const ParsedLabelQuantity({
    required this.raw,
    required this.qualifier,
    required this.value,
    required this.minValue,
    required this.maxValue,
    required this.unit,
    required this.unitRaw,
    this.ambiguousNumber = false,
    this.caveat,
  });

  final String? raw;
  final LabelValueQualifier qualifier;
  final double? value;
  final double? minValue;
  final double? maxValue;
  final String? unit;
  final String? unitRaw;
  final bool ambiguousNumber;
  final String? caveat;
}

class LabelScaleResult {
  const LabelScaleResult({
    required this.allowed,
    this.reason,
    required this.qualifier,
    this.value,
    this.minValue,
    this.maxValue,
    this.unit,
    this.formatted,
    this.derived = false,
  });

  final bool allowed;
  final String? reason;
  final LabelValueQualifier qualifier;
  final double? value;
  final double? minValue;
  final double? maxValue;
  final String? unit;
  final String? formatted;
  final bool derived;
}

class LabelNutritionColumn {
  const LabelNutritionColumn({
    required this.id,
    required this.rawHeader,
    required this.basis,
    this.basisQuantityRaw,
    this.basisUnitRaw,
    this.servingId,
    required this.kind,
    this.reference,
  });

  final String id;
  final String rawHeader;
  final LabelColumnBasis basis;
  final String? basisQuantityRaw;
  final String? basisUnitRaw;
  final String? servingId;
  final LabelColumnKind kind;
  final String? reference;
}

class LabelNutritionRowV2 {
  const LabelNutritionRowV2({
    required this.id,
    required this.name,
    this.canonicalId,
    this.parentRowId,
    this.unitRaw,
    required this.cells,
  });

  final String id;
  final String name;
  final String? canonicalId;
  final String? parentRowId;
  final String? unitRaw;
  final Map<String, ParsedLabelQuantity> cells;
}

class LabelNutritionTableV2 {
  const LabelNutritionTableV2({
    required this.id,
    this.panelId,
    this.rawHeader,
    required this.state,
    required this.columns,
    required this.rows,
    this.footnotes = const [],
  });

  final String id;
  final String? panelId;
  final String? rawHeader;
  final LabelPrepState state;
  final List<LabelNutritionColumn> columns;
  final List<LabelNutritionRowV2> rows;
  final List<String> footnotes;
}

class LabelServingDef {
  const LabelServingDef({
    required this.id,
    required this.raw,
    this.householdMeasureRaw,
    this.metricQuantity,
    this.countQuantity,
    this.servingsPerContainer,
    this.prepState = LabelPrepState.unknown,
  });

  final String id;
  final String raw;
  final String? householdMeasureRaw;
  final ParsedLabelQuantity? metricQuantity;
  final ParsedLabelQuantity? countQuantity;
  final ParsedLabelQuantity? servingsPerContainer;
  final LabelPrepState prepState;
}

class LabelIngredientPercent {
  const LabelIngredientPercent({
    required this.raw,
    required this.value,
    this.minValue,
    this.maxValue,
    required this.qualifier,
    required this.basis,
    this.footnoteMarker,
  });

  final String raw;
  final double? value;
  final double? minValue;
  final double? maxValue;
  final LabelValueQualifier qualifier;
  final String basis; // 'product' | 'compound' | 'unknown'
  final String? footnoteMarker;
}

class LabelIngredientNode {
  const LabelIngredientNode({
    required this.id,
    required this.order,
    required this.rawText,
    required this.name,
    this.percent,
    required this.basis,
    this.children = const [],
    this.additiveCodes = const [],
    this.categories = const [],
  });

  final String id;
  final int order;
  final String rawText;
  final String name;
  final LabelIngredientPercent? percent;
  final String basis;
  final List<LabelIngredientNode> children;
  final List<String> additiveCodes;
  final List<String> categories;
}

class LabelIngredientTree {
  const LabelIngredientTree({
    this.rawText,
    required this.basis,
    required this.basisVerified,
    required this.footnotesResolved,
    required this.hasUnresolvedMarkers,
    required this.nodes,
    this.declaredTopLevelSum,
    this.unspecifiedResidual,
    required this.donutEligible,
    this.donutIneligibleReason,
    this.categoryCounts = const {},
  });

  final String? rawText;
  final String basis;
  final bool basisVerified;
  final bool footnotesResolved;
  final bool hasUnresolvedMarkers;
  final List<LabelIngredientNode> nodes;
  final double? declaredTopLevelSum;
  final double? unspecifiedResidual;
  final bool donutEligible;
  final String? donutIneligibleReason;
  final Map<String, int> categoryCounts;
}

class LabelConflictItem {
  const LabelConflictItem({
    required this.id,
    required this.kind,
    required this.message,
    this.printedValues = const [],
  });

  final String id;
  final String kind;
  final String message;
  final List<String> printedValues;
}

class LabelMetadataV2 {
  const LabelMetadataV2({
    this.storage,
    this.dateRaw,
    this.parsedIsoDate,
    this.batch,
    this.license,
    this.manufacturer,
    this.origin,
    this.mrp,
    this.preparation,
    this.claims = const [],
    this.barcodeRaw,
    this.netQuantityRaw,
    this.drainedQuantityRaw,
    this.unitCountRaw,
    this.multipackUnitQuantityRaw,
    this.servingsPerContainerRaw,
  });

  final String? storage;
  final String? dateRaw;
  final String? parsedIsoDate;
  final String? batch;
  final String? license;
  final String? manufacturer;
  final String? origin;
  final String? mrp;
  final String? preparation;
  final List<String> claims;
  final String? barcodeRaw;
  final String? netQuantityRaw;
  final String? drainedQuantityRaw;
  final String? unitCountRaw;
  final String? multipackUnitQuantityRaw;
  final String? servingsPerContainerRaw;

  bool get hasAny =>
      storage != null ||
      dateRaw != null ||
      batch != null ||
      license != null ||
      manufacturer != null ||
      origin != null ||
      mrp != null ||
      preparation != null ||
      claims.isNotEmpty ||
      barcodeRaw != null ||
      netQuantityRaw != null ||
      drainedQuantityRaw != null ||
      unitCountRaw != null ||
      multipackUnitQuantityRaw != null ||
      servingsPerContainerRaw != null;
}

class LabelSourcePanel {
  const LabelSourcePanel({
    required this.panelId,
    required this.panelType,
    required this.revision,
    required this.imageStorage,
    this.coverage = const {},
    this.capturedAt,
  });

  final String panelId;
  final String panelType;
  final int revision;
  final String imageStorage;
  final Map<String, String> coverage;
  final String? capturedAt;
}

class LabelIntelligenceEngine {
  static String? normalizeUnit(String? unitRaw) {
    if (unitRaw == null) return null;
    final u = unitRaw.trim();
    if (u.isEmpty) return null;
    switch (u.toLowerCase()) {
      case 'kcal':
      case 'cal':
      case 'calories':
        return 'kcal';
      case 'kj':
        return 'kJ';
      case 'g':
      case 'gm':
      case 'gms':
      case 'gram':
      case 'grams':
        return 'g';
      case 'mg':
        return 'mg';
      case 'ug':
      case 'µg':
      case 'μg':
      case 'mcg':
        return 'ug';
      case 'ml':
      case 'milliliter':
      case 'millilitre':
        return 'mL';
      case 'l':
      case 'liter':
      case 'litre':
        return 'L';
      case '%':
      case 'pct':
      case 'percent':
        return '%';
      case 'iu':
        return 'IU';
      default:
        return 'other';
    }
  }

  static bool isMassUnit(String? unit) => unit == 'g' || unit == 'mg' || unit == 'ug';
  static bool isVolumeUnit(String? unit) => unit == 'mL' || unit == 'L';

  static double massToGrams(double v, String unit) {
    if (unit == 'g') return v;
    if (unit == 'mg') return v / 1000.0;
    return v / 1000000.0;
  }

  static double volumeToMl(double v, String unit) => unit == 'L' ? v * 1000.0 : v;

  static double roundClean(double n, [int decimals = 4]) {
    if (!n.isFinite) return n;
    final factor = math.pow(10, decimals).toDouble();
    final r = ((n * factor).round()) / factor;
    return r == 0 ? 0.0 : r;
  }

  static String formatCleanNumber(double n) {
    final r = roundClean(n, 4);
    if (r == r.roundToDouble()) return r.round().toString();
    var s = r.toStringAsFixed(4);
    s = s.replaceFirst(RegExp(r'\.?0+$'), '');
    return s;
  }

  static ({double? value, bool ambiguous}) _parseNumberToken(String token) {
    final compact = token.replaceAll('\u00a0', ' ').trim();
    if (compact.isEmpty) return (value: null, ambiguous: false);
    var normalized = compact.replaceAllMapped(RegExp(r'(\d)\s+(?=\d{3}(?:[^\d]|$))'), (m) => m.group(1)!);
    if (RegExp(r'^\d{1,3}(?:,\d{3})+$').hasMatch(normalized)) {
      return (value: double.tryParse(normalized.replaceAll(',', '')), ambiguous: true);
    }
    if (RegExp(r'^\d+,\d+$').hasMatch(normalized)) {
      normalized = normalized.replaceAll(',', '.');
    } else if (RegExp(r'^\d{1,3}(?:,\d{3})+\.\d+$').hasMatch(normalized)) {
      normalized = normalized.replaceAll(',', '');
    } else if (RegExp(r'^\d{1,3}(?:\.\d{3})+,\d+$').hasMatch(normalized)) {
      normalized = normalized.replaceAll('.', '').replaceAll(',', '.');
    }
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite) return (value: null, ambiguous: true);
    return (value: parsed, ambiguous: false);
  }

  static ParsedLabelQuantity parseCellQuantity(String? rawInput, {String? fallbackUnitRaw}) {
    final raw = rawInput?.trim();
    final fallbackUnit = normalizeUnit(fallbackUnitRaw);
    if (raw == null ||
        raw.isEmpty ||
        raw == '-' ||
        raw == '—' ||
        raw == '–' ||
        RegExp(r'^n/?a$', caseSensitive: false).hasMatch(raw) ||
        raw == '?') {
      return ParsedLabelQuantity(
        raw: raw,
        qualifier: LabelValueQualifier.unknown,
        value: null,
        minValue: null,
        maxValue: null,
        unit: fallbackUnit,
        unitRaw: fallbackUnitRaw?.trim(),
      );
    }
    if (RegExp(r'^(?:trace|tr\.?|negligible|nil)$', caseSensitive: false).hasMatch(raw)) {
      return ParsedLabelQuantity(
        raw: raw,
        qualifier: LabelValueQualifier.trace,
        value: null,
        minValue: null,
        maxValue: null,
        unit: fallbackUnit,
        unitRaw: fallbackUnitRaw?.trim(),
        caveat: 'Printed as trace/negligible; not treated as 0.',
      );
    }

    var working = raw;
    var isApprox = false;
    final approxRe = RegExp(r'^(?:~|≈|about|approx\.?|ca\.?)\s*', caseSensitive: false);
    if (approxRe.hasMatch(working)) {
      isApprox = true;
      working = working.replaceFirst(approxRe, '').trim();
    }

    final rangeMatch = RegExp(r'^(\d[\d\s.,]*)\s*[-–—~]\s*(\d[\d\s.,]*)\s*([a-zA-Zµμ%]+)?$').firstMatch(working);
    if (rangeMatch != null) {
      final a = _parseNumberToken(rangeMatch.group(1)!);
      final b = _parseNumberToken(rangeMatch.group(2)!);
      final unitStr = rangeMatch.group(3)?.trim() ?? fallbackUnitRaw?.trim();
      final unit = normalizeUnit(unitStr) ?? fallbackUnit;
      if (a.value != null && b.value != null) {
        return ParsedLabelQuantity(
          raw: raw,
          qualifier: LabelValueQualifier.range,
          value: null,
          minValue: math.min(a.value!, b.value!),
          maxValue: math.max(a.value!, b.value!),
          unit: unit,
          unitRaw: unitStr,
          ambiguousNumber: a.ambiguous || b.ambiguous,
          caveat: 'Printed as a range; exact point value not assumed.',
        );
      }
    }

    var qualifier = isApprox ? LabelValueQualifier.approximate : LabelValueQualifier.exact;
    if (RegExp(r'^<=|^≤').hasMatch(working)) {
      qualifier = LabelValueQualifier.lessEqual;
      working = working.replaceFirst(RegExp(r'^(?:<=|≤)\s*'), '').trim();
    } else if (RegExp(r'^<|^less\s+than', caseSensitive: false).hasMatch(working)) {
      qualifier = LabelValueQualifier.lessThan;
      working = working.replaceFirst(RegExp(r'^(?:<|less\s+than)\s*', caseSensitive: false), '').trim();
    } else if (RegExp(r'^>=|^≥|^>|^more\s+than', caseSensitive: false).hasMatch(working)) {
      qualifier = LabelValueQualifier.greaterThan;
      working = working.replaceFirst(RegExp(r'^(?:>=|≥|>|more\s+than)\s*', caseSensitive: false), '').trim();
    }

    final singleMatch = RegExp(r'^(\d[\d\s.,]*)\s*([a-zA-Zµμ%]+)?$').firstMatch(working);
    if (singleMatch == null) {
      return ParsedLabelQuantity(
        raw: raw,
        qualifier: LabelValueQualifier.unknown,
        value: null,
        minValue: null,
        maxValue: null,
        unit: fallbackUnit,
        unitRaw: fallbackUnitRaw?.trim(),
        ambiguousNumber: true,
        caveat: 'Unparsed notation preserved verbatim.',
      );
    }

    final numToken = _parseNumberToken(singleMatch.group(1)!);
    final unitStr = singleMatch.group(2)?.trim() ?? fallbackUnitRaw?.trim();
    final unit = normalizeUnit(unitStr) ?? fallbackUnit;
    if (numToken.value == null) {
      return ParsedLabelQuantity(
        raw: raw,
        qualifier: LabelValueQualifier.unknown,
        value: null,
        minValue: null,
        maxValue: null,
        unit: unit,
        unitRaw: unitStr,
        ambiguousNumber: true,
      );
    }

    return ParsedLabelQuantity(
      raw: raw,
      qualifier: qualifier,
      value: numToken.value,
      minValue: null,
      maxValue: null,
      unit: unit,
      unitRaw: unitStr,
      ambiguousNumber: numToken.ambiguous,
      caveat: numToken.value == 0 && qualifier == LabelValueQualifier.exact
          ? 'Explicitly declared 0 on label (subject to rounding).'
          : null,
    );
  }

  /// Parses prefixed pack/serving phrases (e.g. "Net quantity 200 g", "Servings per pack 5")
  /// while preserving exact raw label text.
  static ParsedLabelQuantity parsePackOrServingQuantity(String? rawInput, {String? fallbackUnitRaw}) {
    final direct = parseCellQuantity(rawInput, fallbackUnitRaw: fallbackUnitRaw);
    if (direct.qualifier != LabelValueQualifier.unknown || rawInput == null) return direct;
    final trimmed = rawInput.trim();
    final stripped = trimmed
        .replaceFirst(
          RegExp(
            r'^(?:net\s*(?:qty|quantity|weight|wt\.?|vol(?:ume)?|contents?)|servings?\s*(?:per\s*(?:pack(?:age)?|container|box|bottle|bag))?|serving\s*size|portion\s*size|drained\s*(?:wt\.?|weight)|pack(?:age)?\s*size)\s*[:=-]?\s*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceFirst(RegExp(r'\s*(?:servings?|portions?|packs?)\s*$', caseSensitive: false), '')
        .trim();
    if (stripped.isEmpty || stripped == trimmed) return direct;
    final reparsed = parseCellQuantity(stripped, fallbackUnitRaw: fallbackUnitRaw);
    if (reparsed.qualifier == LabelValueQualifier.unknown) return direct;
    return ParsedLabelQuantity(
      raw: trimmed,
      qualifier: reparsed.qualifier,
      value: reparsed.value,
      minValue: reparsed.minValue,
      maxValue: reparsed.maxValue,
      unit: reparsed.unit,
      unitRaw: reparsed.unitRaw,
      ambiguousNumber: reparsed.ambiguousNumber,
      caveat: reparsed.caveat,
    );
  }

  static LabelScaleResult scaleQuantity(
    ParsedLabelQuantity parsed,
    double sourceBasisAmount,
    double targetBasisAmount, {
    LabelPrepState sourcePrepState = LabelPrepState.unknown,
    LabelPrepState targetPrepState = LabelPrepState.unknown,
    String? sourceUnit,
    String? targetUnit,
    double? densityGPerMl,
    bool approximateFactor = false,
  }) {
    if (sourcePrepState != LabelPrepState.unknown &&
        targetPrepState != LabelPrepState.unknown &&
        sourcePrepState != targetPrepState) {
      return LabelScaleResult(
        allowed: false,
        reason: 'Cannot mix as_sold and as_prepared states.',
        qualifier: LabelValueQualifier.unknown,
        unit: parsed.unit,
      );
    }
    if (!sourceBasisAmount.isFinite || !targetBasisAmount.isFinite || sourceBasisAmount <= 0 || targetBasisAmount < 0) {
      return LabelScaleResult(
        allowed: false,
        reason: 'Invalid basis quantity.',
        qualifier: LabelValueQualifier.unknown,
        unit: parsed.unit,
      );
    }

    var effectiveSource = sourceBasisAmount;
    var effectiveTarget = targetBasisAmount;
    final sUnit = sourceUnit;
    final tUnit = targetUnit ?? sUnit;
    if (sUnit != null && tUnit != null && sUnit != tUnit) {
      if (isMassUnit(sUnit) && isMassUnit(tUnit)) {
        effectiveSource = massToGrams(sourceBasisAmount, sUnit);
        effectiveTarget = massToGrams(targetBasisAmount, tUnit);
      } else if (isVolumeUnit(sUnit) && isVolumeUnit(tUnit)) {
        effectiveSource = volumeToMl(sourceBasisAmount, sUnit);
        effectiveTarget = volumeToMl(targetBasisAmount, tUnit);
      } else if (densityGPerMl != null && densityGPerMl > 0) {
        if (isMassUnit(sUnit) && isVolumeUnit(tUnit)) {
          effectiveSource = massToGrams(sourceBasisAmount, sUnit);
          effectiveTarget = volumeToMl(targetBasisAmount, tUnit) * densityGPerMl;
        } else if (isVolumeUnit(sUnit) && isMassUnit(tUnit)) {
          effectiveSource = volumeToMl(sourceBasisAmount, sUnit) * densityGPerMl;
          effectiveTarget = massToGrams(targetBasisAmount, tUnit);
        } else {
          return LabelScaleResult(allowed: false, reason: 'Incompatible units.', qualifier: LabelValueQualifier.unknown, unit: parsed.unit);
        }
      } else {
        return LabelScaleResult(
          allowed: false,
          reason: 'Mass and volume cannot be converted without verified density.',
          qualifier: LabelValueQualifier.unknown,
          unit: parsed.unit,
        );
      }
    }

    if (parsed.qualifier == LabelValueQualifier.unknown || parsed.qualifier == LabelValueQualifier.trace) {
      return LabelScaleResult(
        allowed: parsed.qualifier == LabelValueQualifier.trace,
        reason: parsed.qualifier == LabelValueQualifier.trace ? 'Trace value has no numeric point.' : 'Missing value.',
        qualifier: parsed.qualifier,
        unit: parsed.unit,
        formatted: parsed.qualifier == LabelValueQualifier.trace ? 'Trace' : null,
      );
    }

    final ratio = effectiveTarget / effectiveSource;
    final outQualifier = approximateFactor && parsed.qualifier == LabelValueQualifier.exact
        ? LabelValueQualifier.approximate
        : parsed.qualifier;
    final prefix = switch (outQualifier) {
      LabelValueQualifier.lessThan => '<',
      LabelValueQualifier.lessEqual => '<=',
      LabelValueQualifier.greaterThan => '>',
      LabelValueQualifier.approximate => '~',
      _ => '',
    };
    final unitSuffix = (parsed.unitRaw ?? parsed.unit) != null ? ' ${parsed.unitRaw ?? parsed.unit}' : '';

    if (parsed.qualifier == LabelValueQualifier.range && parsed.minValue != null && parsed.maxValue != null) {
      final minV = roundClean(parsed.minValue! * ratio, 4);
      final maxV = roundClean(parsed.maxValue! * ratio, 4);
      return LabelScaleResult(
        allowed: true,
        qualifier: outQualifier,
        minValue: minV,
        maxValue: maxV,
        unit: parsed.unit,
        formatted: '${formatCleanNumber(minV)}–${formatCleanNumber(maxV)}$unitSuffix',
        derived: true,
      );
    }

    if (parsed.value == null) {
      return LabelScaleResult(allowed: false, qualifier: LabelValueQualifier.unknown, unit: parsed.unit);
    }
    final scaled = roundClean(parsed.value! * ratio, 4);
    return LabelScaleResult(
      allowed: true,
      qualifier: outQualifier,
      value: scaled,
      unit: parsed.unit,
      formatted: '$prefix${formatCleanNumber(scaled)}$unitSuffix',
      derived: (ratio - 1).abs() > 1e-9,
    );
  }

  static List<String> splitBalancedList(String raw) {
    final out = <String>[];
    final stack = <String>[];
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final ch = raw[i];
      if (ch == '(' || ch == '[' || ch == '{') {
        stack.add(ch);
        buf.write(ch);
        continue;
      }
      if (ch == ')' || ch == ']' || ch == '}') {
        final expected = ch == ')' ? '(' : (ch == ']' ? '[' : '{');
        if (stack.isNotEmpty && stack.last == expected) {
          stack.removeLast();
        } else {
          final idx = stack.lastIndexOf(expected);
          if (idx >= 0) stack.removeRange(idx, stack.length);
        }
        buf.write(ch);
        continue;
      }
      final prev = i > 0 ? raw[i - 1] : '';
      final next = i + 1 < raw.length ? raw[i + 1] : '';
      final isDecimalComma = ch == ',' && RegExp(r'\d').hasMatch(prev) && RegExp(r'\d').hasMatch(next);
      if ((ch == ',' || ch == ';') && !isDecimalComma && stack.isEmpty) {
        final cleaned = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
        if (cleaned.isNotEmpty) out.add(cleaned);
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    final tail = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (tail.isNotEmpty) out.add(tail);
    return out;
  }

  static ({LabelIngredientPercent? percent, String cleanedName}) extractPercentFromSegment(String text) {
    final parenPctRe = RegExp(
      r'\(\s*([~≈<>≤≥]*\s*\d+(?:[.,]\d+)?(?:\s*[-–]\s*\d+(?:[.,]\d+)?)?\s*%(?:\s*(?:of\s+(?:the\s+)?product|of\s+compound|w/w|v/v))?(?:\s*[\^*†‡]+)?)\s*\)',
      caseSensitive: false,
    );
    final trailingPctRe = RegExp(
      r'\s+([~≈<>≤≥]*\s*\d+(?:[.,]\d+)?(?:\s*[-–]\s*\d+(?:[.,]\d+)?)?\s*%(?:\s*(?:of\s+(?:the\s+)?product|of\s+compound|w/w|v/v))?(?:\s*[\^*†‡]+)?)\s*$',
      caseSensitive: false,
    );
    Match? match = parenPctRe.firstMatch(text);
    String? matchedRaw;
    var stripped = text;
    if (match != null) {
      matchedRaw = match.group(1)!.trim();
      stripped = (text.substring(0, match.start) + text.substring(match.end)).replaceAll(RegExp(r'\s+'), ' ').trim();
    } else {
      match = trailingPctRe.firstMatch(text);
      if (match != null) {
        matchedRaw = match.group(1)!.trim();
        stripped = text.substring(0, match.start).replaceAll(RegExp(r'\s+'), ' ').trim();
      }
    }
    if (matchedRaw == null) return (percent: null, cleanedName: text.trim());

    final markerMatch = RegExp(r'([\^*†‡]+)\s*$').firstMatch(matchedRaw);
    final footnoteMarker = markerMatch?.group(1);
    final basis = RegExp(r'of\s+(?:the\s+)?product', caseSensitive: false).hasMatch(matchedRaw)
        ? 'product'
        : RegExp(r'of\s+compound', caseSensitive: false).hasMatch(matchedRaw)
            ? 'compound'
            : 'unknown';

    var body = matchedRaw
        .replaceFirst(RegExp(r'([\^*†‡]+)\s*$'), '')
        .replaceAll(RegExp(r'of\s+(?:the\s+)?product|of\s+compound|w/w|v/v', caseSensitive: false), '')
        .replaceAll('%', '')
        .trim();

    var qualifier = LabelValueQualifier.exact;
    if (RegExp(r'^[~≈]').hasMatch(body)) {
      qualifier = LabelValueQualifier.approximate;
      body = body.substring(1).trim();
    } else if (RegExp(r'^(?:<=|≤)').hasMatch(body)) {
      qualifier = LabelValueQualifier.lessEqual;
      body = body.replaceFirst(RegExp(r'^(?:<=|≤)\s*'), '');
    } else if (body.startsWith('<')) {
      qualifier = LabelValueQualifier.lessThan;
      body = body.substring(1).trim();
    } else if (RegExp(r'^(?:>=|≥|>)').hasMatch(body)) {
      qualifier = LabelValueQualifier.greaterThan;
      body = body.replaceFirst(RegExp(r'^(?:>=|≥|>)\s*'), '');
    }

    final rangeMatch = RegExp(r'^(\d+(?:[.,]\d+)?)\s*[-–]\s*(\d+(?:[.,]\d+)?)$').firstMatch(body);
    if (rangeMatch != null) {
      return (
        percent: LabelIngredientPercent(
          raw: matchedRaw,
          value: null,
          minValue: double.tryParse(rangeMatch.group(1)!.replaceAll(',', '.')),
          maxValue: double.tryParse(rangeMatch.group(2)!.replaceAll(',', '.')),
          qualifier: LabelValueQualifier.range,
          basis: basis,
          footnoteMarker: footnoteMarker,
        ),
        cleanedName: stripped.isEmpty ? text.trim() : stripped,
      );
    }

    final numVal = double.tryParse(body.replaceAll(',', '.'));
    return (
      percent: LabelIngredientPercent(
        raw: matchedRaw,
        value: numVal,
        qualifier: numVal != null ? qualifier : LabelValueQualifier.unknown,
        basis: basis,
        footnoteMarker: footnoteMarker,
      ),
      cleanedName: stripped.isEmpty ? text.trim() : stripped,
    );
  }

  static LabelIngredientTree buildIngredientTree({
    String? ingredientsRaw,
    List<String> ingredientsList = const [],
    String? basisHint,
    String? basisText,
    List<String> footnotes = const [],
  }) {
    final rawJoined = (ingredientsRaw != null && ingredientsRaw.trim().isNotEmpty)
        ? ingredientsRaw.trim()
        : (ingredientsList.isNotEmpty ? ingredientsList.join(', ') : null);
    if (rawJoined == null) {
      return const LabelIngredientTree(
        basis: 'unknown',
        basisVerified: false,
        footnotesResolved: false,
        hasUnresolvedMarkers: false,
        nodes: [],
        donutEligible: false,
        donutIneligibleReason: 'No ingredient list was extracted.',
      );
    }

    // A declaration or a marketing threshold is never a mass share. Keep
    // the unmodified source available via the raw-text toggle.
    final boundary = RegExp(
      r'\b(?:may\s+(?:also\s+)?contain|allergen(?:s| information)?\s*:|contains\s*:|(?:mfg\.?|manufactured|marketed|packed)\s+by|manufacturer address|registered office|world trade cent(?:re|er)|\w+ content (?:above|below|at least|more than|less than))(?=\s|$|[.,:])',
      caseSensitive: false,
    ).firstMatch(rawJoined);
    final safe = rawJoined.substring(0, boundary?.start)
        .replaceFirst(RegExp(r'^\s*ingredients?\s*:\s*', caseSensitive: false), '');
    final combined = '${basisText ?? ''} $safe ${footnotes.join(' ')}'.toLowerCase();
    final explicitProduct = boundary == null && (basisHint == 'product' ||
        RegExp(r'\b(?:final\s+product\s+mass|by\s+(?:final\s+)?product\s+weight)\b')
            .hasMatch(combined));
    final basis = explicitProduct ? 'product' : 'unknown';

    var malformedGroup = false;
    final cleaned = safe
        .replaceFirst(RegExp(r'\.\s*percentages?\s+are\s+by\s+[^.]+\.?$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'\.\s*$'), '')
        .trim();

    List<LabelIngredientNode> buildNodes(List<String> segments, String prefix, String defaultBasis) {
      final out = <LabelIngredientNode>[];
      for (var i = 0; i < segments.length; i++) {
        final seg = segments[i];
        final id = '$prefix${i + 1}';
        var head = seg;
        String? childBlock;
        final stack = <String>[];
        const pairs = {'(': ')', '[': ']', '{': '}'};
        var start = 0;
        var malformed = false;
        for (var j = 0; j < seg.length; j++) {
          final ch = seg[j];
          if (pairs.containsKey(ch)) {
            if (stack.isEmpty) start = j;
            stack.add(pairs[ch]!);
          } else if (pairs.containsValue(ch)) {
            if (stack.isEmpty || stack.removeLast() != ch) {
              malformed = true;
              break;
            }
            if (stack.isEmpty) {
              final inner = seg.substring(start + 1, j).trim();
              if (seg[start] == '{' || splitBalancedList(inner).length > 1 ||
                  (inner.contains('%') && RegExp(r'[a-z]', caseSensitive: false).hasMatch(inner) &&
                      !RegExp(r'^[\d~<>≈≤≥]').hasMatch(inner))) {
                if (childBlock != null) malformed = true;
                childBlock = inner;
                head = (seg.substring(0, start) + seg.substring(j + 1)).trim();
              }
            }
          }
        }
        if (malformed || stack.isNotEmpty || prefix.length > 60) {
          malformedGroup = true;
          continue;
        }
        if (RegExp(r'\b(?:above|below|at least|up to|more than|less than)\s*\d', caseSensitive: false).hasMatch(head)) continue;
        final parsed = extractPercentFromSegment(head);
        final nodeBasis = (parsed.percent?.basis != null && parsed.percent!.basis != 'unknown')
            ? parsed.percent!.basis
            : defaultBasis;
        final children = childBlock != null && childBlock.isNotEmpty
            ? buildNodes(splitBalancedList(childBlock), '$id.', parsed.percent?.basis == 'product' ? 'product' : 'unknown')
            : const <LabelIngredientNode>[];
        final cats = _classifyIngredient(parsed.cleanedName, seg);
        final additiveMatches = FoodScanService.inspectAdditives([seg]);
        final codes = [
          for (final e in additiveMatches.matchedEntries)
            if (e.code.isNotEmpty) e.code else e.name,
          ...additiveMatches.unrecognizedCodes,
        ];
        out.add(
          LabelIngredientNode(
            id: id,
            order: i + 1,
            rawText: seg,
            name: parsed.cleanedName,
            percent: parsed.percent,
            basis: nodeBasis,
            children: children,
            additiveCodes: codes,
            categories: cats,
          ),
        );
      }
      return out;
    }

    final nodes = buildNodes(splitBalancedList(cleaned), 'i', basis == 'product' ? 'product' : 'unknown');
    final hasUnresolved = nodes.any(
          (n) =>
              n.percent?.footnoteMarker != null || n.children.any((c) => c.percent?.footnoteMarker != null),
        ) &&
        footnotes.isEmpty;
    final footnotesResolved = !hasUnresolved;
    final basisVerified = basis == 'product' && footnotesResolved;

    var sum = 0.0;
    var hasQuantified = false;
    var hasNonPoint = false;
    for (final n in nodes) {
      final p = n.percent;
      if (p == null) continue;
      hasQuantified = true;
      if (n.basis != 'product' || p.qualifier != LabelValueQualifier.exact || p.value == null ||
          !p.value!.isFinite || p.value! > 100 || (p.footnoteMarker != null && !footnotesResolved)) {
        hasNonPoint = true;
      } else {
        sum += p.value!;
      }
    }
    final roundedSum = hasQuantified ? (sum * 100).round() / 100.0 : null;
    var donutEligible = false;
    String? reason;
    double? residual;
    if (!hasQuantified) {
      reason = 'No declared ingredient percentages were found on the label.';
    } else if (malformedGroup) {
      reason = 'A compound ingredient was incomplete.';
    } else if (hasUnresolved) {
      reason = 'Composition basis has unresolved footnote markers (e.g. ^).';
    } else if (basis != 'product') {
      reason = 'Ingredient percentage basis is not verified against whole final product mass.';
    } else if (hasNonPoint) {
      reason = 'Some ingredient percentages use ranges or qualifiers rather than exact values.';
    } else if (roundedSum != null && roundedSum > 100) {
      reason = 'Declared percentages sum to $roundedSum%, exceeding 100%.';
    } else if (roundedSum != null) {
      donutEligible = true;
      residual = math.max(0.0, ((100.0 - roundedSum) * 100).round() / 100.0);
    }

    final catCounts = <String, int>{};
    for (final n in nodes) {
      final primary = n.categories.isNotEmpty ? n.categories.first : 'Other';
      catCounts[primary] = (catCounts[primary] ?? 0) + 1;
    }

    return LabelIngredientTree(
      rawText: rawJoined,
      basis: basis,
      basisVerified: basisVerified,
      footnotesResolved: footnotesResolved,
      hasUnresolvedMarkers: hasUnresolved,
      nodes: nodes,
      declaredTopLevelSum: roundedSum,
      unspecifiedResidual: residual,
      donutEligible: donutEligible,
      donutIneligibleReason: reason,
      categoryCounts: catCounts,
    );
  }

  static List<String> _classifyIngredient(String name, String raw) {
    final lower = name.toLowerCase();
    final cats = <String>[];
    if (RegExp(r'\b(?:oat|oats|wheat|rice|barley|corn|maize|rye|millet|quinoa|flour|bran|semolina|maida)\b').hasMatch(lower)) {
      cats.add('Grains & Cereals');
    }
    if (RegExp(r'\b(?:sugar|glucose|dextrose|fructose|sucrose|honey|syrup|molasses|maltodextrin|jaggery)\b').hasMatch(lower)) {
      cats.add('Sugars & Sweeteners');
    }
    if (RegExp(r'\b(?:almond|almonds|cashew|walnut|hazelnut|pistachio|peanut|cranberry|raisin|date|fruit|berry|nut|seed|sesame|flax|chia|coconut)\b').hasMatch(lower)) {
      cats.add('Fruits, Nuts & Seeds');
    }
    if (RegExp(r'\b(?:oil|fat|butter|ghee|margarine|palmolein|lecithin|shortening)\b').hasMatch(lower)) {
      cats.add('Fats & Oils');
    }
    if (RegExp(r'\b(?:milk|whey|casein|cream|yogurt|cheese|soy|soya|egg|gluten)\b').hasMatch(lower)) {
      cats.add('Dairy, Soy & Egg');
    }
    if (RegExp(r'\b(?:salt|iodized salt|sodium|vitamin|mineral|calcium|iron|zinc)\b').hasMatch(lower)) {
      cats.add('Salt & Fortificants');
    }
    final additiveCheck = FoodScanService.inspectAdditives([raw]);
    if (additiveCheck.hasAny ||
        RegExp(r'\b(?:emulsifier|stabilizer|stabiliser|preservative|antioxidant|raising agent|acidity regulator|thickener|flavour|flavouring|flavor|colour|color)\b').hasMatch(lower)) {
      cats.add('Additives & Flavourings');
    }
    if (cats.isEmpty) cats.add('Other');
    return cats;
  }

  static LabelColumnBasis parseBasis(String? raw) => switch (raw) {
    'per100g' => LabelColumnBasis.per100g,
    'per100mL' => LabelColumnBasis.per100mL,
    'serving' => LabelColumnBasis.serving,
    'pack' => LabelColumnBasis.pack,
    'unit' => LabelColumnBasis.unit,
    'other' => LabelColumnBasis.other,
    _ => LabelColumnBasis.unknown,
  };

  static LabelPrepState parsePrepState(String? raw) => switch (raw) {
    'as_sold' => LabelPrepState.asSold,
    'as_prepared' => LabelPrepState.asPrepared,
    _ => LabelPrepState.unknown,
  };

  static LabelColumnKind parseColumnKind(String? raw) =>
      raw == 'reference_percent' ? LabelColumnKind.referencePercent : LabelColumnKind.amount;

  static String? canonicalNutrientId(String rawName) {
    final trimmed = rawName.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    if (RegExp(r'^(?:energy|calories?|kcal|kj|energy value)$').hasMatch(trimmed)) return 'energy';
    if (RegExp(r'^(?:proteins?|total protein)$').hasMatch(trimmed)) return 'protein';
    if (RegExp(r'^(?:total\s+)?carbohydrates?(?:\s*\(.*\))?$').hasMatch(trimmed)) return 'carbohydrates';
    if (RegExp(r'^(?:total\s+)?sugars?$').hasMatch(trimmed)) return 'total_sugar';
    if (RegExp(r'^added\s+sugars?$').hasMatch(trimmed)) return 'added_sugar';
    if (RegExp(r'^(?:dietary\s+)?fibr(?:e|er)s?(?:\s*\(.*\))?$').hasMatch(trimmed)) return 'dietary_fiber';
    if (RegExp(r'^(?:total\s+)?fat$').hasMatch(trimmed)) return 'total_fat';
    if (RegExp(r'^saturated\s+fat(?:ty\s+acids)?$').hasMatch(trimmed)) return 'saturated_fat';
    if (RegExp(r'^trans\s+fat(?:ty\s+acids)?$').hasMatch(trimmed)) return 'trans_fat';
    if (RegExp(r'^sodium$').hasMatch(trimmed)) return 'sodium';
    if (RegExp(r'^salt(?:\s+equivalent)?$').hasMatch(trimmed)) return 'salt';
    return null;
  }
}

class ParsedLabelDetails {
  const ParsedLabelDetails({
    required this.version,
    required this.backfilledFromV1,
    required this.revision,
    required this.coverage,
    required this.sourcePanels,
    required this.servingDefinitions,
    required this.nutritionTables,
    required this.ingredientTree,
    required this.conflicts,
    required this.metadata,
    required this.missingNutritionPanel,
    required this.missingIngredients,
  });

  final int version;
  final bool backfilledFromV1;
  final int revision;
  final Map<String, String> coverage;
  final List<LabelSourcePanel> sourcePanels;
  final List<LabelServingDef> servingDefinitions;
  final List<LabelNutritionTableV2> nutritionTables;
  final LabelIngredientTree ingredientTree;
  final List<LabelConflictItem> conflicts;
  final LabelMetadataV2 metadata;
  final bool missingNutritionPanel;
  final bool missingIngredients;

  factory ParsedLabelDetails.fromResult(FoodScanResult result) {
    final details = result.labelDetails;
    if (details != null && details['version'] == 2) {
      return _fromV2Map(result, details);
    }
    return _backfillFromV1(result);
  }

  static ParsedLabelDetails _fromV2Map(FoodScanResult result, Map<String, dynamic> details) {
    final covRaw = details['coverage'];
    final coverage = <String, String>{};
    if (covRaw is Map) {
      covRaw.forEach((k, v) {
        if (k is String && v != null) coverage[k] = v.toString();
      });
    }

    final panels = <LabelSourcePanel>[];
    if (details['sourcePanels'] is List) {
      for (final p in details['sourcePanels'] as List) {
        if (p is! Map) continue;
        final pCov = <String, String>{};
        if (p['coverage'] is Map) {
          (p['coverage'] as Map).forEach((k, v) {
            if (k is String && v != null) pCov[k] = v.toString();
          });
        }
        panels.add(
          LabelSourcePanel(
            panelId: p['panelId']?.toString() ?? 'panel_1',
            panelType: p['panelType']?.toString() ?? 'primary',
            revision: (p['revision'] as num?)?.toInt() ?? 1,
            imageStorage: p['imageStorage']?.toString() ?? 'local_only',
            coverage: pCov,
            capturedAt: p['capturedAt']?.toString(),
          ),
        );
      }
    }

    final servings = <LabelServingDef>[];
    if (details['servingDefinitions'] is List) {
      for (final s in details['servingDefinitions'] as List) {
        if (s is! Map) continue;
        final metricRaw = s['metricRaw']?.toString();
        final countRaw = s['countRaw']?.toString();
        final spcRaw = s['servingsPerContainerRaw']?.toString();
        servings.add(
          LabelServingDef(
            id: s['id']?.toString() ?? 's1',
            raw: s['raw']?.toString() ?? '',
            householdMeasureRaw: s['householdMeasureRaw']?.toString(),
            metricQuantity: metricRaw != null && metricRaw.isNotEmpty
                ? LabelIntelligenceEngine.parsePackOrServingQuantity(metricRaw)
                : null,
            countQuantity: countRaw != null && countRaw.isNotEmpty
                ? LabelIntelligenceEngine.parsePackOrServingQuantity(countRaw)
                : null,
            servingsPerContainer: spcRaw != null && spcRaw.isNotEmpty
                ? LabelIntelligenceEngine.parsePackOrServingQuantity(spcRaw)
                : null,
            prepState: LabelIntelligenceEngine.parsePrepState(s['prepState']?.toString()),
          ),
        );
      }
    }

    final tables = <LabelNutritionTableV2>[];
    if (details['nutritionTables'] is List) {
      for (final t in details['nutritionTables'] as List) {
        if (t is! Map) continue;
        final cols = <LabelNutritionColumn>[];
        if (t['columns'] is List) {
          for (final c in t['columns'] as List) {
            if (c is! Map) continue;
            cols.add(
              LabelNutritionColumn(
                id: c['id']?.toString() ?? 'c1',
                rawHeader: c['rawHeader']?.toString() ?? '',
                basis: LabelIntelligenceEngine.parseBasis(c['basis']?.toString()),
                basisQuantityRaw: c['basisQuantityRaw']?.toString(),
                basisUnitRaw: c['basisUnitRaw']?.toString(),
                servingId: c['servingId']?.toString(),
                kind: LabelIntelligenceEngine.parseColumnKind(c['kind']?.toString()),
                reference: c['reference']?.toString(),
              ),
            );
          }
        }
        final rows = <LabelNutritionRowV2>[];
        if (t['rows'] is List) {
          for (final r in t['rows'] as List) {
            if (r is! Map) continue;
            final unitRaw = r['unitRaw']?.toString();
            final rawCells = r['cells'] is Map ? r['cells'] as Map : const {};
            final parsedCells = <String, ParsedLabelQuantity>{};
            for (final col in cols) {
              final rawCell = rawCells[col.id]?.toString();
              parsedCells[col.id] = LabelIntelligenceEngine.parseCellQuantity(
                rawCell,
                fallbackUnitRaw: col.kind == LabelColumnKind.referencePercent ? '%' : unitRaw,
              );
            }
            final rowName = r['name']?.toString() ?? '';
            rows.add(
              LabelNutritionRowV2(
                id: r['id']?.toString() ?? '',
                name: rowName,
                canonicalId: LabelIntelligenceEngine.canonicalNutrientId(rowName),
                parentRowId: r['parentRowId']?.toString(),
                unitRaw: unitRaw,
                cells: parsedCells,
              ),
            );
          }
        }
        final filteredCols = cols.where((col) {
          final isLabelHeader =
              col.basis == LabelColumnBasis.other &&
              col.kind == LabelColumnKind.amount &&
              RegExp(r'^(?:nutrients?|nutrition(?:\s+facts|\s+information)?|components?|items?)$', caseSensitive: false)
                  .hasMatch(col.rawHeader.trim());
          if (!isLabelHeader) return true;
          return rows.any((row) {
            final c = row.cells[col.id];
            return c != null && c.qualifier != LabelValueQualifier.unknown;
          });
        }).toList();
        final finalCols = filteredCols.isNotEmpty ? filteredCols : cols;
        tables.add(
          LabelNutritionTableV2(
            id: t['id']?.toString() ?? 't1',
            panelId: t['panelId']?.toString(),
            rawHeader: t['rawHeader']?.toString(),
            state: LabelIntelligenceEngine.parsePrepState(t['state']?.toString()),
            columns: finalCols,
            rows: rows,
            footnotes: (t['footnotes'] as List?)?.map((e) => e.toString()).toList() ?? const [],
          ),
        );
      }
    }

    // Recompute or hydrate ingredient tree deterministically using local Dart parser for exact fidelity
    final treeJson = details['ingredientTree'];
    final basisHint = treeJson is Map ? treeJson['basis']?.toString() : null;
    final footnotesResolvedHint = treeJson is Map && treeJson['footnotesResolved'] == true;
    final basisVerifiedHint = treeJson is Map && treeJson['basisVerified'] == true;
    final tree = LabelIntelligenceEngine.buildIngredientTree(
      ingredientsRaw: details['ingredientTreeFromObservedList'] == true
          ? null : details['ingredientsRaw']?.toString(),
      ingredientsList: result.ingredients,
      basisHint: basisVerifiedHint ? basisHint : null,
      basisText: basisVerifiedHint ? 'by final product mass' : null,
      footnotes: footnotesResolvedHint ? const ['resolved'] : const [],
    );

    final conflicts = <LabelConflictItem>[];
    final norm = details['nutritionNormalized'];
    if (norm is Map && norm['conflicts'] is List) {
      for (final c in norm['conflicts'] as List) {
        if (c is! Map) continue;
        conflicts.add(
          LabelConflictItem(
            id: c['id']?.toString() ?? '',
            kind: c['kind']?.toString() ?? 'conflict',
            message: c['message']?.toString() ?? '',
            printedValues: (c['printedValues'] as List?)?.map((e) => e.toString()).toList() ?? const [],
          ),
        );
      }
    }

    final metaNorm = details['metadataNormalized'] is Map ? details['metadataNormalized'] as Map : const {};
    final pack = details['pack'] is Map ? details['pack'] as Map : const {};
    final identity = details['identity'] is Map ? details['identity'] as Map : const {};
    final metadata = LabelMetadataV2(
      storage: metaNorm['storage']?.toString(),
      dateRaw: metaNorm['dateRaw']?.toString(),
      parsedIsoDate: metaNorm['parsedIsoDate']?.toString(),
      batch: metaNorm['batch']?.toString(),
      license: metaNorm['license']?.toString(),
      manufacturer: metaNorm['manufacturer']?.toString(),
      origin: metaNorm['origin']?.toString(),
      mrp: metaNorm['mrp']?.toString(),
      preparation: metaNorm['preparation']?.toString(),
      claims: (metaNorm['claims'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      barcodeRaw: identity['barcodeRaw']?.toString(),
      netQuantityRaw: pack['netQuantityRaw']?.toString(),
      drainedQuantityRaw: pack['drainedQuantityRaw']?.toString(),
      unitCountRaw: pack['unitCountRaw']?.toString(),
      multipackUnitQuantityRaw: pack['multipackUnitQuantityRaw']?.toString(),
      servingsPerContainerRaw: pack['servingsPerContainerRaw']?.toString(),
    );

    final completeness = details['completeness'] is Map ? details['completeness'] as Map : const {};
    return ParsedLabelDetails(
      version: 2,
      backfilledFromV1: details['backfilledFromV1'] == true,
      revision: (details['revision'] as num?)?.toInt() ?? result.revision,
      coverage: coverage,
      sourcePanels: panels,
      servingDefinitions: servings,
      nutritionTables: tables,
      ingredientTree: tree,
      conflicts: conflicts,
      metadata: metadata,
      missingNutritionPanel: completeness['missingNutritionPanel'] is bool
          ? completeness['missingNutritionPanel'] as bool
          : tables.isEmpty && result.nutrition.isEmpty,
      missingIngredients: completeness['missingIngredients'] is bool
          ? completeness['missingIngredients'] as bool
          : result.ingredients.isEmpty,
    );
  }

  static ParsedLabelDetails _backfillFromV1(FoodScanResult result) {
    final tree = LabelIntelligenceEngine.buildIngredientTree(ingredientsList: result.ingredients);
    final cols = <LabelNutritionColumn>[];
    final hasPer100g = result.structuredNutrition.any((r) => (r.per100g ?? '').isNotEmpty);
    final hasPer100mL = result.structuredNutrition.any((r) => (r.per100mL ?? '').isNotEmpty);
    final hasPerServing = result.structuredNutrition.any((r) => (r.perServing ?? '').isNotEmpty);
    if (hasPer100g) {
      cols.add(const LabelNutritionColumn(
        id: 'c_100g',
        rawHeader: 'Per 100 g',
        basis: LabelColumnBasis.per100g,
        kind: LabelColumnKind.amount,
      ));
    }
    if (hasPer100mL) {
      cols.add(const LabelNutritionColumn(
        id: 'c_100ml',
        rawHeader: 'Per 100 mL',
        basis: LabelColumnBasis.per100mL,
        kind: LabelColumnKind.amount,
      ));
    }
    if (hasPerServing) {
      cols.add(LabelNutritionColumn(
        id: 'c_serving',
        rawHeader: result.servingSizeLabel != null ? 'Per ${result.servingSizeLabel}' : 'Per serving',
        basis: LabelColumnBasis.serving,
        servingId: result.servingSizeLabel != null ? 's1' : null,
        kind: LabelColumnKind.amount,
      ));
    }

    final rows = <LabelNutritionRowV2>[];
    for (var i = 0; i < result.structuredNutrition.length; i++) {
      final r = result.structuredNutrition[i];
      rows.add(
        LabelNutritionRowV2(
          id: 'r${i + 1}',
          name: r.nutrient,
          canonicalId: LabelIntelligenceEngine.canonicalNutrientId(r.nutrient),
          cells: {
            if (hasPer100g) 'c_100g': LabelIntelligenceEngine.parseCellQuantity(r.per100g),
            if (hasPer100mL) 'c_100ml': LabelIntelligenceEngine.parseCellQuantity(r.per100mL),
            if (hasPerServing) 'c_serving': LabelIntelligenceEngine.parseCellQuantity(r.perServing),
          },
        ),
      );
    }

    final tables = cols.isEmpty
        ? const <LabelNutritionTableV2>[]
        : [
            LabelNutritionTableV2(
              id: 't1',
              rawHeader: result.servingSizeLabel,
              state: LabelPrepState.unknown,
              columns: cols,
              rows: rows,
            ),
          ];

    final servings = result.servingSizeLabel == null
        ? const <LabelServingDef>[]
        : [
            LabelServingDef(
              id: 's1',
              raw: result.servingSizeLabel!,
              metricQuantity: LabelIntelligenceEngine.parseCellQuantity(result.servingSizeLabel),
            ),
          ];

    return ParsedLabelDetails(
      version: 2,
      backfilledFromV1: true,
      revision: result.revision,
      coverage: {
        'ingredients': result.ingredients.isNotEmpty ? 'readable' : 'not_assessed',
        'nutrition': tables.isNotEmpty || result.nutrition.isNotEmpty ? 'readable' : 'not_assessed',
        'allergens': result.allergenEvidenceStatus,
      },
      sourcePanels: [
        LabelSourcePanel(
          panelId: result.scanId,
          panelType: 'primary',
          revision: result.revision,
          imageStorage: result.imagePath != null ? 'local_only' : 'none',
        ),
      ],
      servingDefinitions: servings,
      nutritionTables: tables,
      ingredientTree: tree,
      conflicts: const [],
      metadata: const LabelMetadataV2(),
      missingNutritionPanel: tables.isEmpty && result.nutrition.isEmpty,
      missingIngredients: result.ingredients.isEmpty,
    );
  }
}
