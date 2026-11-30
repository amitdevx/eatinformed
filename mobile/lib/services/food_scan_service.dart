import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../models/food_contracts.dart';
import 'food_auth_service.dart';

typedef ScanRequestHandler = Future<Map<String, dynamic>> Function(String imageBase64, String idempotencyKey);

class FoodScanService {
  FoodScanService._();
  static final FoodScanService instance = FoodScanService._();

  ScanRequestHandler? testHandler;

  static String _generateKey() {
    final rand = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  String newSubmissionKey() => _generateKey();

  /// Sends captured image to POST /api/scan with Idempotency-Key and session credentials.
  Future<FoodScanResult> scanImage(File imageFile, {String? idempotencyKey}) async {
    final source = await imageFile.readAsBytes();
    if (source.isEmpty) {
      throw Exception('Selected image file is empty');
    }
    if (source.length > 20 * 1024 * 1024) {
      throw Exception('Choose a smaller label photo.');
    }
    switch (imageFile.path.toLowerCase().split('.').last) {
      case 'jpg' || 'jpeg' || 'png' || 'webp':
        break;
      default:
        throw Exception('Use a JPEG, PNG or WebP image.');
    }
    final bytes = await compute(_normalizeLabelPhoto, source);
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
      throw Exception(msg);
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

    return FoodScanResult(
      scanId: scanId,
      productName: (data['productName'] as String?)?.trim().isNotEmpty == true
          ? (data['productName'] as String).trim()
          : 'Food label',
      brand: data['brand'] as String?,
      ingredients: ingredientsList,
      additives: (data['additives'] as List?)?.map((e) => e.toString()).toList() ?? [],
      warnings: rawWarnings,
      nutrition: nutritionMap,
      novaGroup: (data['novaGroup'] as num?)?.toInt(),
      healthRating: data['rating'] is num ? '${data['rating']}/5' : null,
      isFixture: false,
      scannedAt: DateTime.now(),
      imagePath: imageFile.path,
    );
  }

  Future<Map<String, dynamic>> _postScan(String imageBase64, String idempotencyKey) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('${FoodAuthService.defaultApiOrigin}/api/scan');
      final token = await FoodAuthService.instance.ensureGuestSession();
      final ownerUid = FoodFixtureRepository.instance.account.uid;
      await FoodAuthService.instance.syncAllergiesBeforeScan(token);
      if (FoodFixtureRepository.instance.account.uid != ownerUid ||
          await FoodAuthService.instance.getSessionToken() != token) {
        throw Exception('Account changed. Please retry the scan.');
      }
      final request = await client.postUrl(uri).timeout(const Duration(seconds: 15));
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Accept', 'application/json');
      request.headers.set('Idempotency-Key', idempotencyKey);

      request.headers.set('Authorization', 'Bearer $token');

      request.add(utf8.encode(jsonEncode({'image': imageBase64})));
      final response = await request.close().timeout(const Duration(seconds: 45));
      final resBody = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 45));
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
        throw Exception(err);
      }
      return decoded;
    } finally {
      client.close();
    }
  }
}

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
