import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../models/food_contracts.dart';
import 'food_account_media.dart';
import 'food_auth_service.dart';
import 'food_http_client.dart';
import 'text_folding.dart';

typedef ScanRequestHandler = Future<Map<String, dynamic>> Function(String imageBase64, String idempotencyKey);
typedef EnrichPanelHandler =
    Future<Map<String, dynamic>> Function(
      String baseScanId,
      String panelType,
      String imageBase64,
      String idempotencyKey,
    );
typedef HistoryRequestHandler =
    Future<Map<String, dynamic>> Function(String method, {String? cursor, String? id});
typedef QuotaRequestHandler = Future<Map<String, dynamic>> Function();

class FoodHistoryChanged implements Exception {
  const FoodHistoryChanged();

  @override
  String toString() => 'History changed. Refresh the list.';
}

class FoodScanFailure implements Exception {
  const FoodScanFailure(
    this.message, {
    required this.terminal,
    this.code,
    this.requestId,
    this.retryDisposition,
  });

  final String message;
  final bool terminal;
  final String? code;
  final String? requestId;
  final String? retryDisposition;

  String get displayMessage =>
      requestId == null || requestId!.isEmpty ? message : '$message (Ref: $requestId)';

  @override
  String toString() => message;
}

class FoodScanSubmission {
  const FoodScanSubmission({
    required this.result,
    required this.ownerUid,
    required this.accountGeneration,
    this.totalScans,
    this.lifetimeScans,
    this.quota,
    this.attemptThrottle,
    this.serverMilestones = const {},
  });

  final FoodScanResult result;
  final String ownerUid;
  final int accountGeneration;
  final int? totalScans;
  final int? lifetimeScans;
  final Map<String, dynamic>? quota;
  final Map<String, dynamic>? attemptThrottle;
  final Map<String, DateTime> serverMilestones;
}

class FoodQuotaStatus {
  const FoodQuotaStatus({required this.customerQuota, this.attemptThrottle});

  final Map<String, dynamic> customerQuota;
  final Map<String, dynamic>? attemptThrottle;
}

/// Normalized additive catalog entry (UI-036).
class AdditiveCatalogEntry {
  const AdditiveCatalogEntry({
    required this.name,
    required this.code,
    required this.category,
    required this.foldedName,
    required this.nameAliases,
    required this.normalizedCodes,
  });

  final String name;
  final String code;
  final String category;
  final String foldedName;
  final List<String> nameAliases;
  final Set<String> normalizedCodes;
}

class AdditiveInspection {
  const AdditiveInspection({required this.matchedEntries, required this.unrecognizedCodes});

  final List<AdditiveCatalogEntry> matchedEntries;
  final List<String> unrecognizedCodes;

  bool get hasAny => matchedEntries.isNotEmpty || unrecognizedCodes.isNotEmpty;
}

/// Extracted catalog helper for normalizing INS / E-number notation (UI-036, R3-012).
class _AdditiveCatalog {
  _AdditiveCatalog._();
  static List<AdditiveCatalogEntry>? _entries;
  static Future<void>? _loading;

  static final _explicitCodeRe = RegExp(
    r'(?<![a-z0-9])(e|ins)[\s\-]*([0-9]{3,4}(?:(?:\s*\([ivx]+\)|[ivx]{1,4}|\s+[ivx]{1,4})|[a-z](?:\s*\([ivx]+\)|\s+[ivx]{1,4}|[ivx]{1,4})?)?)(?![a-z0-9])',
    caseSensitive: false,
  );
  static final _vitaminPrefixRe = RegExp(r'\bvitamin\s*$', caseSensitive: false);

  /// Normalizes "INS 500ii", "E500(ii)", "E 320", "INS-320" -> "500ii" / "320".
  static String normalizeCodeCore(String raw) {
    final cleaned = raw.toLowerCase().replaceAll(RegExp(r'[\s\-\(\)]'), '');
    return cleaned.replaceFirst(RegExp(r'^(?:ins|e)'), '');
  }

  static Set<String> extractNormalizedCodes(String text) {
    final out = <String>{};
    for (final token in extractExplicitDisplayCodes(text)) {
      out.add(token.core);
    }
    return out;
  }

  static List<({String display, String core})> extractExplicitDisplayCodes(String text) {
    final seen = <String>{};
    final out = <({String display, String core})>[];
    // Bare numbers count only inside a printed additive-function group.
    final contextual = RegExp(
      r'\b(?:flavou?r enhancer|thickener|acidity regulator|emulsifier|stabili[sz]er|preservative|antioxidant|raising agent|colour|color)\s*\(\s*(\d{3,4}[a-z]?)\s*\)',
      caseSensitive: false,
    );
    for (final match in contextual.allMatches(text)) {
      final code = match.group(1)!;
      final core = normalizeCodeCore(code);
      if (seen.add(core)) out.add((display: code, core: core));
    }
    for (final m in _explicitCodeRe.allMatches(text)) {
      final prefix = m.group(1)!.toUpperCase();
      if (prefix == 'E' && m.start > 0 && _vitaminPrefixRe.hasMatch(text.substring(0, m.start))) {
        continue;
      }
      final suffix = m.group(2)!.replaceAll(RegExp(r'\s+'), '');
      final core = normalizeCodeCore('$prefix$suffix');
      if (core.isNotEmpty && seen.add(core)) {
        out.add((display: '$prefix $suffix', core: core));
      }
    }
    return out;
  }

