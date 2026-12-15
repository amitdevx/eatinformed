import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/l10n.dart';
import '../../models/food_contracts.dart';
import '../../services/label_intelligence.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../ui_kit.dart';

/// Critical allergen evidence, personal preference matches, and analysis/conflict notes.
/// Rendered statically without delayed entrance animation (ANIMATION_SPEC.md).
class AllergenAndNotesSection extends StatelessWidget {
  const AllergenAndNotesSection({
    super.key,
    required this.result,
    required this.notes,
    required this.conflicts,
  });

  final FoodScanResult result;
  final List<String> notes;
  final List<LabelConflictItem> conflicts;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final hasAnyStatements = result.containsStatements.isNotEmpty || result.mayContainStatements.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Declared Allergens & Cross-Contact Declarations
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: gc.bgRaised,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: hasAnyStatements ? gc.warn.withValues(alpha: 0.45) : gc.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    hasAnyStatements
                        ? PhosphorIconsBold.warningCircle
                        : (result.allergenEvidenceStatus == 'partial' ||
                                result.allergenEvidenceStatus == 'unreadable')
                            ? PhosphorIconsBold.warning
                            : PhosphorIconsRegular.fileText,
                    size: 18,
                    color: (hasAnyStatements ||
                            result.allergenEvidenceStatus == 'partial' ||
                            result.allergenEvidenceStatus == 'unreadable')
                        ? gc.warn
                        : gc.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t.foodDeclaredAllergensTitle,
                      style: AppTheme.label(14.5, color: gc.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!hasAnyStatements)
                Text(
                  result.allergenEvidenceStatus == 'not_seen'
                      ? t.foodAllergenStatementNotSeen
                      : t.foodAllergenStatementNotAssessed,
                  style: AppTheme.body(13.5, color: gc.textSecondary),
                )
              else ...[
                if (result.containsStatements.isNotEmpty) ...[
                  Text(
                    t.foodDeclaredAllergensContains,
                    style: AppTheme.label(11, color: gc.warn, letterSpacing: 0.9),
                  ),
                  const SizedBox(height: 8),
                  for (final statement in result.containsStatements)
                    _EvidenceStatementRow(
                      icon: PhosphorIconsBold.warningOctagon,
                      iconColor: gc.warn,
                      title: statement,
                      tag: t.foodContainsStatementTag,
                      gc: gc,
                    ),
                  if (result.mayContainStatements.isNotEmpty) const SizedBox(height: 12),
                ],
                if (result.mayContainStatements.isNotEmpty) ...[
                  Text(
                    t.foodCrossContactMayContain,
                    style: AppTheme.label(11, color: gc.info, letterSpacing: 0.9),
                  ),
                  const SizedBox(height: 8),
                  for (final statement in result.mayContainStatements)
                    _EvidenceStatementRow(
                      icon: PhosphorIconsRegular.info,
                      iconColor: gc.info,
                      title: statement,
                      tag: t.foodMayContainTag,
                      gc: gc,
                    ),
                ],
              ],
              if (result.allergenEvidenceStatus == 'partial' || result.allergenEvidenceStatus == 'unreadable') ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: gc.warn.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: gc.warn.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(PhosphorIconsBold.warning, size: 16, color: gc.warn),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'The allergen statement area was ${result.allergenEvidenceStatus}. Check the original packaging.',
                          style: AppTheme.body(13, weight: FontWeight.w600, color: gc.text, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.cardGap),

        // Analysis Notes + Label Conflicts
        if (notes.isNotEmpty || conflicts.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: gc.warn.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gc.warn.withValues(alpha: 0.45), width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(PhosphorIconsBold.warningOctagon, size: 18, color: gc.warn),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.foodAnalysisNotesTitle,
                        style: AppTheme.label(14.5, color: gc.warn),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final note in notes)
                  _BulletNoteRow(text: note, dotColor: gc.warn, gc: gc),
                for (final conflict in conflicts)
                  _BulletNoteRow(text: conflict.message, dotColor: gc.danger, gc: gc),
                const SizedBox(height: 4),
                Text(
                  t.foodAnalysisNotesCaution,
                  style: AppTheme.caption(12, color: gc.textSecondary),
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
                    t.foodIngredientsUnreadable,
                    style: AppTheme.body(13.5, weight: FontWeight.w600, color: gc.textSecondary),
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
              // No detected warning is not evidence of allergy safety.
              color: gc.bgRaised,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gc.border, width: 1.2),
            ),
            child: Row(
              children: [
                Icon(PhosphorIconsRegular.info, size: 20, color: gc.text),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    t.foodNoIngredientWarning,
                    style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.text),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BulletNoteRow extends StatelessWidget {
  const _BulletNoteRow({required this.text, required this.dotColor, required this.gc});

  final String text;
  final Color dotColor;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _EvidenceStatementRow extends StatelessWidget {
  const _EvidenceStatementRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.tag,
    required this.gc,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String tag;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: gc.bgRaised2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gc.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: iconColor),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text, height: 1.3),
                ),
                const SizedBox(height: 2),
                Text(
                  tag,
                  style: AppTheme.caption(12, color: gc.textSecondary, height: 1.25),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
