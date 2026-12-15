import 'package:eatinformed/services/label_vision.dart';
import 'package:eatinformed/services/label_intelligence.dart';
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

  test('section heading alone cannot produce an unidentified-label result', () {
    const vision = LabelVisionResult(
      lines: [ObservedLabelLine('Nutrition facts', 0, 0, null, null, null, null)],
      barcodes: [],
      ocrAvailable: true,
      barcodeAvailable: true,
    );
    expect(() => LocalLabelAnalyzer.fromEvidence(vision), throwsFormatException);
  });

  test('exact barcode catalog match is labeled as a reference without OCR fields', () {
    const vision = LabelVisionResult(
      lines: [],
      barcodes: [ObservedBarcode('0000360054002', 32)],
      ocrAvailable: true,
      barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision, catalog: {
      'productName': 'Catalog oats', 'observedBarcode': '0000360054002',
    });
    expect(result.productName, 'Catalog oats');
    expect(result.labelDetails?['catalogReferenceOnly'], isTrue);
    expect(result.labelDetails?['coverage']['ingredients'], 'not_assessed');
    expect(result.labelDetails?['coverage']['nutrition'], 'not_assessed');
    expect(result.allergenEvidenceStatus, 'not_assessed');
  });

  test('ambiguous barcode candidate needs other observed label evidence', () {
    const vision = LabelVisionResult(
      lines: [ObservedLabelLine('Ingredients: oats', 0, 0, null, null, null, null)],
      barcodes: [ObservedBarcode('0000360054002', 32)],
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

  test('nested printed groups stay intact and matched barcode is the identity', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: Oats, filling (Milk, Cocoa), Salt', 0, 0, null, null, null, null),
        ObservedLabelLine('Contains: Milk (whey, casein); Soy', 0, 1, null, null, null, null),
      ],
      barcodes: [ObservedBarcode('0000000012345', 32), ObservedBarcode('0000360054002', 32)],
      ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision,
      matchedBarcode: '0000360054002',
      catalog: {'productName': 'Catalog oats'},
    );
    expect(result.ingredients, ['Oats', 'filling (Milk, Cocoa)', 'Salt']);
    expect(result.containsStatements, ['Milk (whey, casein)', 'Soy']);
    expect(result.labelDetails?['identity']['barcodeRaw'], '0000360054002');
    expect(result.labelDetails?['identity']['barcodesObserved'],
      ['0000000012345', '0000360054002']);
    expect(() => LocalLabelAnalyzer.fromEvidence(vision,
      matchedBarcode: '0000000000000', catalog: {'productName': 'Wrong product'}),
      throwsArgumentError);
  });

  test('ingredient extraction stops before an adjacent address column', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: Oats, Milk', 0, 0, 0, 0, 150, 18),
        ObservedLabelLine('World Trade Centre, New Delhi - 110 001', 1, 0, 200, 20, 400, 38),
        ObservedLabelLine('Manufacturer Address', 1, 1, 200, 40, 400, 58),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision);
    expect(result.ingredients, ['Oats', 'Milk']);
    expect(result.labelDetails?['ingredientsRaw'], 'Oats, Milk');
    expect(result.labelDetails?['ocrLines'], hasLength(3));
  });

  test('mixed-column ingredients cannot become percentages or allergen evidence', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: Mixed spices (35.6%), World Trade Centre, New Delhi - 110 001', 0, 0, 0, 0, 400, 18),
        ObservedLabelLine('Contains: Milk', 1, 0, 0, 40, 150, 58),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision);
    expect(result.ingredients, isEmpty);
    expect(result.labelDetails?['coverage']['ingredients'], 'unreadable');
    expect(result.containsStatements, ['Milk']);
    expect(result.labelDetails?['ocrLines'], hasLength(2));
  });

  test('nearby unrelated columns and by-line metadata are not ingredients', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: Oats, Milk,', 0, 0, 0, 0, 150, 18),
        ObservedLabelLine('Cocoa', 0, 1, 0, 20, 90, 38),
        ObservedLabelLine('Customer information', 1, 0, 200, 40, 400, 58),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    expect(LocalLabelAnalyzer.fromEvidence(vision).ingredients, ['Oats', 'Milk', 'Cocoa']);
    const byLine = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: Salt', 0, 0, null, null, null, null),
        ObservedLabelLine('by: Manufacturer', 0, 1, null, null, null, null),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    expect(LocalLabelAnalyzer.fromEvidence(byLine).ingredients, ['Salt']);
  });

  test('incomplete brackets must not suppress observed allergen text', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Contains: Milk (whey, casein', 0, 0, null, null, null, null),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision, allergies: const ['Milk']);
    expect(result.containsStatements, ['Milk (whey, casein']);
    expect(result.warnings, isNotEmpty);
  });

  test('an unfinished nested ingredient is retained only as raw evidence', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Ingredients: Salt, filling (Milk, Cocoa', 0, 0, null, null, null, null),
        ObservedLabelLine('Manufacturer Address', 0, 1, null, null, null, null),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision);
    expect(result.ingredients, ['Salt']);
    expect(result.labelDetails?['ingredientsRaw'], 'Salt, filling (Milk, Cocoa');
    expect(result.labelDetails?['ingredientTreeFromObservedList'], isTrue);
    final parsed = ParsedLabelDetails.fromResult(result);
    expect(parsed.ingredientTree.nodes, hasLength(1));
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

  test('nutrition geometry stays in observed units and basis with cell provenance', () {
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine('Per 100 g', 0, 0, 110, 0, 195, 16),
        ObservedLabelLine('Per serving', 0, 1, 215, 0, 300, 16),
        ObservedLabelLine('Energy', 1, 0, 0, 30, 80, 46),
        ObservedLabelLine('240 kcal', 1, 1, 110, 30, 195, 46),
        ObservedLabelLine('120 kcal', 1, 2, 215, 30, 300, 46),
        ObservedLabelLine('Protein', 2, 0, 0, 56, 80, 72),
        ObservedLabelLine('8 g', 2, 1, 110, 56, 195, 72),
        ObservedLabelLine('4 g', 2, 2, 215, 56, 300, 72),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision);
    final table = (result.labelDetails?['nutritionTables'] as List).single as Map;
    expect((table['columns'] as List).map((column) => (column as Map)['basis']), ['per100g', 'serving']);
    expect((table['rows'] as List).first['cells'], {'c1': '240 kcal', 'c2': '120 kcal'});
    final provenance = result.labelDetails?['nutritionCellProvenance'] as Map;
    expect(provenance['n1'], {'c1': 'observed_label', 'c2': 'observed_label'});
    expect(result.nutrition, isEmpty); // The shared calculator interprets the structured V2 table.
  });

  test('split OCR columns preserve the unedited source and separate claims', () {
    const original = 'Ingredients: Spices (35.6%) (Cumin, World Trade Centre';
    const vision = LabelVisionResult(
      lines: [
        ObservedLabelLine(original, 0, 0, 0, 0, 500, 18, fragments: [
          ObservedLabelLine('Ingredients: Spices (35.6%) (Cumin,', 0, 0, 0, 0, 260, 18),
          ObservedLabelLine('World Trade Centre', 0, 0, 330, 0, 500, 18),
        ]),
        ObservedLabelLine('Coriander), Thickener (508). May contain Wheat,', 0, 1, 0, 20, 260, 38),
        ObservedLabelLine('Milk, Mustard and Soy. Spice content above 25%', 0, 2, 0, 40, 260, 58),
      ],
      barcodes: [], ocrAvailable: true, barcodeAvailable: true,
    );
    final result = LocalLabelAnalyzer.fromEvidence(vision);
    expect(result.ingredients, ['Spices (35.6%) (Cumin, Coriander)', 'Thickener (508)']);
    expect(result.additives, ['508']);
    expect(result.mayContainStatements, ['Wheat', 'Milk', 'Mustard and Soy']);
    expect(result.labelDetails?['ocrLines'][0]['text'], original);
    final tree = ParsedLabelDetails.fromResult(result).ingredientTree;
    expect(tree.nodes.first.children.map((node) => node.name), ['Cumin', 'Coriander']);
    expect(tree.donutEligible, isFalse);
  });

  test('cloud ingredient text keeps raw claims out of the structured composition', () {
    const raw = 'Spices (35.6%), Salt. May Contain Wheat, Milk. Spice content above 25%, Salt content above 5%';
    final tree = LabelIntelligenceEngine.buildIngredientTree(ingredientsRaw: raw, basisHint: 'product');
    expect(tree.nodes.map((n) => n.name), ['Spices', 'Salt']);
    expect(tree.donutEligible, isFalse);
    expect(tree.rawText, raw);
  });
}
