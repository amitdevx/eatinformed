import 'package:eatinformed/services/label_vision.dart';
import 'package:eatinformed/services/local_nutrition_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const lines = <ObservedLabelLine>[
    ObservedLabelLine('Nutrition', 0, 0, 10, 10, 90, 26),
    ObservedLabelLine('Per 100 g', 0, 1, 120, 10, 205, 26),
    ObservedLabelLine('Per serving', 0, 2, 225, 10, 322, 26),
    ObservedLabelLine('Energy', 1, 0, 10, 44, 90, 60),
    ObservedLabelLine('240 kcal', 1, 1, 120, 44, 210, 60),
    ObservedLabelLine('120 kcal', 1, 2, 225, 44, 320, 60),
    ObservedLabelLine('Protein 8 g 4 g', 2, 0, 10, 76, 320, 92),
  ];

  test('uses printed columns and exact values from geometry', () {
    final parsed = LocalNutritionParser.parse(lines)!;
    final table = (parsed['nutritionTables'] as List).single as Map;
    expect((table['columns'] as List).map((e) => (e as Map)['basis']), ['per100g', 'serving']);
    final rows = table['rows'] as List;
    expect((rows.first as Map)['cells'], {'c1': '240 kcal', 'c2': '120 kcal'});
    expect((rows.last as Map)['cells'], {'c1': '8 g', 'c2': '4 g'});
  });

  test('does not invent a basis or missing quantities', () {
    expect(LocalNutritionParser.parse(lines.skip(2).toList()), isNull);
    final incomplete = [lines[1], lines[3], lines[4]];
    expect(LocalNutritionParser.parse(incomplete)?['nutritionTables'], isNotNull);
    final absent = [lines[1], lines[3]];
    expect(LocalNutritionParser.parse(absent), isNull);
  });

  test('does not assign daily-value percentages to amount columns', () {
    const withDailyValue = <ObservedLabelLine>[
      ObservedLabelLine('Per 100 g', 0, 0, 120, 10, 205, 26),
      ObservedLabelLine('Protein', 1, 0, 10, 44, 90, 60),
      ObservedLabelLine('8 g 16%', 1, 1, 120, 44, 210, 60),
    ];
    final parsed = LocalNutritionParser.parse(withDailyValue)!;
    final table = (parsed['nutritionTables'] as List).single as Map;
    final row = (table['rows'] as List).single as Map;
    expect(row['cells'], {'c1': '8 g'});
  });

  test('Every 100g heading and units on names remain bound to the printed row', () {
    final result = LocalNutritionParser.parse(const [
      ObservedLabelLine('Every 100g of seasoning contains', 0, 0, 10, 0, 260, 16),
      ObservedLabelLine('Energy (kcal)', 1, 0, 10, 20, 100, 36),
      ObservedLabelLine('210', 2, 0, 160, 23, 205, 39),
      ObservedLabelLine('Vitamin B9 (µg) 11.2', 1, 1, 10, 44, 205, 60),
      ObservedLabelLine('Sodium (mg) 4 g', 1, 2, 10, 64, 205, 80),
      ObservedLabelLine('Fat 150 g', 1, 3, 10, 84, 205, 100),
    ])!;
    expect(result['unreadableNutritionRows'], isTrue);
    final table = result['nutritionTables'][0];
    expect(table['columns'][0]['basis'], 'per100g');
    expect(table['rows'], hasLength(2));
    expect(table['rows'][0]['cells']['c1'], '210 kcal');
    expect(table['rows'][1]['cells']['c1'], '11.2 µg');
  });

  test('rejects a lone quantity displaced into an unrelated column', () {
    expect(LocalNutritionParser.parse([lines[1], lines[3], lines[5]]), isNull);
    expect(LocalNutritionParser.parse([...lines.take(5)]), isNull);
  });
}
