import 'dart:io';

import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/food_compare_screen.dart';
import 'package:eatinformed/screens/food_result_screen.dart';
import 'package:eatinformed/services/food_scan_service.dart';
import 'package:eatinformed/services/label_intelligence.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

FoodScanResult _syntheticCombinedResult() => FoodScanResult(
  scanId: 'c' * 64,
  productName: 'Oat & fruit cereal (demo)',
  brand: 'Demo Brand',
  ingredients: const [
    'Rolled oats (40%)',
    'candied fruit and nut (20%) {cranberry (12% of product), almonds (8% of product)}',
    'wheat (15%)',
    'sugar (10%)',
    'vegetable oil',
    'raising agent (INS 500ii)',
    'antioxidant (INS 320)',
  ],
  additives: const ['Sodium Hydrogen Carbonate', 'Butylated Hydroxyanisole (BHA)'],
  containsStatements: const ['Contains wheat and almonds.'],
  mayContainStatements: const ['May contain milk and soy.'],
  allergenEvidenceStatus: 'readable',
  servingSizeLabel: '40 g',
  scannedAt: DateTime(2026, 12, 6),
  labelDetails: {
    'version': 2,
    'promptVersion': 'v2.0.0',
    'revision': 1,
    'sourcePanels': [
      {
        'panelId': 'panel_demo',
        'panelType': 'primary',
        'revision': 1,
        'imageStorage': 'none',
        'coverage': {'ingredients': 'readable', 'nutrition': 'readable', 'allergens': 'readable'},
      },
    ],
    'coverage': {
      'ingredients': 'readable',
      'nutrition': 'readable',
      'allergens': 'readable',
      'identity': 'readable',
      'pack': 'readable',
      'metadata': 'readable',
    },
    'pack': {
      'netQuantityRaw': '200 g',
      'servingsPerContainerRaw': '5',
    },
    'servingDefinitions': [
      {'id': 's1', 'raw': 'Serving size 40 g', 'metricRaw': '40 g', 'servingsPerContainerRaw': '5'},
    ],
    'ingredientsRaw':
        'Rolled oats (40%), candied fruit and nut (20%) {cranberry (12% of product), almonds (8% of product)}, wheat (15%), sugar (10%), vegetable oil, raising agent (INS 500ii), antioxidant (INS 320). Percentages are by final product mass.',
    'ingredientTree': {
      'basis': 'product',
      'basisVerified': true,
      'footnotesResolved': true,
      'donutEligible': true,
      'declaredTopLevelSum': 85,
      'unspecifiedResidual': 15,
    },
    'nutritionTables': [
      {
        'id': 't1',
        'state': 'as_sold',
        'columns': [
          {'id': 'c1', 'rawHeader': 'Per 100 g', 'basis': 'per100g', 'kind': 'amount'},
          {'id': 'c2', 'rawHeader': 'Per serving', 'basis': 'serving', 'kind': 'amount'},
          {'id': 'c3', 'rawHeader': '% RDA per serving', 'basis': 'serving', 'kind': 'reference_percent', 'reference': 'RDA'},
        ],
        'rows': [
          {'id': 'r1', 'name': 'Energy', 'unitRaw': 'kcal', 'cells': {'c1': '420 kcal', 'c2': '168 kcal', 'c3': '8.4%'}},
          {'id': 'r2', 'name': 'Protein', 'unitRaw': 'g', 'cells': {'c1': '10 g', 'c2': '4 g', 'c3': null}},
          {'id': 'r3', 'name': 'Total fat', 'unitRaw': 'g', 'cells': {'c1': '12 g', 'c2': '4.8 g', 'c3': '7.2%'}},
          {'id': 'r4', 'name': 'Sodium', 'unitRaw': 'mg', 'cells': {'c1': '320 mg', 'c2': '128 mg', 'c3': '6.4%'}},
        ],
        'footnotes': ['Illustrative printed adult reference percentages per serving; no personalized target.'],
      },
    ],
    'metadataNormalized': {
      'storage': 'Store in a cool, dry place.',
      'batch': 'DEMO-01',
    },
    'completeness': {
      'overallStatus': 'success',
      'readableSections': ['ingredients', 'nutrition', 'allergens'],
      'partialSections': <String>[],
      'missingSections': <String>[],
      'missingNutritionPanel': false,
      'missingIngredients': false,
    },
  },
);