  static List<String> _buildNameAliases(String name) {
    final folded = foldText(name).trim();
    final aliases = <String>{};
    if (folded.isNotEmpty) aliases.add(folded);
    final withoutParen = folded
        .replaceAll(RegExp(r'\s*\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (withoutParen.isNotEmpty && withoutParen.contains('/')) {
      final parts = withoutParen.split('/').map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
      final tailWords = parts.isNotEmpty ? parts.last.split(' ') : const <String>[];
      final sharedNoun = tailWords.length > 1 ? tailWords.last : '';
      for (final part in parts) {
        if (part.contains(' ')) {
          aliases.add(part);
        } else if (sharedNoun.isNotEmpty) {
          aliases.add('$part $sharedNoun');
        }
      }
    } else if (withoutParen.isNotEmpty && withoutParen != folded) {
      aliases.add(withoutParen);
    }
    final parenMatch = RegExp(r'\(([^)]+)\)').firstMatch(folded);
    if (parenMatch != null) {
      final inner = parenMatch.group(1)!.trim();
      if (inner.isNotEmpty && inner != 'vitamin c') {
        aliases.add(inner);
      }
    }
    if (folded.contains('sodium hydrogen carbonate')) {
      aliases.add('sodium bicarbonate');
    }
    return aliases.toList();
  }

  static Future<List<AdditiveCatalogEntry>> getCatalog() async {
    await load();
    return List<AdditiveCatalogEntry>.unmodifiable(_entries ?? const []);
  }

  /// Catalog screen search matching folded aliases, INS/E normalized codes, and categories
  /// consistently with scanner additive detection while avoiding false nutrient hits (MF-005).
  static bool matchesSearchQuery(AdditiveCatalogEntry entry, String rawQuery) {
    final q = foldText(rawQuery.trim());
    if (q.isEmpty) return true;
    final foldedCategory = foldText(entry.category);
    if (entry.foldedName.contains(q) || foldedCategory.contains(q)) return true;
    if (entry.nameAliases.any((alias) => alias.contains(q))) return true;
    final compactQuery = q.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (compactQuery.isNotEmpty) {
      if (entry.nameAliases.any(
        (alias) => alias.replaceAll(RegExp(r'[^a-z0-9]'), '').contains(compactQuery),
      )) {
        return true;
      }
    }
    if (!q.startsWith('vitamin')) {
      final codeCore = normalizeCodeCore(q);
      final looksLikeCode =
          RegExp(r'^(?:e|ins)\s*[\-]?\s*[0-9]').hasMatch(q) ||
          RegExp(r'^[0-9]{3,4}[a-z]*$').hasMatch(codeCore);
      if (looksLikeCode && codeCore.isNotEmpty) {
        if (entry.normalizedCodes.any((c) => c == codeCore || c.startsWith(codeCore))) {
          return true;
        }
      }
    }
    return false;
  }

  static Future<void> load() async {
    if (_entries != null) return;
    if (_loading != null) return _loading!;
    final op = _loadInternal();
    _loading = op;
    try {
      await op;
    } finally {
      if (identical(_loading, op)) _loading = null;
    }
  }

  static Future<void> _loadInternal() async {
    final text = await rootBundle.loadString('assets/data/additives.json');
    final raw = jsonDecode(text) as List<dynamic>;
    _entries = raw.map((e) {
      final map = e as Map<String, dynamic>;
      final name = map['name'] as String;
      final code = map['code'] as String? ?? '';
      final category = map['category'] as String? ?? '';
      return AdditiveCatalogEntry(
        name: name,
        code: code,
        category: category,
        foldedName: foldText(name),
        nameAliases: _buildNameAliases(name),
        normalizedCodes: extractNormalizedCodes(code),
      );
    }).toList();
  }

  static bool _containsWholePhrase(String haystack, String needle) {
    if (needle.isEmpty) return false;
    final pattern = RegExp('(^|[^a-z0-9])${RegExp.escape(needle)}(?=[^a-z0-9]|\$)');
    return pattern.hasMatch(haystack);
  }

  /// Inspects ingredients and server additive tags for normalized E/INS codes (UI-036).
  static AdditiveInspection inspect(List<String> ingredients, {List<String> serverAdditives = const []}) {
    final entries = _entries;
    if (entries == null) {
      final fallbackUnknown = <String>[];
      final seenCores = <String>{};
      for (final text in [...ingredients, ...serverAdditives]) {
        for (final token in extractExplicitDisplayCodes(text)) {
          if (seenCores.add(token.core)) fallbackUnknown.add(token.display);
        }
      }
      return AdditiveInspection(matchedEntries: const [], unrecognizedCodes: fallbackUnknown);
    }

    final matched = <AdditiveCatalogEntry>[];
    final seenNames = <String>{};
    final matchedCores = <String>{};
    final explicitTokens = <({String display, String core})>[];
    final seenExplicit = <String>{};

    for (final text in [...ingredients, ...serverAdditives]) {
      final folded = foldText(text);
      for (final token in extractExplicitDisplayCodes(text)) {
        if (seenExplicit.add(token.core)) explicitTokens.add(token);
      }
      final foundCodes = extractNormalizedCodes(text);
      for (final entry in entries) {
        final nameMatch = _buildNameAliases(entry.name).any((alias) => _containsWholePhrase(folded, alias));
        final codeMatch = entry.normalizedCodes.any(foundCodes.contains);
        if (nameMatch || codeMatch) {
          if (seenNames.add(entry.name)) matched.add(entry);
          matchedCores.addAll(entry.normalizedCodes);
        }
      }
    }

    final unrecognized = <String>[
      for (final token in explicitTokens)
        if (!matchedCores.contains(token.core)) token.display,
    ];
    return AdditiveInspection(matchedEntries: matched, unrecognizedCodes: unrecognized);
  }

  /// Matches ingredients against known additives with normalized INS/E codes (UI-036, EI-021).
  static List<String> matchAdditives(List<String> ingredients) {
    final result = inspect(ingredients);
    return [for (final e in result.matchedEntries) e.name, ...result.unrecognizedCodes];
  }
}

class FoodHistoryPage {
  const FoodHistoryPage({
    required this.scans,
    this.nextCursor,
    this.totalScans,
    this.lifetimeScans,
    this.historyEpoch,
  });
  final List<FoodScanResult> scans;
  final String? nextCursor;
  final int? totalScans;
  final int? lifetimeScans;
  final int? historyEpoch;
}

class FoodScanService {
  FoodScanService._();
  static final FoodScanService instance = FoodScanService._();

