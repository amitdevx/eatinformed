import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../models/food_contracts.dart';
import 'food_auth_service.dart';
import 'food_http_client.dart';
import 'food_library.dart';

typedef ScanRequestHandler = Future<Map<String, dynamic>> Function(String imageBase64, String idempotencyKey);
typedef HistoryRequestHandler =
    Future<Map<String, dynamic>> Function(String method, {String? cursor, String? id});
typedef QuotaRequestHandler = Future<Map<String, dynamic>> Function();

class FoodScanFailure implements Exception {
  const FoodScanFailure(this.message, {required this.terminal});

  final String message;
  final bool terminal;

  @override
  String toString() => message;
}

/// Additive catalog entry for client-side additive detection (EI-021).
class _AdditiveEntry {
  const _AdditiveEntry({required this.name, required this.code, required this.folded});
  final String name;
  final String code;
  final String folded;
}

class _AdditiveCatalog {
  _AdditiveCatalog._();
  static List<_AdditiveEntry>? _entries;
  static Future<void>? _loading;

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
      return _AdditiveEntry(name: name, code: code, folded: foldText(name));
    }).toList();
  }

  static bool _containsWholePhrase(String haystack, String needle) {
    if (needle.isEmpty) return false;
    final pattern = RegExp('(^|[^a-z0-9])${RegExp.escape(needle)}(?=[^a-z0-9]|\$)');
    return pattern.hasMatch(haystack);
  }

  /// Matches ingredients against known additives with token-boundary checks (EI-021).
  static List<String> matchAdditives(List<String> ingredients) {
    if (_entries == null) return [];
    final matched = <String>{};
    for (final ingredient in ingredients) {
      final foldedIngredient = foldText(ingredient);
      for (final entry in _entries!) {
        if (_containsWholePhrase(foldedIngredient, entry.folded) ||
            (entry.code.isNotEmpty && _containsWholePhrase(foldedIngredient, foldText(entry.code)))) {
          matched.add(entry.name);
        }
      }
    }
    return matched.toList();
  }
}

class FoodHistoryPage {
  const FoodHistoryPage({required this.scans, this.nextCursor, this.totalScans, this.lifetimeScans});
  final List<FoodScanResult> scans;
  final String? nextCursor;
  final int? totalScans;
  final int? lifetimeScans;
}

class FoodScanService {
  FoodScanService._();
  static final FoodScanService instance = FoodScanService._();

