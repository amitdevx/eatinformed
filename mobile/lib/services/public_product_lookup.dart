import 'package:flutter/foundation.dart';

import 'food_auth_service.dart';
import 'food_http_client.dart';

class PublicProductLookupException implements Exception {
  const PublicProductLookupException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PublicProductLookup {
  PublicProductLookup._();
  static final instance = PublicProductLookup._();

  Future<Map<String, dynamic>> lookup(String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (!RegExp(r'^(?:\d{8}|\d{12}|\d{13}|\d{14})$').hasMatch(barcode) || !_validCheckDigit(barcode)) {
      throw const PublicProductLookupException('Enter a valid 8, 12, 13, or 14 digit barcode.');
    }
    try {
      final uri = Uri.parse('${FoodAuthService.defaultApiOrigin}/api/products')
          .replace(queryParameters: {'barcode': barcode});
      final response = await FoodHttpClient.requestJson(
        'GET',
        uri,
        requestTimeout: const Duration(seconds: 10),
        maxResponseBytes: 256 * 1024,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw PublicProductLookupException(
          response.body['error'] is String
              ? response.body['error'] as String
              : 'Product lookup is unavailable. Try again later.',
        );
      }
      final product = response.body['product'];
      if (response.body['status'] != 'success' || product is! Map) {
        throw const PublicProductLookupException('The product reference returned an invalid response.');
      }
      return Map<String, dynamic>.from(product);
    } on PublicProductLookupException {
      rethrow;
    } catch (error) {
      debugPrint('Public product lookup failed: ${error.runtimeType}');
      throw const PublicProductLookupException('Product lookup is unavailable. Check your connection and retry.');
    }
  }

  bool _validCheckDigit(String code) {
    final digits = code.codeUnits.map((unit) => unit - 48).toList(growable: false);
    var sum = 0;
    var weight = 3;
    for (var i = digits.length - 2; i >= 0; i--) {
      sum += digits[i] * weight;
      weight = weight == 3 ? 1 : 3;
    }
    return (10 - sum % 10) % 10 == digits.last;
  }
}
