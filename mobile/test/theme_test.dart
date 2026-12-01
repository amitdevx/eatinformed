import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eatinformed/l10n/l10n.dart';
import 'package:eatinformed/services/local_store.dart';
import 'package:eatinformed/state/fit_state.dart';
import 'package:eatinformed/theme/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('light theme belongs to the same family as dark', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Store.instance.init();
      fit.resetAllData();
      fit.onboarded = true;
      setAppLanguage('en');
    });

    double lin(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    double lum(Color c) => 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    double contrast(Color a, Color b) {
      final la = lum(a), lb = lum(b);
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    double warmth(Color c) => (c.r - c.b) * 255;

    test('light neutrals are warm, not cold grey', () {
      for (final c in [AppColors.light.bg, AppColors.light.bgRaised2, AppColors.light.border]) {
        expect(warmth(c), greaterThan(6), reason: 'neutro frío: $c');
      }
    });

    test('every text colour on light is actually readable', () {
      final bg = AppColors.light.bg;
      expect(contrast(bg, AppColors.light.text), greaterThan(7), reason: 'principal, AAA');
      expect(contrast(bg, AppColors.light.textSecondary), greaterThan(4.5), reason: 'secundario, AA');

      expect(contrast(bg, AppColors.light.textTertiary), greaterThan(3), reason: 'terciario');
    });

    test('the light accent reads on bone', () {

      expect(contrast(AppColors.light.bg, AppColors.light.accent), greaterThanOrEqualTo(4.5));
    });

    test('dark text stays readable too', () {
      final bg = AppColors.dark.bg;
      expect(contrast(bg, AppColors.dark.text), greaterThan(7));
      expect(contrast(bg, AppColors.dark.textSecondary), greaterThan(4.5));
    });

    test('action colour flips with the theme but keeps its contrast', () {
      expect(contrast(AppColors.dark.ember, AppColors.dark.onEmber), greaterThan(7));
      expect(contrast(AppColors.light.ember, AppColors.light.onEmber), greaterThan(7));
    });
  });
}