  /// Inspects extracted ingredients & server tags against normalized E/INS catalog (UI-036).
  static AdditiveInspection inspectAdditives(
    List<String> ingredients, {
    List<String> serverAdditives = const [],
  }) => _AdditiveCatalog.inspect(ingredients, serverAdditives: serverAdditives);

  static Future<List<AdditiveCatalogEntry>> getAdditiveCatalog() => _AdditiveCatalog.getCatalog();

  static bool matchesAdditiveSearchQuery(AdditiveCatalogEntry entry, String query) =>
      _AdditiveCatalog.matchesSearchQuery(entry, query);

  /// Ensures bundled additive catalog is loaded before synchronous inspection.
  static Future<void> ensureAdditiveCatalogLoaded() => _AdditiveCatalog.load();

  ScanRequestHandler? testHandler;
  EnrichPanelHandler? testEnrichHandler;
  HistoryRequestHandler? testHistoryHandler;
  QuotaRequestHandler? testQuotaHandler;
  String? _cachedImagePath;
  int? _cachedImageLength;
  DateTime? _cachedImageModified;
  DateTime? _cachedImageChanged;
  String? _cachedBase64Data;

  static String _generateKey() {
    final rand = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  String newSubmissionKey() => _generateKey();

  static Map<String, String> _flattenNutrition(dynamic nutrition) {
    final nutritionMap = <String, String>{};
    if (nutrition is Map) {
      final serving = nutrition['servingSizeLabel'];
      if (serving is String && serving.isNotEmpty) nutritionMap['Serving size'] = serving;
      final nutrients = nutrition['nutrients'];
      if (nutrients is List) {
        for (final item in nutrients) {
          if (item is! Map || item['nutrient'] is! String) continue;
          for (final basis in ['perServing', 'per100g', 'per100mL']) {
            final value = item[basis];
            if (value is String && value.isNotEmpty) {
              nutritionMap['${item['nutrient']} · ${switch (basis) {
                    'perServing' => 'per serving',
                    'per100g' => 'per 100 g',
                    _ => 'per 100 mL',
                  }}'] =
                  value;
            }
          }
        }
      }
      final rawText = nutrition['rawText'];
      if (nutritionMap.isEmpty && rawText is String && rawText.trim().isNotEmpty) {
        nutritionMap['Nutrition label text'] = rawText.trim();
      }
    }
    return nutritionMap;
  }

