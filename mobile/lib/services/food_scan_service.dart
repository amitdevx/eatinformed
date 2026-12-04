import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../models/food_contracts.dart';
import 'food_auth_service.dart';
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
    if (_entries != null || _loading != null) return;
    _loading = _loadInternal();
    await _loading;
  }

  static Future<void> _loadInternal() async {
    try {
      final text = await rootBundle.loadString('assets/data/additives.json');
      final raw = jsonDecode(text) as List<dynamic>;
      _entries = raw.map((e) {
        final map = e as Map<String, dynamic>;
        final name = map['name'] as String;
        final code = map['code'] as String? ?? '';
        return _AdditiveEntry(name: name, code: code, folded: foldText(name));
      }).toList();
    } catch (_) {
      _entries = [];
    }
  }

  /// Matches ingredients against known additives. Returns matched additive names.
  static List<String> matchAdditives(List<String> ingredients) {
    if (_entries == null) return [];
    final matched = <String>{};
    for (final ingredient in ingredients) {
      final foldedIngredient = foldText(ingredient);
      for (final entry in _entries!) {
        if (foldedIngredient.contains(entry.folded) ||
            (entry.code.isNotEmpty && foldedIngredient.contains(entry.code.toLowerCase()))) {
          matched.add(entry.name);
        }
      }
    }
    return matched.toList();
  }
}

class FoodHistoryPage {
  const FoodHistoryPage({required this.scans, this.nextCursor, this.totalScans});
  final List<FoodScanResult> scans;
  final String? nextCursor;
  final int? totalScans;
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
  Uint8List? _cachedNormalizedImage;

