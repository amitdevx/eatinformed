import 'package:eatinformed/models/food_contracts.dart';

class FoodTestFixtures {
  /// Inject standard sample fixture for tests / previews
  static final FoodScanResult sampleCleanOats = FoodScanResult(
    scanId: 'fixture-oats-101',
    productName: 'Organic Rolled Oats',
    brand: 'Pure Harvest',
    ingredients: ['100% Whole Grain Rolled Oats'],
    additives: const [],
    warnings: const [],
    nutrition: const {
      'Serving Size': '40g',
      'Calories': '150 kcal',
      'Total Fat': '3g',
      'Carbohydrates': '27g',
      'Fiber': '4g',
      'Sugars': '1g',
      'Protein': '5g',
      'Sodium': '0mg',
    },
    novaGroup: 1,
    healthRating: 'A',
    isFixture: true,
    scannedAt: DateTime.now().subtract(const Duration(minutes: 15)),
  );

  static final FoodScanResult sampleAllergenCereal = FoodScanResult(
    scanId: 'fixture-cereal-202',
    productName: 'Crunchy Nut Granola',
    brand: 'Morning Crunch',
    ingredients: [
      'Rolled Oats',
      'Sugar',
      'Palm Oil',
      'Roasted Peanuts (8%)',
      'Almonds (4%)',
      'High-Fructose Corn Syrup',
      'Soy Lecithin',
      'Allura Red (E129)',
      'Natural Flavouring',
    ],
    additives: const ['E129 (Allura Red)', 'Soy Lecithin (E322)'],
    warnings: const [
      'Contains Peanuts',
      'Contains Tree Nuts (Almonds)',
      'Contains Soy',
      'Artificial Food Dye Detected (E129)',
    ],
    nutrition: const {
      'Serving Size': '50g',
      'Calories': '230 kcal',
      'Total Fat': '11g',
      'Carbohydrates': '28g',
      'Fiber': '3g',
      'Sugars': '12g',
      'Protein': '6g',
      'Sodium': '85mg',
    },
    novaGroup: 4,
    healthRating: 'D',
    isFixture: true,
    scannedAt: DateTime.now().subtract(const Duration(hours: 2)),
  );
}