FoodScanResult _cerealUnresolvedResult() => FoodScanResult(
  scanId: 'd' * 64,
  productName: 'Cereal label (reference)',
  ingredients: const [
    'Rolled oats (25.1%)',
    'Candied fruit and nut (24%^) {Candied cranberry (15%), Almonds (9%)}',
    'Sugar',
    'Raising agent (INS 500ii)',
    'Antioxidant (INS 320)',
  ],
  containsStatements: const ['Contains: Wheat, Barley, Oats & Almonds'],
  mayContainStatements: const ['May contain: Soy & Milk'],
  allergenEvidenceStatus: 'readable',
  scannedAt: DateTime(2026, 12, 6),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await Store.instance.init();
    fit.setLanguage('en');
    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'v2-test-owner', isGuest: true));
    await FoodScanService.ensureAdditiveCatalogLoaded();
  });

  test('LI-03/LI-04: Dart LabelIntelligenceEngine calculation cases & uncertainty rules match backend', () {
    // calculation_cases.json cases
    expect(
      LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('420 kcal'), 100, 40).value,
      168,
    );
    expect(
      LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('420 kcal'), 100, 200).value,
      840,
    );
    expect(
      LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('320 mg'), 100, 40).value,
      128,
    );
    expect(
      LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('11 g'), 100, 250).value,
      27.5,
    );
    expect(
      LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('7 g'), 1, 2).value,
      14,
    );
    final ineq = LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('<0.1 g'), 100, 40);
    expect(ineq.qualifier, LabelValueQualifier.lessThan);
    expect(ineq.value, 0.04);
    final explicitZero = LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('0 g'), 100, 40);
    expect(explicitZero.qualifier, LabelValueQualifier.exact);
    expect(explicitZero.value, 0);

    // Trace never becomes 0; mass to volume blocked without density; as_sold vs as_prepared blocked
    final trace = LabelIntelligenceEngine.scaleQuantity(LabelIntelligenceEngine.parseCellQuantity('Trace'), 100, 40);
    expect(trace.value, isNull);
    expect(trace.formatted, 'Trace');

    final m2v = LabelIntelligenceEngine.scaleQuantity(
      LabelIntelligenceEngine.parseCellQuantity('10 g'),
      100,
      250,
      sourceUnit: 'g',
      targetUnit: 'mL',
    );
    expect(m2v.allowed, isFalse);

    final mixPrep = LabelIntelligenceEngine.scaleQuantity(
      LabelIntelligenceEngine.parseCellQuantity('450 kcal'),
      100,
      100,
      sourcePrepState: LabelPrepState.asSold,
      targetPrepState: LabelPrepState.asPrepared,
    );
    expect(mixPrep.allowed, isFalse);
  });

  testWidgets('LI-01/03/06/13: Synthetic combined renders eligible donut, serving calc (168/840 kcal), and accessible table without overflow across themes/320dp/RTL/reduced motion', (
    tester,
  ) async {
    final result = _syntheticCombinedResult();

    for (final cfg in [
      (size: const Size(320, 740), scale: 1.6, theme: AppTheme.dark, lang: 'en', reduce: true),
      (size: const Size(390, 844), scale: 1.0, theme: AppTheme.light, lang: 'en', reduce: false),
      (size: const Size(360, 800), scale: 1.3, theme: AppTheme.amoled, lang: 'ar', reduce: true),
    ]) {
      fit.setLanguage(cfg.lang);
      tester.view.physicalSize = cfg.size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: cfg.size,
            textScaler: TextScaler.linear(cfg.scale),
            disableAnimations: cfg.reduce,
          ),
          child: Directionality(
            textDirection: cfg.lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: MaterialApp(
              theme: cfg.theme,
              locale: localeOf(cfg.lang),
              home: FoodResultScreen(result: result),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'No overflow for ${cfg.size} scale=${cfg.scale} ${cfg.lang}');
      expect(find.text('85%'), findsWidgets);
      expect(find.textContaining('Rolled oats'), findsWidgets);
    }

    fit.setLanguage('en');

    // Interactive offline serving calculator (Full pack -> 840 kcal)
    final fullPack = find.text('Full pack');
    await tester.ensureVisible(fullPack);
    await tester.pumpAndSettle();
    await tester.tap(fullPack);
    await tester.pumpAndSettle();
    expect(find.textContaining('840 kcal'), findsWidgets);

    // Cereal fixture with 24%^ keeps donut hidden cleanly
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: FoodResultScreen(result: _cerealUnresolvedResult()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Composition donut hidden'), findsOneWidget);
    expect(find.text('24%^'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('R15/R16: manual corrections and annotations remain owner-scoped without mutating original extraction', () async {
    final res = _cerealUnresolvedResult();
    FoodRepository.instance.saveUserNote(res.scanId, 'Check almond brand');
    FoodRepository.instance.saveManualCorrection(res, productName: 'Verified Cereal Box');
    var ann = FoodRepository.instance.annotationFor(res.scanId);
    expect(ann.userNote, 'Check almond brand');
    expect(ann.correctedProductName, 'Verified Cereal Box');
    expect(res.productName, 'Cereal label (reference)');
    expect(ann.correctionHistory, isNotEmpty);

    FoodRepository.instance.revertManualCorrections(res.scanId);
    ann = FoodRepository.instance.annotationFor(res.scanId);
    expect(ann.hasCorrections, isFalse);

    await FoodRepository.instance.setAccount(const FoodAccount(uid: 'other-user', isGuest: false));
    expect(FoodRepository.instance.annotationFor(res.scanId).userNote, isEmpty);
  });

  testWidgets('R17: FoodCompareScreen compares compatible per100g values and blocks dry vs prepared', (tester) async {
    final dry = _syntheticCombinedResult();
    final comparable = FoodScanResult(
      scanId: 'e' * 64,
      productName: 'Cereal B',
      scannedAt: DateTime(2026, 12, 6),
      labelDetails: {
        'version': 2,
        'nutritionTables': [
          {
            'id': 't1',
            'state': 'as_sold',
            'columns': [
              {'id': 'c1', 'rawHeader': 'Per 100 g', 'basis': 'per100g', 'kind': 'amount'},
            ],
            'rows': [
              {'id': 'r1', 'name': 'Energy', 'unitRaw': 'kcal', 'cells': {'c1': '360 kcal'}},
            ],
          },
        ],
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: FoodCompareScreen(primaryScan: dry, candidatesOverride: [comparable]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Comparable basis: Per 100 g'), findsOneWidget);
    expect(find.text('360 kcal'), findsOneWidget);

    final prepared = comparable.copyWith(
      labelDetails: {
        'version': 2,
        'nutritionTables': [
          {
            'id': 't1',
            'state': 'as_prepared',
            'columns': [
              {'id': 'c1', 'rawHeader': 'Per 100 g', 'basis': 'per100g', 'kind': 'amount'},
            ],
            'rows': [
              {'id': 'r1', 'name': 'Energy', 'unitRaw': 'kcal', 'cells': {'c1': '150 kcal'}},
            ],
          },
        ],
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: FoodCompareScreen(primaryScan: dry, candidatesOverride: [prepared]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Cannot compare an as-sold product against an as-prepared table'), findsOneWidget);
  });

  test('LI-11: enrichScanPanel updates revision cleanly and rejects late response on account switch', () async {
    final dir = Directory.systemTemp.createTempSync('eatinformed-enrich-test-');
    final photo = File('${dir.path}/panel2.jpg')
      ..writeAsBytesSync(img.encodeJpg(img.Image(width: 16, height: 16)));
    addTearDown(() {
      FoodScanService.instance.testEnrichHandler = null;
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    final base = _cerealUnresolvedResult();
    FoodRepository.instance.addScan(base);
    FoodScanService.instance.testEnrichHandler = (baseScanId, panelType, imageBase64, idempotencyKey) async => {
      'status': 'success',
      'scanId': baseScanId,
      'productName': base.productName,
      'ingredients': base.ingredients,
      'revision': 2,
      'labelDetails': {
        'version': 2,
        'revision': 2,
        'sourcePanels': [
          {'panelId': 'p1', 'panelType': 'primary', 'revision': 1, 'imageStorage': 'local_only'},
          {'panelId': 'p2', 'panelType': panelType, 'revision': 2, 'imageStorage': 'local_only'},
        ],
        'nutritionTables': [
          {
            'id': 't1',
            'state': 'as_sold',
            'columns': [
              {'id': 'c1', 'rawHeader': 'Per 100 g', 'basis': 'per100g', 'kind': 'amount'},
            ],
            'rows': [
              {'id': 'r1', 'name': 'Energy', 'unitRaw': 'kcal', 'cells': {'c1': '390 kcal'}},
            ],
          },
        ],
      },
    };

    final sub = await FoodScanService.instance.enrichScanPanel(
      photo,
      baseScanId: base.scanId,
      panelType: 'nutrition',
    );
    expect(sub.result.revision, 2);
    FoodRepository.instance.mergeHistoryDetail(sub.result);
    expect(FoodRepository.instance.scans.where((s) => s.scanId == base.scanId).length, 1);
    expect(FoodRepository.instance.scans.firstWhere((s) => s.scanId == base.scanId).revision, 2);

    // Late enrichment response after switching accounts is rejected cleanly
    FoodScanService.instance.testEnrichHandler = (baseScanId, panelType, imageBase64, idempotencyKey) async {
      await FoodRepository.instance.setAccount(const FoodAccount(uid: 'switched-mid-enrich', isGuest: false));
      return {'status': 'success', 'scanId': baseScanId};
    };
    await expectLater(
      FoodScanService.instance.enrichScanPanel(photo, baseScanId: base.scanId, panelType: 'nutrition'),
      throwsException,
    );

    // Prefixed pack phrases & VLM dummy "Nutrient" column stripping in Dart
    final netQty = LabelIntelligenceEngine.parsePackOrServingQuantity('Net quantity 200 g');
    expect(netQty.value, 200);
    expect(netQty.unit, 'g');
    expect(LabelIntelligenceEngine.parsePackOrServingQuantity('Servings per pack 5').value, 5);

    final withDummyHeader = FoodScanResult(
      scanId: 'f' * 64,
      productName: 'Merged Oat Cereal',
      ingredients: const ['Rolled oats (40%)'],
      allergenEvidenceStatus: 'readable',
      scannedAt: DateTime(2026, 12, 6),
      labelDetails: {
        'version': 2,
        'pack': {'netQuantityRaw': 'Net quantity 200 g', 'servingsPerContainerRaw': 'Servings per pack 5'},
        'nutritionTables': [
          {
            'id': 't1',
            'state': 'as_sold',
            'columns': [
              {'id': 'c1', 'rawHeader': 'Nutrient', 'basis': 'other', 'kind': 'amount'},
              {'id': 'c2', 'rawHeader': 'Per 100 g', 'basis': 'per100g', 'kind': 'amount'},
            ],
            'rows': [
              {'id': 'r1', 'name': 'Energy', 'unitRaw': 'kcal', 'cells': {'c1': null, 'c2': '420 kcal'}},
            ],
          },
        ],
      },
    );
    final parsedDummy = ParsedLabelDetails.fromResult(withDummyHeader);
    expect(parsedDummy.nutritionTables.first.columns.map((c) => c.rawHeader).toList(), ['Per 100 g']);
  });
}
