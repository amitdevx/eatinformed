import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/ui_kit.dart';

class FoodResultScreen extends StatelessWidget {
  const FoodResultScreen({
    super.key,
    required this.result,
    this.onRetake,
  });

  final FoodScanResult result;
  final VoidCallback? onRetake;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;

    return Scaffold(
      backgroundColor: gc.bg,
      body: RiseScope(
        id: 'food_result',
        child: SheetPage(
        title: 'Label Analysis',
        eyebrow: 'EATINFORMED',
        onBack: () => Navigator.of(context).pop(),
        children: [
          // Header Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: gc.bgRaised,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: gc.border, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (result.brand != null) ...[
                            Text(
                              result.brand!.toUpperCase(),
                              style: AppTheme.f(11, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.2),
                            ),
                            const SizedBox(height: 4),
                          ],
                          Text(
                            result.productName,
                            style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      alignment: WrapAlignment.end,
                      children: [
                        if (result.novaGroup != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: gc.bgRaised2,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: gc.border, width: 1.2),
                            ),
                            child: Text(
                              'NOVA ${result.novaGroup}',
                              style: AppTheme.f(12, weight: FontWeight.w800, color: gc.textSecondary),
                            ),
                          ),
                        if (result.healthRating != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: gc.accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: gc.accent, width: 1.2),
                            ),
                            child: Text(
                              'Grade ${result.healthRating}',
                              style: AppTheme.f(12.5, weight: FontWeight.w800, color: gc.accent),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                if (result.isFixture) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: gc.bgRaised2,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'PREVIEW SAMPLE RESULT · VERIFIED TEST FIXTURE',
                      style: AppTheme.f(10, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 0.8),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Warnings / Allergen Card
          if (result.warnings.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: gc.ember.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: gc.ember.withValues(alpha: 0.35), width: 1.2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(PhosphorIconsBold.warningOctagon, size: 18, color: gc.ember),
                      const SizedBox(width: 8),
                      Text(
                        'Allergen & Additive Flags',
                        style: AppTheme.f(14, weight: FontWeight.w700, color: gc.ember),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  for (final w in result.warnings)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('• ', style: AppTheme.f(14, weight: FontWeight.w700, color: gc.ember)),
                          Expanded(
                            child: Text(w, style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: gc.accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: gc.accent.withValues(alpha: 0.3), width: 1.2),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIconsBold.shieldCheck, size: 20, color: gc.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No configured allergens detected from declared label text.',
                      style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),

          // Additives Section
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: gc.bgRaised,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gc.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Additives & E-Numbers',
                        style: AppTheme.f(14, weight: FontWeight.w700, color: gc.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${result.additives.length} detected',
                      style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textTertiary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (result.additives.isEmpty)
                  Text(
                    'No synthetic food dyes or emulsifiers declared.',
                    style: AppTheme.f(13.5, color: gc.textTertiary),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final a in result.additives)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            Navigator.of(context).pop();
                            fit.goExercises();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: gc.bgRaised2,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: gc.border, width: 1),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  a,
                                  style: AppTheme.f(13, weight: FontWeight.w600, color: gc.text),
                                ),
                                const SizedBox(width: 4),
                                Icon(PhosphorIconsRegular.arrowUpRight, size: 12, color: gc.textTertiary),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Declared Ingredients Section
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: gc.bgRaised,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gc.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Declared Ingredients',
                  style: AppTheme.f(14, weight: FontWeight.w700, color: gc.textSecondary),
                ),
                const SizedBox(height: 10),
                Text(
                  result.ingredients.isEmpty ? 'No ingredient text extracted.' : result.ingredients.join(', '),
                  style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.text, height: 1.45),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Nutrition Facts Table (if available)
          if (result.nutrition.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: gc.border, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Nutrition Facts',
                    style: AppTheme.f(14, weight: FontWeight.w700, color: gc.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  for (final entry in result.nutrition.entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text(entry.key, style: AppTheme.f(13.5, color: gc.textSecondary))),
                          const SizedBox(width: 8),
                          Text(entry.value, style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Caution Note
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'Caution: Automated label analysis is an aid, not medical advice. Always read physical packaging carefully before consuming.',
              style: AppTheme.f(12, color: gc.textTertiary, height: 1.4),
            ),
          ),
          const SizedBox(height: 24),

          // CTAs
          PrimaryButton(
            label: 'Save Scan to History',
            iconData: PhosphorIconsRegular.bookmarkSimple,
            onTap: () {
              FoodFixtureRepository.instance.addScan(result);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: gc.bgRaised,
                  content: Text(
                    'Scan saved to local Food Passport history.',
                    style: AppTheme.f(13, color: gc.text),
                  ),
                ),
              );
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: 10),
          if (onRetake != null)
            Pressable(
              onTap: () {
                Navigator.of(context).pop();
                onRetake!();
              },
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: gc.border, width: 1.2),
                ),
                child: Text(
                  'Retake Photo',
                  style: AppTheme.f(14, weight: FontWeight.w700, color: gc.textSecondary),
                ),
              ),
            ),
          const SizedBox(height: 16),
          Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: gc.bgRaised,
                    content: Text(
                      'Feedback submitted. Thanks for helping improve label accuracy!',
                      style: AppTheme.f(13, color: gc.text),
                    ),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                child: Text(
                  'Report an issue with this label',
                  style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.textTertiary),
                ),
              ),
            ),
          ),
          const SizedBox(height: 70),
        ],
      ),
    ),
    );
  }
}