  /// Shared decoder for both live scan responses and history items (EI-021, EI-054).
  static FoodScanResult decodeScanResult(
    Map<String, dynamic> data, {
    String? scanIdOverride,
    DateTime? scannedAtOverride,
    String? imagePath,
  }) {
    final scanId = scanIdOverride ?? data['scanId'];
    if (scanId is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) {
      throw const FormatException('The server returned an invalid scan record.');
    }
    final ingredientsList = (data['ingredients'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final rawWarnings = (data['warnings'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final serverAdditives =
        (data['additives'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[];
    final localDerived = _AdditiveCatalog.matchAdditives(ingredientsList);
    final derivedAdditives = <String>{...serverAdditives, ...localDerived}.toList();
    final evidence = data['allergenEvidence'] is Map ? data['allergenEvidence'] as Map : const {};
    final rawNumericRating = data['rating'];
    final ratingValue = rawNumericRating is num ? rawNumericRating.toDouble() : null;
    final rating =
        data['healthRating'] ??
        (ratingValue == null
            ? null
            : '${ratingValue == ratingValue.roundToDouble() ? ratingValue.toInt() : ratingValue.toStringAsFixed(1)}/5');
    final rawNutrition = data['nutrition'];
    final servingSizeLabel = rawNutrition is Map ? rawNutrition['servingSizeLabel']?.toString() : null;
    final structuredRows = <FoodNutritionRow>[];
    if (rawNutrition is Map && rawNutrition['nutrients'] is List) {
      for (final item in rawNutrition['nutrients'] as List) {
        if (item is Map && item['nutrient'] is String && (item['nutrient'] as String).isNotEmpty) {
          structuredRows.add(
            FoodNutritionRow(
              nutrient: item['nutrient'] as String,
              perServing: item['perServing']?.toString(),
              per100g: item['per100g']?.toString(),
              per100mL: item['per100mL']?.toString(),
            ),
          );
        }
      }
    }
    final rawBrand = data['brand']?.toString().trim();
    final isSummary = data['isSummary'] == true;
    final rawLabelDetails = data['labelDetails'] is Map
        ? (Map<String, dynamic>.from(data['labelDetails'] as Map)..remove('localPanelImages'))
        : null;
    final rawLabelSummary = data['labelDetailsSummary'] is Map
        ? Map<String, dynamic>.from(data['labelDetailsSummary'] as Map)
        : null;
    final rev = (data['revision'] as num?)?.toInt() ?? (rawLabelDetails?['revision'] as num?)?.toInt() ?? 1;
    return FoodScanResult(
      scanId: scanId,
      productName: (data['productName'] as String?)?.trim().isNotEmpty == true
          ? (data['productName'] as String).trim()
          : 'Food label',
      brand: (rawBrand == null || rawBrand.isEmpty) ? null : rawBrand,
      ingredients: ingredientsList,
      additives: derivedAdditives,
      warnings: rawWarnings,
      containsStatements:
          (evidence['containsStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      mayContainStatements:
          (evidence['mayContainStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      allergenEvidenceStatus:
          (isSummary ? data['allergenEvidenceStatus'] as String? : null) ??
          evidence['status'] as String? ??
          'not_assessed',
      nutrition: _flattenNutrition(rawNutrition),
      structuredNutrition: structuredRows,
      servingSizeLabel: servingSizeLabel,
      novaGroup: (data['novaGroup'] as num?)?.toInt(),
      healthRating: rating is String ? rating : null,
      ratingValue: ratingValue,
      labelDetails: rawLabelDetails,
      labelDetailsSummary: rawLabelSummary,
      revision: rev,
      isFixture: false,
      isSummary: isSummary,
      summaryIngredientCount: isSummary ? (data['ingredientCount'] as num?)?.toInt() : null,
      summaryWarningCount: isSummary ? (data['warningCount'] as num?)?.toInt() : null,
      summaryHasAdditives: isSummary
          ? (data['hasAdditives'] is bool ? data['hasAdditives'] as bool : null)
          : null,
      scannedAt:
          scannedAtOverride ??
          DateTime.tryParse(data['scannedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      imagePath: imagePath ?? data['imagePath'] as String?,
    );
  }

  static bool _hasMeaningfulEvidence(Map<String, dynamic> result, {required bool isSummary}) {
    final status = result['status'];
    if (status != null && status != 'success') return false;
    final name = (result['productName'] as String?)?.trim() ?? '';
    final nonGenericName =
        name.isNotEmpty && name.toLowerCase() != 'food label' && name.toLowerCase() != 'unknown product';
    final brand = (result['brand'] as String?)?.trim() ?? '';
    if (isSummary) {
      return nonGenericName ||
          brand.isNotEmpty ||
          ((result['ingredientCount'] as num?)?.toInt() ?? 0) > 0 ||
          ((result['warningCount'] as num?)?.toInt() ?? 0) > 0 ||
          result['rating'] is num;
    }
    final ingredients = result['ingredients'];
    final warnings = result['warnings'];
    final evidence = result['allergenEvidence'];
    final nutrition = result['nutrition'];
    final hasContains =
        evidence is Map &&
        ((evidence['containsStatements'] is List && (evidence['containsStatements'] as List).isNotEmpty) ||
            (evidence['mayContainStatements'] is List &&
                (evidence['mayContainStatements'] as List).isNotEmpty));
    final hasNutrition =
        nutrition is Map &&
        ((nutrition['nutrients'] is List && (nutrition['nutrients'] as List).isNotEmpty) ||
            (nutrition['rawText'] is String && (nutrition['rawText'] as String).trim().isNotEmpty));
    final ld = result['labelDetails'];
    final hasV2Details =
        ld is Map &&
        ((ld['nutritionTables'] is List && (ld['nutritionTables'] as List).isNotEmpty) ||
            (ld['ingredientsRaw'] is String && (ld['ingredientsRaw'] as String).trim().isNotEmpty));
    return nonGenericName ||
        brand.isNotEmpty ||
        (ingredients is List && ingredients.isNotEmpty) ||
        (warnings is List && warnings.isNotEmpty) ||
        hasContains ||
        hasNutrition ||
        hasV2Details;
  }

  static FoodHistoryPage parseHistoryPage(Map<String, dynamic> response) {
    final rawItems = response['items'];
    if (rawItems is! List) throw const FormatException('History response is invalid.');
    final scans = <FoodScanResult>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final record = Map<String, dynamic>.from(raw);
      final isSummary = record['isSummary'] == true && record['data'] == null;
      final Map<String, dynamic> result;
      if (isSummary) {
        result = record;
      } else {
        final data = record['data'];
        if (data is! Map) continue;
        result = Map<String, dynamic>.from(data);
      }
      final id = record['id'] ?? result['scanId'];
      if (id is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) continue;
      if (!_hasMeaningfulEvidence(result, isSummary: isSummary)) continue;
      final timestamp = record['timestamp'];
      final scannedAt = timestamp is num
          ? DateTime.fromMillisecondsSinceEpoch(timestamp.toInt()).toLocal()
          : DateTime.tryParse(timestamp?.toString() ?? '')?.toLocal();
      scans.add(decodeScanResult(result, scanIdOverride: id, scannedAtOverride: scannedAt));
    }
    scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    return FoodHistoryPage(
      scans: scans,
      nextCursor: response['nextCursor'] is String ? response['nextCursor'] as String : null,
      totalScans: response['totalScans'] is int ? response['totalScans'] as int : null,
      lifetimeScans: response['lifetimeScans'] is int ? response['lifetimeScans'] as int : null,
      historyEpoch: response['historyEpoch'] is int ? response['historyEpoch'] as int : null,
    );
  }

  Future<FoodHistoryPage> loadHistory({String? cursor, bool summary = true}) async {
    final repo = FoodRepository.instance;
    final owner = repo.account;
    final ownerUid = owner.uid;
    final ownerGeneration = repo.accountGeneration;
    if (owner.isGuest && ownerUid == 'guest-local' && testHistoryHandler == null) {
      return const FoodHistoryPage(scans: []);
    }
    final token = testHistoryHandler == null
        ? await FoodAuthService.instance.ensureAuthenticatedSession()
        : '';
    if (ownerGeneration != repo.accountGeneration) {
      throw StateError('Account changed. Refresh History.');
    }
    try {
      await _AdditiveCatalog.load();
    } catch (_) {}
    final response = testHistoryHandler != null
        ? await testHistoryHandler!('GET', cursor: cursor)
        : await _historyRequest('GET', token, cursor: cursor, summary: summary);
    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Refresh History to load the current account.');
    }
    return parseHistoryPage(response);
  }

  Future<FoodScanResult> loadHistoryDetail(String scanId) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) {
      throw const FormatException('Invalid scan record.');
    }
    final repo = FoodRepository.instance;
    final ownerUid = repo.account.uid;
    final ownerGeneration = repo.accountGeneration;
    final token = testHistoryHandler == null
        ? await FoodAuthService.instance.ensureAuthenticatedSession()
        : '';
    if (ownerGeneration != repo.accountGeneration) {
      throw StateError('Account changed. Refresh History to view this scan.');
    }
    try {
      await _AdditiveCatalog.load();
    } catch (_) {}
    final response = testHistoryHandler != null
        ? await testHistoryHandler!('GET', id: scanId)
        : await _historyRequest('GET', token, id: scanId);
    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Refresh History to view this scan.');
    }
    final item = response['item'];
    if (item is! Map) throw const FormatException('Scan detail response is invalid.');
    final map = Map<String, dynamic>.from(item);
    final ts = map['timestamp'];
    final scannedAt = ts is num
        ? DateTime.fromMillisecondsSinceEpoch(ts.toInt()).toLocal()
        : DateTime.tryParse(ts?.toString() ?? '')?.toLocal();
    return decodeScanResult(map, scanIdOverride: scanId, scannedAtOverride: scannedAt);
  }

  Future<int?> deleteHistoryScan(String scanId) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) throw Exception('Invalid scan record.');
    final repo = FoodRepository.instance;
    final generation = repo.accountGeneration;
    final token = await FoodAuthService.instance.ensureAuthenticatedSession();
    if (generation != repo.accountGeneration) throw StateError('Account changed. Refresh History.');
    final response = testHistoryHandler != null
        ? await testHistoryHandler!('DELETE', id: scanId)
        : await _historyRequest('DELETE', token, id: scanId);
    if (generation != repo.accountGeneration) throw StateError('Account changed. Refresh History.');
    return response['totalScans'] is int ? response['totalScans'] as int : null;
  }

  Future<({int? epoch, int? total})> deleteAllServerHistory() async {
    final repo = FoodRepository.instance;
    final generation = repo.accountGeneration;
    final token = await FoodAuthService.instance.ensureAuthenticatedSession();
    if (generation != repo.accountGeneration) throw StateError('Account changed. Refresh History.');
    final response = testHistoryHandler != null
        ? await testHistoryHandler!('DELETE', id: 'ALL')
        : await _historyRequest('DELETE', token, deleteAll: true);
    if (generation != repo.accountGeneration) throw StateError('Account changed. Refresh History.');
    return (
      epoch: response['historyEpoch'] is int ? response['historyEpoch'] as int : null,
      total: response['totalScans'] is int ? response['totalScans'] as int : null,
    );
  }

  Future<FoodQuotaStatus> loadQuotaStatus({HttpRequestCancelToken? cancelToken}) async {
    final token = await FoodAuthService.instance.ensureAuthenticatedSession(
      allowGuestCreation: FoodRepository.instance.account.isGuest,
    );
    final ownerUid = FoodRepository.instance.account.uid;
    final response = testQuotaHandler != null ? await testQuotaHandler!() : await _quotaRequest(token, cancelToken: cancelToken);
    if (FoodRepository.instance.account.uid != ownerUid) {
      throw Exception('Account changed. Refresh the scan allowance.');
    }
    final quota = response['customerQuota'] ?? response['quota'];
    if (response['status'] != 'success' || quota is! Map<String, dynamic>) {
      throw Exception('Scan allowance is unavailable.');
    }
    final attemptThrottle = response['attemptThrottle'];
    return FoodQuotaStatus(
      customerQuota: quota,
      attemptThrottle: attemptThrottle is Map<String, dynamic>
          ? attemptThrottle
          : (attemptThrottle is Map ? Map<String, dynamic>.from(attemptThrottle) : null),
    );
  }

  Future<Map<String, dynamic>> loadQuota() async => (await loadQuotaStatus()).customerQuota;

  Future<Map<String, dynamic>> _quotaRequest(String token, {HttpRequestCancelToken? cancelToken}) async {
    final result = await FoodHttpClient.requestJson(
      'GET',
      Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan?quota=true'),
      headers: {'Authorization': 'Bearer $token'},
      cancelToken: cancelToken,
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      throw Exception(
        decoded['error'] is String ? decoded['error'] as String : 'Scan allowance is unavailable.',
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> _historyRequest(
    String method,
    String token, {
    String? cursor,
    String? id,
    bool summary = false,
    bool deleteAll = false,
  }) async {
    final String query;
    if (method == 'DELETE' && deleteAll) {
      query = '?all=true';
    } else if (method == 'DELETE') {
      query = '?id=${Uri.encodeQueryComponent(id!)}';
    } else if (id != null) {
      query = '?id=${Uri.encodeQueryComponent(id)}';
    } else {
      final params = <String>[
        if (summary) 'view=summary&limit=25',
        if (cursor != null) 'cursor=${Uri.encodeQueryComponent(cursor)}',
      ];
      query = params.isEmpty ? '' : '?${params.join('&')}';
    }
    final result = await FoodHttpClient.requestJson(
      method,
      Uri.parse('${FoodAuthService.defaultApiOrigin}/api/history$query'),
      headers: {'Authorization': 'Bearer $token'},
    );
    final decoded = result.body;
    if (result.statusCode == 409 && decoded['code'] == 'history_changed') {
      throw const FoodHistoryChanged();
    }
    if (result.statusCode != 200) {
      throw Exception(decoded['error'] is String ? decoded['error'] as String : 'History request failed.');
    }
    return decoded;
  }

  /// Sends captured image to POST /api/scan and returns an owner-bound submission DTO (RE-026, RE-027).
  Future<FoodScanSubmission> submitScan(File imageFile, {String? idempotencyKey}) async {
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGeneration = FoodRepository.instance.accountGeneration;
    final stat = await imageFile.stat();
    final fileLength = stat.size;
    if (fileLength > 20 * 1024 * 1024) {
      throw Exception('Choose a smaller label photo.');
    }
    final cached =
        _cachedImagePath == imageFile.path &&
            _cachedImageLength == fileLength &&
            _cachedImageModified == stat.modified &&
            _cachedImageChanged == stat.changed
        ? _cachedBase64Data
        : null;
    final String base64Data;
    if (cached != null) {
      base64Data = cached;
    } else {
      final source = await imageFile.readAsBytes();
      if (source.isEmpty) throw Exception('Selected image file is empty');
      if (source.length > 20 * 1024 * 1024) throw Exception('Choose a smaller label photo.');
      base64Data = await _measureScanStage('normalize', () => compute(_normalizeAndEncodeLabelPhoto, source));
      _cachedImagePath = imageFile.path;
      _cachedImageLength = source.length;
      _cachedImageModified = stat.modified;
      _cachedImageChanged = stat.changed;
      _cachedBase64Data = base64Data;
    }
    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Please retry the scan.');
    }
    final key = idempotencyKey ?? _generateKey();

    final Map<String, dynamic> data;
    if (testHandler != null) {
      data = await testHandler!(base64Data, key);
    } else {
      data = await _measureScanStage('submit', () => _postScan(base64Data, key));
    }

    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Scan was not applied to this account.');
    }

    if (data['status'] != 'success') {
      final msg = data['error'] as String? ?? data['message'] as String? ?? 'Analysis failed';
      final code = data['code'] as String?;
      final requestId = data['requestId'] as String?;
      final retryDisposition = data['retryDisposition'] as String?;
      throw FoodScanFailure(
        msg,
        terminal:
            retryDisposition == 'new_attempt' ||
            data['operationState'] == 'complete' ||
            !_isRetryableWithoutNewAttempt(code),
        code: code,
        requestId: requestId,
        retryDisposition: retryDisposition,
      );
    }

    try {
      await _AdditiveCatalog.load();
    } catch (_) {}
    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Scan was not applied to this account.');
    }

    final initialResult = decodeScanResult(data);
    final rawPanels = initialResult.labelDetails?['sourcePanels'];
    final primaryPanelId =
        (rawPanels is List && rawPanels.isNotEmpty && rawPanels.first is Map && rawPanels.first['panelId'] is String)
        ? rawPanels.first['panelId'] as String
        : 'primary';
    final durablePath =
        await FoodAccountMedia.persistScanPanelEvidence(
          uid: ownerUid,
          scanId: initialResult.scanId,
          panelId: primaryPanelId,
          sourcePath: imageFile.path,
        );
    final result = initialResult.copyWith(
      imagePath: durablePath,
      labelDetails: {
        ...?initialResult.labelDetails,
        'localPanelImages': {
          if (durablePath != null) primaryPanelId: {'panelId': primaryPanelId, 'panelType': 'primary', 'path': durablePath},
        },
      },
    );
    final rawMilestones = data['milestones'];
    final serverMilestones = <String, DateTime>{};
    if (rawMilestones is Map) {
      rawMilestones.forEach((k, v) {
        if (k is String && v is String) {
          final parsed = DateTime.tryParse(v);
          if (parsed != null) serverMilestones[k] = parsed;
        }
      });
    }
    final rawQuota = data['customerQuota'] ?? data['quota'];
    final rawThrottle = data['attemptThrottle'];
    return FoodScanSubmission(
      result: result,
      ownerUid: ownerUid,
      accountGeneration: ownerGeneration,
      totalScans: data['totalScans'] is int ? data['totalScans'] as int : null,
      lifetimeScans: data['lifetimeScans'] is int ? data['lifetimeScans'] as int : null,
      quota: rawQuota is Map ? Map<String, dynamic>.from(rawQuota) : null,
      attemptThrottle: rawThrottle is Map ? Map<String, dynamic>.from(rawThrottle) : null,
      serverMilestones: serverMilestones,
    );
  }

  /// Sends an additional panel photo for sequential same-product enrichment via POST /api/scan/enrich (R21).
  Future<FoodScanSubmission> enrichScanPanel(
    File imageFile, {
    required String baseScanId,
    required String panelType,
    String? idempotencyKey,
    bool confirmConflict = false,
  }) async {
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGeneration = FoodRepository.instance.accountGeneration;
    // Check size metadata before reading full bytes into RAM (D7-022).
    final fileSize = await imageFile.length();
    if (fileSize <= 0) throw Exception('Selected image file is empty');
    if (fileSize > 20 * 1024 * 1024) throw Exception('Choose a smaller label photo.');
    final source = await imageFile.readAsBytes();
    if (source.isEmpty) throw Exception('Selected image file is empty');
    if (source.length > 20 * 1024 * 1024) throw Exception('Choose a smaller label photo.');
    final base64Data = await _measureScanStage('normalize', () => compute(_normalizeAndEncodeLabelPhoto, source));
    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Enrichment cancelled.');
    }
    final key = idempotencyKey ?? _generateKey();
    final Map<String, dynamic> data;
    if (testEnrichHandler != null) {
      data = await testEnrichHandler!(baseScanId, panelType, base64Data, key);
    } else {
      final token = await FoodAuthService.instance.ensureAuthenticatedSession(
        allowGuestCreation: FoodRepository.instance.account.isGuest,
      );
      if (FoodRepository.instance.account.uid != ownerUid ||
          await FoodAuthService.instance.getSessionToken() != token) {
        throw Exception('Account changed. Enrichment cancelled.');
      }
      final resp = await FoodHttpClient.requestJson(
        'POST',
        Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan/enrich'),
        headers: {'Idempotency-Key': key, 'Authorization': 'Bearer $token'},
        jsonBody: {
          'baseScanId': baseScanId,
          'panelType': panelType,
          'image': base64Data,
          if (confirmConflict) 'confirmConflict': true,
        },
        connectionTimeout: const Duration(seconds: 15),
        requestTimeout: const Duration(seconds: 65),
      );
      data = resp.body;
      if (resp.statusCode != 200) {
        throw FoodScanFailure(
          data['error'] as String? ?? 'Could not enrich scan (${resp.statusCode})',
          terminal: resp.statusCode < 500 && !_isRetryableWithoutNewAttempt(data['code'] as String?),
          code: data['code'] as String?,
          requestId: data['requestId'] as String?,
          retryDisposition: data['retryDisposition'] as String?,
        );
      }
    }
    if (FoodRepository.instance.account.uid != ownerUid ||
        FoodRepository.instance.accountGeneration != ownerGeneration) {
      throw Exception('Account changed. Enrichment not applied.');
    }
    try {
      await _AdditiveCatalog.load();
    } catch (_) {}
    final decoded = decodeScanResult(data);
    final rawPanels = decoded.labelDetails?['sourcePanels'];
    final latestPanel = (rawPanels is List && rawPanels.isNotEmpty && rawPanels.last is Map)
        ? Map<String, dynamic>.from(rawPanels.last as Map)
        : const <String, dynamic>{};
    final panelId = (latestPanel['panelId'] is String && (latestPanel['panelId'] as String).isNotEmpty)
        ? latestPanel['panelId'] as String
        : '${panelType}_$key';
    final durablePath =
        await FoodAccountMedia.persistScanPanelEvidence(
          uid: ownerUid,
          scanId: decoded.scanId,
          panelId: panelId,
          sourcePath: imageFile.path,
        );
    final result = decoded.copyWith(
      imagePath: durablePath,
      labelDetails: {
        ...?decoded.labelDetails,
        if (data['panelQuarantined'] is bool) 'panelQuarantined': data['panelQuarantined'],
        'localPanelImages': {
          if (durablePath != null) panelId: {'panelId': panelId, 'panelType': panelType, 'path': durablePath},
        },
      },
    );
    final rawQuota = data['customerQuota'] ?? data['quota'];
    final rawThrottle = data['attemptThrottle'];
    return FoodScanSubmission(
      result: result,
      ownerUid: ownerUid,
      accountGeneration: ownerGeneration,
      totalScans: data['totalScans'] is int ? data['totalScans'] as int : null,
      lifetimeScans: data['lifetimeScans'] is int ? data['lifetimeScans'] as int : null,
      quota: rawQuota is Map ? Map<String, dynamic>.from(rawQuota) : null,
      attemptThrottle: rawThrottle is Map ? Map<String, dynamic>.from(rawThrottle) : null,
    );
  }

  /// Sends captured image to POST /api/scan with Idempotency-Key and session credentials.
  Future<FoodScanResult> scanImage(File imageFile, {String? idempotencyKey}) async {
    final submission = await submitScan(imageFile, idempotencyKey: idempotencyKey);
    return submission.result;
  }

  Future<Map<String, dynamic>> _postScan(String imageBase64, String idempotencyKey) async {
    final token = await FoodAuthService.instance.ensureAuthenticatedSession(
      allowGuestCreation: FoodRepository.instance.account.isGuest,
    );
    final ownerUid = FoodRepository.instance.account.uid;
    await FoodAuthService.instance.syncAllergiesBeforeScan(token, forceRefresh: false);
    if (FoodRepository.instance.account.uid != ownerUid ||
        await FoodAuthService.instance.getSessionToken() != token) {
      throw Exception('Account changed. Please retry the scan.');
    }
    final result = await FoodHttpClient.requestJson(
      'POST',
      Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan'),
      headers: {'Idempotency-Key': idempotencyKey, 'Authorization': 'Bearer $token'},
      jsonBody: {'image': imageBase64},
      connectionTimeout: const Duration(seconds: 15),
      requestTimeout: const Duration(seconds: 65),
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      if (result.statusCode == 429) {
        final code = decoded['code'] as String?;
        if (code == 'attempt_throttled') {
          final throttle = decoded['attemptThrottle'];
          final nextAt = decoded['nextAvailableAt'] ?? (throttle is Map ? throttle['nextAvailableAt'] : null);
          final retrySec =
              decoded['retryAfterSeconds'] ?? (throttle is Map ? throttle['retryAfterSeconds'] : null);
          if (nextAt is num) {
            final time = DateTime.fromMillisecondsSinceEpoch(nextAt.toInt()).toLocal();
            throw FoodScanFailure(
              'Too many scan attempts. Try after ${DateFormat.jm().format(time)}.',
              terminal: false,
              code: code,
              requestId: decoded['requestId'] as String?,
              retryDisposition: decoded['retryDisposition'] as String?,
            );
          }
          if (retrySec is num) {
            throw FoodScanFailure(
              'Too many scan attempts. Wait ${retrySec.ceil()}s before retrying.',
              terminal: false,
              code: code,
              requestId: decoded['requestId'] as String?,
              retryDisposition: decoded['retryDisposition'] as String?,
            );
          }
        }
        final quota = decoded['customerQuota'] ?? decoded['quota'];
        final next = quota is Map ? quota['nextAvailableAt'] : null;
        if (next is num) {
          final time = DateTime.fromMillisecondsSinceEpoch(next.toInt()).toLocal();
          throw FoodScanFailure(
            'Scan allowance exhausted. Try after ${DateFormat.jm().format(time)}.',
            terminal: false,
            code: code,
            requestId: decoded['requestId'] as String?,
            retryDisposition: decoded['retryDisposition'] as String?,
          );
        }
      }
      final err =
          decoded['error'] as String? ??
          decoded['message'] as String? ??
          'Server returned ${result.statusCode}';
      final code = decoded['code'] as String?;
      final requestId = decoded['requestId'] as String?;
      final retryDisposition = decoded['retryDisposition'] as String?;
      throw FoodScanFailure(
        err,
        terminal:
            retryDisposition == 'new_attempt' ||
            decoded['operationState'] == 'complete' ||
            (result.statusCode < 500 && !_isRetryableWithoutNewAttempt(code)),
        code: code,
        requestId: requestId,
        retryDisposition: retryDisposition,
      );
    }
    return decoded;
  }
}

bool _isRetryableWithoutNewAttempt(String? code) =>
    code == 'scan_in_progress' ||
    code == 'quota_limit_reached' ||
    code == 'attempt_throttled' ||
    code == 'internal_error' ||
    code == 'store_unavailable' ||
    code == 'profile_unavailable';

Future<T> _measureScanStage<T>(String stage, Future<T> Function() operation) async {
  final clock = Stopwatch()..start();
  try {
    return await operation();
  } finally {
    if (kReleaseMode) debugPrint('EatInformed scanner $stage-ms=${clock.elapsedMilliseconds}');
  }
}

String _normalizeAndEncodeLabelPhoto(Uint8List source) {
  final output = normalizeLabelPhoto(source);
  return 'data:image/jpeg;base64,${base64Encode(output)}';
}

Uint8List normalizeLabelPhoto(Uint8List source) => _normalizePhoto(source, false);

Uint8List prepareVisionPhoto(Uint8List source) => _normalizePhoto(source, true);

Uint8List _normalizePhoto(Uint8List source, bool local) {
  final decoder = img.findDecoderForData(source);
  final info = decoder?.startDecode(source);
  if (decoder == null || info == null) {
    throw Exception('The label photo is damaged or unsupported. Choose another.');
  }
  if (info.width <= 0 ||
      info.height <= 0 ||
      info.width > 6000 ||
      info.height > 6000 ||
      info.width * info.height > 24000000) {
    throw Exception('The label photo is too large (${info.width}×${info.height}). Choose a smaller photo.');
  }
  // ML Kit reads EXIF orientation from an unchanged JPEG. Never use this
  // path for uploads, which must strip metadata and keep their own limits.
  if (local && decoder is img.JpegDecoder && source.length <= 5 * 1024 * 1024 &&
      max(info.width, info.height) <= 2400 && info.width * info.height <= 4320000) {
    return source;
  }
  final decoded = decoder.decode(source);
  if (decoded == null || decoded.width > 6000 || decoded.height > 6000) {
    throw Exception('The label photo is damaged or too large. Choose another.');
  }
  final orientation = decoded.exif.imageIfd.orientation;
  final upright = orientation == null || orientation == 1 ? decoded : img.bakeOrientation(decoded);
  final longest = max(upright.width, upright.height);
  final limit = local ? 2048 : 1600;
  final resized = longest > limit
      ? img.copyResize(
          upright,
          width: (upright.width * limit / longest).round().clamp(1, limit).toInt(),
          interpolation: img.Interpolation.average,
          height: (upright.height * limit / longest).round().clamp(1, limit).toInt(),
        )
      : upright;
  var output = img.encodeJpg(resized, quality: local ? 94 : 85);
  if (local && output.length <= 5 * 1024 * 1024) return output;
  if (output.length > 3 * 1024 * 1024 - 1024) {
    output = img.encodeJpg(resized, quality: 70);
  }
  if (output.length > 3 * 1024 * 1024 - 1024) {
    throw Exception('Photo remains too large. Move closer to the label and retry.');
  }
  return output;
}
