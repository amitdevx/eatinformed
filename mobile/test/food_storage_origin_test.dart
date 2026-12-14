import 'package:eatinformed/models/food_scan_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final id = 'a' * 64;
  final at = DateTime.utc(2026, 12, 14);

  test('legacy imported record remains device only after index and detail round trips', () {
    final legacy = {'scanId': id, 'productName': 'Oats', 'scannedAt': at.toIso8601String(), 'isLocalImport': true};
    final detail = FoodScanResult.fromJson(legacy);
    final summary = FoodScanResult.fromIndexSummaryJson(legacy);
    expect(detail.storageOrigin, 'imported');
    expect(summary.storageOrigin, 'imported');
    expect(FoodScanResult.fromJson(detail.toJson()).isDeviceOnly, isTrue);
  });

  test('genuine Local analysis is device only without being an imported backup', () {
    final local = FoodScanResult(
      scanId: id,
      productName: 'Oats',
      scannedAt: at,
      analysisEngine: 'local',
      storageOrigin: 'device',
    );
    expect(local.isLocalImport, isFalse);
    expect(FoodScanResult.fromIndexSummaryJson(local.toIndexSummaryJson()).storageOrigin, 'device');
    expect(FoodScanResult.fromJson(local.toJson()).isDeviceOnly, isTrue);
  });

  test('legacy cloud record remains remote', () {
    final cloud = FoodScanResult.fromJson({'scanId': id, 'productName': 'Oats', 'scannedAt': at.toIso8601String()});
    expect(cloud.storageOrigin, 'remote');
    expect(cloud.isDeviceOnly, isFalse);
  });
}
