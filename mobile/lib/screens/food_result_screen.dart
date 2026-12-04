import '../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/food_contracts.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/additive_detail_sheet.dart';
import '../widgets/ui_kit.dart';

class FoodResultScreen extends StatefulWidget {
  const FoodResultScreen({super.key, required this.result, this.onRetake});

  final FoodScanResult result;
  final VoidCallback? onRetake;

  @override
  State<FoodResultScreen> createState() => _FoodResultScreenState();
}

class _FoodResultScreenState extends State<FoodResultScreen> {
  late final String _ownerUid = FoodRepository.instance.account.uid;

  FoodScanResult get result => widget.result;
  VoidCallback? get onRetake => widget.onRetake;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;

    return Scaffold(
      backgroundColor: gc.bg,
      body: RiseScope(
        id: 'food_result',
        child: SheetPage(
          title: t.foodLabelAnalysis,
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
                            if (result.normalizedBrand != null) ...[
                              Text(
                                result.normalizedBrand!.toUpperCase(),
                                style: AppTheme.f(
                                  11,
                                  weight: FontWeight.w700,
                                  color: gc.textTertiary,
                                  letterSpacing: 1.2,
                                ),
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
                      decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        'SAMPLE PREVIEW · DEMO DATA (NOT FROM PHOTO)',
                        style: AppTheme.f(
                          10,
                          weight: FontWeight.w700,
                          color: gc.textTertiary,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),

            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: gc.bgRaised,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: gc.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Label allergen statements',
                    style: AppTheme.f(14, weight: FontWeight.w700, color: gc.text),
                  ),
                  const SizedBox(height: 8),
                  if (result.containsStatements.isEmpty && result.mayContainStatements.isEmpty)
                    Text(
                      result.allergenEvidenceStatus == 'not_seen'
                          ? 'No contains or may-contain statement was visible in the label area assessed. Check the full package.'
                          : 'The allergen-statement area was not assessed or could not be read. This does not mean the label has none.',
                      style: AppTheme.f(13, color: gc.textSecondary, height: 1.45),
                    )
                  else ...[
                    for (final statement in result.containsStatements)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(
                          'Contains: $statement',
                          style: AppTheme.f(13, color: gc.text, height: 1.4),
                        ),
                      ),
                    for (final statement in result.mayContainStatements)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Text(
                          'May contain / shared equipment: $statement',
                          style: AppTheme.f(13, color: gc.text, height: 1.4),
                        ),
                      ),
                  ],
                  if (result.allergenEvidenceStatus == 'partial' ||
                      result.allergenEvidenceStatus == 'unreadable') ...[
                    const SizedBox(height: 5),
                    Text(
                      'The statement area was not fully readable. Check the package.',
                      style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.ember),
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
                          'Analysis notes',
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
                            Text(
                              '• ',
                              style: AppTheme.f(14, weight: FontWeight.w700, color: gc.ember),
                            ),
                            Expanded(
                              child: Text(
                                w,
                                style: AppTheme.f(13.5, weight: FontWeight.w600, color: gc.text),
                              ),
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
                    Icon(PhosphorIconsRegular.info, size: 20, color: gc.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'No specific ingredient warning was returned. This does not confirm the product is allergen-free or show cross-contact. Check the original packaging.',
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
                          : 'No targeted additives were identified in the extracted ingredients. This may be incomplete.',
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
                            onTap: () => _showAdditiveDetail(context, a),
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
                    result.ingredients.isEmpty
                        ? 'No ingredient text extracted.'
                        : result.ingredients.join(', '),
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
                            Expanded(
                              child: Text(entry.key, style: AppTheme.f(13.5, color: gc.textSecondary)),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              entry.value,
                              style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                            ),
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
            Builder(
              builder: (context) {
                final sameAccount = FoodRepository.instance.account.uid == _ownerUid;
                final isAlreadySaved = FoodRepository.instance.scans.any((s) => s.scanId == result.scanId);
                return PrimaryButton(
                  label: result.isFixture
                      ? 'Demo result · cannot save'
                      : (!sameAccount
                            ? 'Account changed · cannot save'
                            : (isAlreadySaved ? 'Saved to this device' : 'Save offline copy')),
                  iconData: isAlreadySaved
                      ? PhosphorIconsFill.bookmarkSimple
                      : PhosphorIconsRegular.bookmarkSimple,
                  onTap: !sameAccount || isAlreadySaved || result.isFixture
                      ? null
                      : () {
                          final saved = FoodRepository.instance.addScan(result);
                          if (saved) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: gc.bgRaised,
                                content: Text(
                                  'Saved a local copy on this device. Server history remains separate.',
                                  style: AppTheme.f(13, color: gc.text),
                                ),
                              ),
                            );
                          }
                          Navigator.of(context).pop();
                        },
                );
              },
            ),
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

  void _showAdditiveDetail(BuildContext context, String additive) {
    showAdditiveDetail(context, name: additive, identifiedOnLabel: true);
  }

  void _reportIssue(BuildContext context, AppColors gc) {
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
            Text(
              'Report Label Issue',
              style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text),
            ),
            const SizedBox(height: 8),
            Text(
              'Choose an issue to prepare a message for EatInformed Support. The scan photo is not attached.',
              style: AppTheme.f(13, color: gc.textSecondary),
            ),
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
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final uri = Uri(
                    scheme: 'mailto',
                    path: 'support@eatinformed.com',
                    queryParameters: {
                      'subject': 'EatInformed label report',
                      'body': 'Issue: $reason\nScan reference: ${result.scanId}',
                    },
                  );
                  final opened = await launchUrl(uri);
                  if (context.mounted && !opened) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: gc.bgRaised,
                        content: Text(
                          'No email app is available. Contact support@eatinformed.com.',
                          style: AppTheme.f(13, color: gc.text),
                        ),
                      ),
                    );
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}
