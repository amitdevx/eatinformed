import 'package:eatinformed/models/food_contracts.dart';
import 'package:eatinformed/screens/food_result_screen.dart';
import 'package:eatinformed/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a scan without allergy evidence does not claim a personal match check', (tester) async {
    final result = FoodScanResult(
      scanId: 'result-without-evidence',
      productName: 'Example food',
      ingredients: const ['Oats'],
      scannedAt: DateTime(2026, 12, 1),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: FoodResultScreen(result: result),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No match to your saved allergy preferences', skipOffstage: false),
      findsNothing,
    );
    expect(find.textContaining('Check the original packaging', skipOffstage: false), findsWidgets);
  });
}
