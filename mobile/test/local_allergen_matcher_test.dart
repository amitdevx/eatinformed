import 'package:eatinformed/services/local_allergen_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps ingredient, contains and may-contain evidence distinct', () {
    final matches = LocalAllergenMatcher.match(
      ingredients: ['whey protein', 'soy lecithin'],
      contains: ['Milk'],
      mayContain: ['Peanuts'],
      preferences: ['Milk', 'Soy', 'Peanuts'],
    );
    expect(matches.map((m) => '${m.key}:${m.category}'), [
      'milk:ingredient', 'milk:contains', 'soy:ingredient', 'peanut:may_contain',
    ]);
    expect(matches.every((m) => m.toJson()['source'] == 'observed_label'), isTrue);
  });

  test('matches whole phrases within one observation and never infers absence', () {
    final matches = LocalAllergenMatcher.match(
      ingredients: ['peanut shell', 'milkweed', 'tree', 'nuts'],
      preferences: ['Milk', 'Tree Nuts', 'custom allergen'],
    );
    expect(matches, isEmpty);
    final custom = LocalAllergenMatcher.match(
      ingredients: ['custom allergen extract'],
      preferences: ['custom allergen'],
    );
    expect(custom.single.category, 'ingredient');
    expect(custom.single.message, contains('possible ingredient match'));
  });
}