  static String _generateKey() {
    final rand = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  String newSubmissionKey() => _generateKey();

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
      result['scanId'] = id;
      result['isFixture'] = false;
      final timestamp = record['timestamp'];
      result['scannedAt'] = timestamp is num
          ? DateTime.fromMillisecondsSinceEpoch(timestamp.toInt()).toIso8601String()
          : timestamp?.toString() ?? result['scannedAt'];
      result['healthRating'] =
          result['healthRating'] ?? (result['rating'] == null ? null : '${result['rating']}/5');
      final nutrition = result['nutrition'];
      if (nutrition is Map) {
        final summary = <String, String>{};
        final serving = nutrition['servingSizeLabel'];
        if (serving is String && serving.isNotEmpty) summary['Serving size'] = serving;
        final nutrients = nutrition['nutrients'];
        if (nutrients is List) {
          for (final nutrient in nutrients) {
            if (nutrient is! Map || nutrient['nutrient'] is! String) continue;
            for (final basis in ['perServing', 'per100g', 'per100mL']) {
              final value = nutrient[basis];
              if (value is String && value.isNotEmpty) {
                final label = switch (basis) {
                  'perServing' => 'per serving',
                  'per100g' => 'per 100 g',
                  _ => 'per 100 mL',
                };
                summary['${nutrient['nutrient']} · $label'] = value;
              }
            }
          }
        }
        final rawText = nutrition['rawText'];
        if (summary.isEmpty && rawText is String && rawText.trim().isNotEmpty) {
          summary['Nutrition label text'] = rawText.trim();
        }
        result['nutrition'] = summary;
      }
      scans.add(FoodScanResult.fromJson(result));
    }
    scans.sort((a, b) => b.scannedAt.compareTo(a.scannedAt));
    return FoodHistoryPage(
      scans: scans,
      nextCursor: response['nextCursor'] is String ? response['nextCursor'] as String : null,
      totalScans: response['totalScans'] is int ? response['totalScans'] as int : null,
    );
  }

  Future<FoodHistoryPage> loadHistory({String? cursor}) async {
    final token = await FoodAuthService.instance.ensureGuestSession();
    final ownerUid = FoodRepository.instance.account.uid;
    final response = testHistoryHandler != null
        ? await testHistoryHandler!('GET', cursor: cursor)
        : await _historyRequest('GET', token, cursor: cursor);
    if (FoodRepository.instance.account.uid != ownerUid) {
      throw Exception('Account changed. Refresh History to load the current account.');
    }
    return parseHistoryPage(response);
  }

  Future<void> deleteHistoryScan(String scanId) async {
    final token = await FoodAuthService.instance.ensureGuestSession();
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
    final token = await FoodAuthService.instance.ensureGuestSession();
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan?quota=true');
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 15));
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.set('Accept', 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) throw const FormatException('Quota response is invalid.');
      if (response.statusCode != 200) {
        throw Exception(
          decoded['error'] is String ? decoded['error'] as String : 'Scan allowance is unavailable.',
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _historyRequest(
    String method,
    String token, {
    String? cursor,
    String? id,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final query = method == 'DELETE'
          ? '?id=${Uri.encodeQueryComponent(id!)}'
          : cursor == null
          ? ''
          : '?cursor=${Uri.encodeQueryComponent(cursor)}';
      final uri = Uri.parse('${FoodAuthService.defaultApiOrigin}/api/history$query');
      final request = await client.openUrl(method, uri).timeout(const Duration(seconds: 15));
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.set('Accept', 'application/json');
      final response = await request.close().timeout(const Duration(seconds: 15));
      final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) throw const FormatException('History response is invalid.');
      if (response.statusCode != 200) {
        throw Exception(decoded['error'] is String ? decoded['error'] as String : 'History request failed.');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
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
            _cachedImageModified == stat.modified
        ? _cachedNormalizedImage
        : null;
    final Uint8List bytes;
    if (cached != null) {
      bytes = cached;
    } else {
      final source = await imageFile.readAsBytes();
      if (source.isEmpty) throw Exception('Selected image file is empty');
      bytes = await compute(_normalizeLabelPhoto, source);
      _cachedImagePath = imageFile.path;
      _cachedImageLength = fileLength;
      _cachedImageModified = stat.modified;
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
    if (data['totalScans'] is int) {
      FoodRepository.instance.updateServerTotalScans(data['totalScans'] as int);
    }

    final rawWarnings = (data['warnings'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final ingredientsList = (data['ingredients'] as List?)?.map((e) => e.toString()).toList() ?? [];
    final nutritionMap = <String, String>{};
    final nutrition = data['nutrition'];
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
    }
    final rawNutrition = nutrition is Map ? nutrition['rawText'] : null;
    if (nutritionMap.isEmpty && rawNutrition is String && rawNutrition.trim().isNotEmpty) {
      nutritionMap['Nutrition label text'] = rawNutrition.trim();
    }
    final scanId = data['scanId'];
    if (scanId is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(scanId)) {
      throw Exception('The server returned an invalid scan record. Please retry.');
    }

    final evidence = data['allergenEvidence'] is Map ? data['allergenEvidence'] as Map : const {};
    // Client-side additive detection from ingredients (EI-021).
    await _AdditiveCatalog.load();
    final matchedAdditives = _AdditiveCatalog.matchAdditives(ingredientsList);
    return FoodScanResult(
      scanId: scanId,
      productName: (data['productName'] as String?)?.trim().isNotEmpty == true
          ? (data['productName'] as String).trim()
          : 'Food label',
      brand: data['brand'] as String?,
      ingredients: ingredientsList,
      additives: matchedAdditives,
      warnings: rawWarnings,
      containsStatements:
          (evidence['containsStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      mayContainStatements:
          (evidence['mayContainStatements'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      allergenEvidenceStatus: evidence['status'] as String? ?? 'not_assessed',
      nutrition: nutritionMap,
      novaGroup: (data['novaGroup'] as num?)?.toInt(),
      healthRating: data['rating'] is num ? '${data['rating']}/5' : null,
      isFixture: false,
      scannedAt: DateTime.tryParse(data['scannedAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
      imagePath: imageFile.path,
    );
  }

  Future<Map<String, dynamic>> _postScan(String imageBase64, String idempotencyKey) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan');
      final token = await FoodAuthService.instance.ensureGuestSession();
      final ownerUid = FoodRepository.instance.account.uid;
      await FoodAuthService.instance.syncAllergiesBeforeScan(token);
      if (FoodRepository.instance.account.uid != ownerUid ||
          await FoodAuthService.instance.getSessionToken() != token) {
        throw Exception('Account changed. Please retry the scan.');
      }
      final request = await client.postUrl(uri).timeout(const Duration(seconds: 15));
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Accept', 'application/json');
      request.headers.set('Idempotency-Key', idempotencyKey);

      request.headers.set('Authorization', 'Bearer $token');

      request.add(utf8.encode(jsonEncode({'image': imageBase64})));
      final response = await request.close().timeout(const Duration(seconds: 65));
      final resBody = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 65));
      final dynamic decoded = jsonDecode(resBody);
      if (decoded is! Map<String, dynamic>) {
        throw Exception('Invalid server response format');
      }
      if (response.statusCode != 200) {
        if (response.statusCode == 429) {
          final quota = decoded['quota'];
          final next = quota is Map ? quota['nextAvailableAt'] : null;
          if (next is num) {
            final time = DateTime.fromMillisecondsSinceEpoch(next.toInt()).toLocal();
            throw Exception('Scan allowance exhausted. Try after ${DateFormat.jm().format(time)}.');
          }
        }
        final err =
            decoded['error'] as String? ??
            decoded['message'] as String? ??
            'Server returned ${response.statusCode}';
        final code = decoded['code'];
        throw FoodScanFailure(
          err,
          terminal: decoded['operationState'] == 'complete' ||
              (response.statusCode < 500 && !_isRetryableWithoutNewAttempt(code is String ? code : null)),
        );
      }
      return decoded;
    } finally {
      client.close();
    }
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
