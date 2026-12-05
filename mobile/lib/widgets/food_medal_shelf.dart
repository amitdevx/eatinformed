import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../models/food_contracts.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'glass.dart';
import 'ui_kit.dart';

String _lockedHintFor(String id) => switch (id) {
  'welcome' => 'Locked · Complete onboarding to earn',
  'first_scan' => 'Locked · Complete your first food scan',
  'additive_detective' => 'Locked · Scan a label with a known additive',
  'label_master' => 'Locked · Log 5 verified food scans',
  _ => 'Locked · Scan food labels to earn',
};

void showFoodMedalSheet(BuildContext context, FoodMilestone milestone) {
  final gc = context.gc;
  showAppSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        decoration: sheetDecoration(gc),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              const SizedBox(height: 20),
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: milestone.isEarned ? gc.accent.withValues(alpha: 0.15) : gc.bgRaised,
                    shape: BoxShape.circle,
                    border: Border.all(color: milestone.isEarned ? gc.accent : gc.border, width: 2),
                  ),
                  child: Icon(
                    milestone.icon,
                    size: 32,
                    color: milestone.isEarned ? gc.accent : gc.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                milestone.localizedTitle(t),
                textAlign: TextAlign.center,
                style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text),
              ),
              const SizedBox(height: 6),
              Text(
                milestone.localizedDescription(t),
                textAlign: TextAlign.center,
                style: AppTheme.body(14, color: gc.textSecondary, height: 1.45),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: gc.bgRaised,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: gc.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      milestone.isEarned ? PhosphorIconsBold.checkCircle : PhosphorIconsRegular.lock,
                      size: 16,
                      color: milestone.isEarned ? gc.accent : gc.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        milestone.isEarned
                            ? (milestone.earnedAt != null
                                  ? 'Earned on ${DateFormat.yMMMd(intlLocale).format(milestone.earnedAt!)}'
                                  : 'Unlocked')
                            : _lockedHintFor(milestone.id),
                        textAlign: TextAlign.center,
                        style: AppTheme.f(
                          13,
                          weight: FontWeight.w600,
                          color: milestone.isEarned ? gc.accent : gc.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              PrimaryButton(label: 'Done', onTap: () => Navigator.of(ctx).pop()),
            ],
          ),
        ),
      );
    },
  );
}

class FoodMedalShelf extends StatelessWidget {
  const FoodMedalShelf({super.key, this.size = 54});

  final double size;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;

    return ListenableBuilder(
      listenable: FoodRepository.instance,
      builder: (context, _) {
        final milestones = FoodRepository.instance.getMilestones();
        // Reserve two lines of localized badge name at current text scale (UI-025).
        final labelReserve = MediaQuery.textScalerOf(context).scale(34).clamp(32.0, 88.0);
        return SizedBox(
          height: size + labelReserve + 18,
          child: ListView.separated(
            key: const PageStorageKey('h-food_medal_shelf'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            itemCount: milestones.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final m = milestones[i];
              return Semantics(
                button: true,
                label: '${m.localizedTitle(t)} achievement, ${m.isEarned ? "unlocked" : "locked"}',
                child: Pressable(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    showFoodMedalSheet(context, m);
                  },
                  scale: 0.92,
                  child: SizedBox(
                    width: size + 28,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: size,
                              height: size,
                              decoration: BoxDecoration(
                                color: m.isEarned ? gc.accent.withValues(alpha: 0.16) : gc.bgRaised,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: m.isEarned ? gc.accent : gc.border,
                                  width: m.isEarned ? 2 : 1.2,
                                ),
                              ),
                              child: Icon(
                                m.icon,
                                size: size * 0.44,
                                color: m.isEarned ? gc.accent : gc.textSecondary,
                              ),
                            ),
                            if (!m.isEarned)
                              PositionedDirectional(
                                end: -2,
                                bottom: -2,
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: BoxDecoration(
                                    color: gc.bgRaised2,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: gc.border),
                                  ),
                                  child: Icon(PhosphorIconsBold.lock, size: 11, color: gc.textSecondary),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          m.localizedTitle(t),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(
                            11,
                            weight: FontWeight.w700,
                            color: m.isEarned ? gc.text : gc.textSecondary,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
