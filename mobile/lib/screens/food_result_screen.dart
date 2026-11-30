import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../services/local_store.dart';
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
                              'Rating ${result.healthRating}',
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
                      'SAMPLE PREVIEW · DEMO DATA (NOT FROM PHOTO)',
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
          else if (result.ingredients.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: gc.border, width: 1.2),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIconsRegular.info, size: 20, color: gc.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Ingredients not declared or readable. Check physical packaging for allergens.',
                      style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.textSecondary),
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
                      'No allergen warning was returned for the readable label text. Check the original packaging for ingredients and cross-contact.',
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
                    result.ingredients.isEmpty
                        ? 'Additive data not available.'
                        : 'No targeted additives or synthetic dyes declared in ingredients.',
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
                          onTap: () => _showAdditiveDetail(context, a, gc),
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
          Builder(builder: (context) {
            final isAlreadySaved = FoodFixtureRepository.instance.scans.any((s) => s.scanId == result.scanId);
            return PrimaryButton(
              label: result.isFixture ? 'Demo result · cannot save' : (isAlreadySaved ? 'Saved in History' : 'Save Scan to History'),
              iconData: isAlreadySaved ? PhosphorIconsFill.bookmarkSimple : PhosphorIconsRegular.bookmarkSimple,
              onTap: isAlreadySaved || result.isFixture
                  ? null
                  : () {
                      final saved = FoodFixtureRepository.instance.addScan(result);
                      if (saved) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: gc.bgRaised,
                            content: Text(
                              'Scan saved to local Food Passport history.',
                              style: AppTheme.f(13, color: gc.text),
                            ),
                          ),
                        );
                      }
                      Navigator.of(context).pop();
                    },
            );
          }),
          const SizedBox(height: 10),
          if (onRetake != null)
            Pressable(
              onTap: () {
                final cb = onRetake!;
                Navigator.of(context).pop();
                cb();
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
              onTap: () => _reportIssue(context, gc),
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

  void _showAdditiveDetail(BuildContext context, String additive, GymColors gc) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: gc.bgRaised,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: gc.border),
        ),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: gc.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'ADDITIVE DETAIL',
              style: AppTheme.f(11, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1),
            ),
            const SizedBox(height: 6),
            Text(
              additive,
              style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text),
            ),
            const SizedBox(height: 12),
            Text(
              'Identified in product label ingredients. For full classification, health impact, and alternatives, consult the Additives directory.',
              style: AppTheme.f(13.5, color: gc.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: () => Navigator.of(ctx).pop(),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: gc.bgRaised2,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: gc.border),
                      ),
                      child: Text('Close', style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Pressable(
                    onTap: () {
                      Navigator.of(ctx).pop();
                      fit.goExercises();
                    },
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: gc.accent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('Browse All', style: AppTheme.f(13.5, weight: FontWeight.w700, color: Colors.black)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _reportIssue(BuildContext context, GymColors gc) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: gc.bgRaised,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: gc.border),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Report Label Issue', style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text)),
            const SizedBox(height: 8),
            Text('Help improve OCR and allergen detection accuracy:', style: AppTheme.f(13, color: gc.textSecondary)),
            const SizedBox(height: 16),
            for (final reason in [
              'Missing allergen warning',
              'Wrong product name or brand',
              'Incorrect nutrition values',
              'Unreadable label text',
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(reason, style: AppTheme.f(14, color: gc.text)),
                trailing: Icon(PhosphorIconsRegular.caretRight, size: 16, color: gc.textTertiary),
                onTap: () {
                  Navigator.of(ctx).pop();
                  Store.instance.setNote('issue_${result.scanId}', reason);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: gc.bgRaised,
                      content: Text('Report recorded: $reason. Thank you!', style: AppTheme.f(13, color: gc.text)),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
