import 'package:eatinformed/services/label_vision.dart';
import 'package:eatinformed/services/local_label_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('observed ingredients and catalog identity retain separate provenance', () {
    const vision = LabelVisionResult(
      lines: [ObservedLabelLine('Ingredients: Oats, Milk', 0, 0, 2, 4, 150, 20)],
      barcodes: [ObservedBarcode('0000360054002', 32)],
      ocrAvailable: true,
      barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision, catalog: {
      'productName': 'Catalog oats',
      'requiresReview': true,
      'observedBarcode': '0000360054002',
    });
    expect(result.ingredients, ['Oats', 'Milk']);
    expect(result.productName, 'Catalog oats');
    expect(result.nutrition, isEmpty);
    expect(result.allergenEvidenceStatus, 'not_assessed');
    expect(result.labelDetails?['catalogReferenceOnly'], isTrue);
    expect(result.labelDetails?['catalogReviewRequired'], isTrue);
    expect(result.isDeviceOnly, isTrue);
    expect(result.isLocalImport, isFalse);
    expect(result.scanId, matches(RegExp(r'^[a-f0-9]{64}$')));
  });

  test('ambiguous catalog candidates do not name the product', () {
    const vision = LabelVisionResult(
      lines: [ObservedLabelLine('Nutrition facts', 0, 0, null, null, null, null)],
      barcodes: [],
      ocrAvailable: true,
      barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision, catalog: {
      'productName': 'Unverified candidate', 'ambiguous': true,
    });
    expect(result.productName, 'Unidentified label');
    expect(result.healthRating, isNull);
  });

  test('nearby ingredient lines stop at the next declared section', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients:', 0, 0, 0, 0, 100, 18),
        ObservedLabelLine('Oats, whey,', 0, 1, 0, 20, 120, 38),
        ObservedLabelLine('cocoa', 0, 2, 0, 40, 80, 58),
        ObservedLabelLine('Contains: Milk', 0, 3, 0, 60, 130, 78),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision, allergies: const ['Milk']);
    expect(result.ingredients, ['Oats', 'whey', 'cocoa']);
    expect(result.labelDetails?['ingredientsRaw'], 'Oats, whey, cocoa');
    expect(result.warnings, hasLength(2));
  });

  test('printed allergen statements remain partial observations', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: oats, E 330', 0, 0, null, null, null, null),
        ObservedLabelLine('Contains: Milk; Soy', 0, 1, null, null, null, null),
        ObservedLabelLine('May contain: Peanuts', 0, 2, null, null, null, null),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision, allergies: const ['Milk', 'Peanuts'], aliasCandidates: [
      {'observed': 'oats', 'candidates': [
        {'name': 'oats', 'matchStatus': 'exact_candidate'}
      ]},
    ]);
    expect(result.containsStatements, ['Milk', 'Soy']);
    expect(result.mayContainStatements, ['Peanuts']);
    expect(result.allergenEvidenceStatus, 'partial');
    expect(result.warnings, hasLength(2));
    expect(result.labelDetails?['preferenceMatches'], hasLength(2));
    expect(result.labelDetails?['ingredientAliasCandidates'], isNotEmpty);
    expect(result.healthRating, isNull);
  });
}
