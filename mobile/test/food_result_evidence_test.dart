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

  test('R3-013/R3-014: curly brace compound ingredients stay grouped and preference warnings dedupe per category', () {
    final structured = FoodResultScreen.parseStructuredIngredients([
      'Candied Fruit And Nut (24%^)\n{Candied Cranberry (15%), Almonds (9%)}, Sugar',
    ]);
    expect(structured, [
      'Candied Fruit And Nut (24%^) {Candied Cranberry (15%), Almonds (9%)}',
      'Sugar',
    ]);

    final notes = FoodResultScreen.distinctNotes([
      'Your Wheat preference: possible ingredient match (wheat). Check the label and manufacturer; this is not an allergy-safety assessment.',
      'Your wheat preference: possible ingredient match (wheat flour). Check the label and manufacturer; this is not an allergy-safety assessment.',
      'A contains statement mentions your Wheat preference (wheat). Check the package.',
      'A may-contain or cross-contact statement mentions your Wheat preference (wheat). Check the package.',
    ]);
    expect(notes, hasLength(3));
    expect(notes[0], contains('wheat, wheat flour'));
    expect(notes[1], contains('contains statement'));
    expect(notes[2], contains('may-contain'));
  });
}
