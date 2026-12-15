import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/services/hybrid_result_merge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final time = DateTime.utc(2026, 12, 14);
  final local = FoodScanResult(
    scanId: List.filled(64, 'a').join(),
    productName: 'Observed label',
    ingredients: const ['Milk'],
    scannedAt: time,
    analysisEngine: 'local',
    storageOrigin: 'device',
    imagePath: '/owner/local.jpg',
    labelDetails: const {'version': 2, 'ocrLines': [{'text': 'Ingredients: Milk'}]},
  );

  test('cloud enhancement retains local identity and photographed evidence', () {
    final cloud = FoodScanResult(
      scanId: List.filled(64, 'b').join(),
      productName: 'Cloud analysis',
      scannedAt: time.add(const Duration(minutes: 1)),
      nutrition: const {'energy': '100 kcal'},
      labelDetails: const {'version': 2, 'nutritionTables': []},
    );
    final merged = mergeHybridResult(local, cloud);
    expect(merged.scanId, local.scanId);
    expect(merged.remoteScanId, cloud.scanId);
    expect(merged.imagePath, local.imagePath);
    expect(merged.storageOrigin, 'device');
    expect(merged.analysisEngine, 'hybrid');
    expect(merged.ingredients, ['Milk']);
    expect((merged.labelDetails?['localObservedEvidence'] as Map)['ocrLines'], isNotEmpty);
  });

  test('failure status does not erase local evidence', () {
    final retained = withHybridStatus(local, 'quota_unavailable', nextAvailableAt: 1234);
    expect(retained.remoteScanId, isNull);
    expect(retained.labelDetails?['hybridNextAvailableAt'], 1234);
    expect(retained.labelDetails?['ocrLines'], isNotEmpty);
  });

  test('cloud gaps preserve printed local nutrition and allergy evidence', () {
    final observed = local.copyWith(
      warnings: const ['Printed label mentions milk.'],
      containsStatements: const ['Milk'],
      allergenEvidenceStatus: 'partial',
      labelDetails: const {
        'nutritionTables': [{'id': 't1', 'rows': [{'name': 'Energy'}]}],
        'ocrLines': [{'text': 'Contains: Milk'}],
      },
    );
    final cloud = FoodScanResult(scanId: 'b' * 64, productName: 'Cloud product',
        scannedAt: time, labelDetails: const {'nutritionTables': []});
    final merged = mergeHybridResult(observed, cloud);
    expect(merged.containsStatements, ['Milk']);
    expect(merged.warnings, contains('Printed label mentions milk.'));
    expect(merged.labelDetails?['nutritionTables'], isNotEmpty);
    expect((merged.labelDetails?['fieldProvenance'] as Map)['local'], contains('nutrition'));
  });

  test('hybrid asks for cloud help only when local evidence has a useful gap', () {
    expect(hasUsefulHybridGap(local), isFalse);
    expect(hasUsefulHybridGap(local.copyWith(labelDetails: const {
      'ocrLines': [{'text': 'Ingredients: Milk'}],
      'coverage': {'ingredients': 'partial', 'nutrition': 'complete', 'allergens': 'complete'},
    })), isFalse);
    expect(hasUsefulHybridGap(local.copyWith(labelDetails: const {
      'ocrLines': [{'text': 'Ingredients: Milk'}],
      'coverage': {'ingredients': 'partial', 'nutrition': 'not_assessed', 'allergens': 'not_assessed'},
    })), isFalse);
    expect(hasUsefulHybridGap(local.copyWith(labelDetails: const {
      'ocrLines': [{'text': 'Nutrition information'}, {'text': 'Protein ??'}],
      'coverage': {'ingredients': 'partial', 'nutrition': 'unreadable'},
    })), isTrue);
    expect(hasUsefulHybridGap(local.copyWith(labelDetails: const {
      'coverage': {'ingredients': 'complete', 'nutrition': 'complete', 'allergens': 'complete'},
    })), isFalse);
  });

  test('conflicting barcode and measurement basis quarantine cloud fields', () {
    final photographed = local.copyWith(labelDetails: const {
      'identity': {'barcodeRaw': '0000360054002'},
      'nutritionTables': [{'state': 'as_sold', 'columns': [{'basis': 'per100g'}]}],
      'ocrLines': [{'text': 'Per 100 g'}],
    });
    final conflicting = FoodScanResult(
      scanId: 'b' * 64, productName: 'Other product', scannedAt: time,
      nutrition: const {'energy': '999 kcal'},
      labelDetails: const {
        'identity': {'barcodeRaw': '0000000012345'},
        'nutritionTables': [{'state': 'as_prepared', 'columns': [{'basis': 'serving'}]}],
      },
    );
    final result = mergeHybridResult(photographed, conflicting);
    expect(result.productName, photographed.productName);
    expect(result.ingredients, photographed.ingredients);
    expect(result.nutrition, photographed.nutrition);
    expect(result.labelDetails?['hybridStatus'], 'conflict_review');
    expect(result.remoteScanId, conflicting.scanId);
  });

  test('conflicting serving sizes cannot share nutrition', () {
    Map<String, dynamic> serving(String size) => {
      'servingDefinitions': [{'id': 's1', 'metricRaw': size}],
      'nutritionTables': [{'columns': [{'basis': 'serving', 'servingId': 's1'}]}],
    };
    final cloud = FoodScanResult(scanId: 'b' * 64,
        productName: local.productName, scannedAt: time, labelDetails: serving('50 g'));
    final result = mergeHybridResult(local.copyWith(labelDetails: serving('25 g')), cloud);
    expect(result.labelDetails?['hybridStatus'], 'conflict_review');
    expect(result.labelDetails?['servingDefinitions'][0]['metricRaw'], '25 g');
  });
}