  ScanRequestHandler? testHandler;
  HistoryRequestHandler? testHistoryHandler;
  QuotaRequestHandler? testQuotaHandler;
  String? _cachedImagePath;
  int? _cachedImageLength;
  DateTime? _cachedImageModified;
  DateTime? _cachedImageChanged;
  Uint8List? _cachedNormalizedImage;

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
    final serverAdditives = (data['additives'] as List?)?.map((e) => e.toString()).toList();
    final derivedAdditives = (serverAdditives != null && serverAdditives.isNotEmpty)
        ? serverAdditives
        : _AdditiveCatalog.matchAdditives(ingredientsList);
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
    return FoodScanResult(
      scanId: scanId,
      productName: (data['productName'] as String?)?.trim().isNotEmpty == true
          ? (data['productName'] as String).trim()
          : 'Food label',
      brand: data['brand'] as String?,
      ingredients: ingredientsList,
      additives: derivedAdditives,
      warnings: rawWarnings,
      containsStatements:
          (evidence['containsStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      mayContainStatements:
          (evidence['mayContainStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      allergenEvidenceStatus: evidence['status'] as String? ?? 'not_assessed',
      nutrition: _flattenNutrition(rawNutrition),
      structuredNutrition: structuredRows,
      servingSizeLabel: servingSizeLabel,
      novaGroup: (data['novaGroup'] as num?)?.toInt(),
      healthRating: rating is String ? rating : null,
      ratingValue: ratingValue,
      isFixture: false,
      scannedAt:
          scannedAtOverride ??
          DateTime.tryParse(data['scannedAt'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      imagePath: imagePath ?? data['imagePath'] as String?,
    );
  }

  static FoodHistoryPage parseHistoryPage(Map<String, dynamic> response) {
    final rawItems = response['items'];
    if (rawItems is! List) throw const FormatException('History response is invalid.');
    final scans = <FoodScanResult>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final record = Map<String, dynamic>.from(raw);
      final data = record['data'];
      if (data is! Map) continue;
      final result = Map<String, dynamic>.from(data);
      final id = record['id'] ?? result['scanId'];
      if (id is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) continue;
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
    );
  }

  Future<FoodHistoryPage> loadHistory({String? cursor}) async {
    final token = await FoodAuthService.instance.ensureAuthenticatedSession(
      allowGuestCreation: FoodRepository.instance.account.isGuest,
    );
    final ownerUid = FoodRepository.instance.account.uid;
    try {
      await _AdditiveCatalog.load();
    } catch (_) {}
    final response = testHistoryHandler != null
        ? await testHistoryHandler!('GET', cursor: cursor)
        : await _historyRequest('GET', token, cursor: cursor);
    if (FoodRepository.instance.account.uid != ownerUid) {
      throw Exception('Account changed. Refresh History to load the current account.');
    }
    return parseHistoryPage(response);
  }

  Future<void> deleteHistoryScan(String scanId) async {
    final token = await FoodAuthService.instance.ensureAuthenticatedSession(
      allowGuestCreation: FoodRepository.instance.account.isGuest,
    );
    final ownerUid = FoodRepository.instance.account.uid;
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) throw Exception('Invalid scan record.');
    if (testHistoryHandler != null) {
      await testHistoryHandler!('DELETE', id: scanId);
    } else {
      await _historyRequest('DELETE', token, id: scanId);
    }
    if (FoodRepository.instance.account.uid != ownerUid) {
      throw Exception('Account changed. Refresh History before deleting a scan.');
    }
  }

  Future<Map<String, dynamic>> loadQuota() async {
    final token = await FoodAuthService.instance.ensureAuthenticatedSession(
      allowGuestCreation: FoodRepository.instance.account.isGuest,
    );
    final ownerUid = FoodRepository.instance.account.uid;
    final response = testQuotaHandler != null ? await testQuotaHandler!() : await _quotaRequest(token);
    if (FoodRepository.instance.account.uid != ownerUid) {
      throw Exception('Account changed. Refresh the scan allowance.');
    }
    final quota = response['quota'];
    if (response['status'] != 'success' || quota is! Map<String, dynamic>) {
      throw Exception('Scan allowance is unavailable.');
    }
    return quota;
  }

  Future<Map<String, dynamic>> _quotaRequest(String token) async {
    final result = await FoodHttpClient.requestJson(
      'GET',
      Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan?quota=true'),
      headers: {'Authorization': 'Bearer $token'},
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
  }) async {
    final query = method == 'DELETE'
        ? '?id=${Uri.encodeQueryComponent(id!)}'
        : cursor == null
        ? ''
        : '?cursor=${Uri.encodeQueryComponent(cursor)}';
    final result = await FoodHttpClient.requestJson(
      method,
      Uri.parse('${FoodAuthService.defaultApiOrigin}/api/history$query'),
      headers: {'Authorization': 'Bearer $token'},
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      throw Exception(decoded['error'] is String ? decoded['error'] as String : 'History request failed.');
    }
    return decoded;
  }

  /// Sends captured image to POST /api/scan with Idempotency-Key and session credentials.
  Future<FoodScanResult> scanImage(File imageFile, {String? idempotencyKey}) async {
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
        ? _cachedNormalizedImage
        : null;
    final Uint8List bytes;
    if (cached != null) {
      bytes = cached;
    } else {
      final source = await imageFile.readAsBytes();
      if (source.isEmpty) throw Exception('Selected image file is empty');
      if (source.length > 20 * 1024 * 1024) throw Exception('Choose a smaller label photo.');
      bytes = await compute(_normalizeLabelPhoto, source);
      _cachedImagePath = imageFile.path;
      _cachedImageLength = source.length;
      _cachedImageModified = stat.modified;
      _cachedImageChanged = stat.changed;
      _cachedNormalizedImage = bytes;
    }
    final base64Data = 'data:image/jpeg;base64,${base64Encode(bytes)}';
    final key = idempotencyKey ?? _generateKey();

    final Map<String, dynamic> data;
    if (testHandler != null) {
      data = await testHandler!(base64Data, key);
    } else {
      data = await _postScan(base64Data, key);
    }

    if (data['status'] != 'success') {
      final msg = data['error'] as String? ?? data['message'] as String? ?? 'Analysis failed';
      final code = data['code'];
      throw FoodScanFailure(msg, terminal: data['operationState'] == 'complete' ||
          !_isRetryableWithoutNewAttempt(code is String ? code : null));
    }
    if (data['totalScans'] is int || data['lifetimeScans'] is int) {
      FoodRepository.instance.updateServerScanCounts(
        totalScans: data['totalScans'] is int ? data['totalScans'] as int : null,
        lifetimeScans: data['lifetimeScans'] is int ? data['lifetimeScans'] as int : null,
      );
    }

    try {
      await _AdditiveCatalog.load();
    } catch (_) {}
    return decodeScanResult(data, imagePath: imageFile.path);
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
      headers: {
        'Idempotency-Key': idempotencyKey,
        'Authorization': 'Bearer $token',
      },
      jsonBody: {'image': imageBase64},
      connectionTimeout: const Duration(seconds: 15),
      requestTimeout: const Duration(seconds: 65),
    );
    final decoded = result.body;
    if (result.statusCode != 200) {
      if (result.statusCode == 429) {
        final quota = decoded['quota'];
        final next = quota is Map ? quota['nextAvailableAt'] : null;
        if (next is num) {
          final time = DateTime.fromMillisecondsSinceEpoch(next.toInt()).toLocal();
          throw FoodScanFailure(
            'Scan allowance exhausted. Try after ${DateFormat.jm().format(time)}.',
            terminal: false,
          );
        }
      }
      final err =
          decoded['error'] as String? ??
          decoded['message'] as String? ??
          'Server returned ${result.statusCode}';
      final code = decoded['code'];
      throw FoodScanFailure(
        err,
        terminal:
            decoded['operationState'] == 'complete' ||
            (result.statusCode < 500 && !_isRetryableWithoutNewAttempt(code is String ? code : null)),
      );
    }
    return decoded;
  }
}

bool _isRetryableWithoutNewAttempt(String? code) =>
    code == 'scan_in_progress' ||
    code == 'quota_limit_reached' ||
    code == 'internal_error' ||
    code == 'store_unavailable' ||
    code == 'profile_unavailable';

Uint8List _normalizeLabelPhoto(Uint8List source) {
  final decoded = img.decodeImage(source);
  if (decoded == null || decoded.width > 6000 || decoded.height > 6000) {
    throw Exception('The label photo is damaged or too large. Choose another.');
  }
  final upright = img.bakeOrientation(decoded);
  final longest = max(upright.width, upright.height);
  final resized = longest > 1600
      ? img.copyResize(
          upright,
          width: (upright.width * 1600 / longest).round(),
          height: (upright.height * 1600 / longest).round(),
        )
      : upright;
  var output = img.encodeJpg(resized, quality: 85);
  if (output.length > 3 * 1024 * 1024 - 1024) {
    output = img.encodeJpg(resized, quality: 70);
  }
  if (output.length > 3 * 1024 * 1024 - 1024) {
    throw Exception('Photo remains too large. Move closer to the label and retry.');
  }
  return output;
}
