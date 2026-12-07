import 'package:flutter/material.dart';
import '../widgets/food_medal_art.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/app_shell.dart';
import '../l10n/l10n.dart';
import '../models/food_contracts.dart';
import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/food_medal_shelf.dart';
import '../widgets/sheet_page.dart';
import '../widgets/ui_kit.dart';

class FoodAchievementsScreen extends StatelessWidget {
  const FoodAchievementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListenableBuilder(
      listenable: FoodRepository.instance,
      builder: (context, _) {
        final milestones = FoodRepository.instance.getMilestones();
        final earned = milestones.where((m) => m.isEarned).toList();
        final locked = milestones.where((m) => !m.isEarned).toList();
        final total = milestones.length;
        final ratio = total == 0 ? 0.0 : earned.length / total;

        return RiseScope(
          id: 'food_achievements',
          once: false,
          child: SheetPage(
            title: t.awardsTitle,
            eyebrow: t.foodPassport,
            onBack: appSettings.backFromAwards,
            slivers: [
              SliverToBoxAdapter(
                child: Rise(
                  index: 0,
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: gc.bgRaised,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: gc.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final compact = constraints.maxWidth < 250 ||
                                MediaQuery.textScalerOf(context).scale(14) > 22;
                            final countText = Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${earned.length}',
                                    style: AppTheme.f(30, weight: FontWeight.w900, color: gc.text),
                                  ),
                                  const TextSpan(text: ' '),
                                  TextSpan(
                                    text: t.foodMilestonesUnlockedSuffix(total),
                                    style: AppTheme.f(14, weight: FontWeight.w700, color: gc.textSecondary),
                                  ),
                                ],
                              ),
                            );
                            final pctText = Text(
                              '${(ratio * 100).round()}%',
                              style: AppTheme.f(15, weight: FontWeight.w800, color: gc.accent),
                            );
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(color: gc.accentSoft, shape: BoxShape.circle),
                                  child: Icon(PhosphorIconsRegular.medal, size: 22, color: gc.accent),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      countText,
                                      const SizedBox(height: 2),
                                      Text(
                                        t.foodScanningMilestonesSubtitle,
                                        style: AppTheme.caption(12.5, color: gc.textSecondary),
                                      ),
                                      if (compact) ...[
                                        const SizedBox(height: 6),
                                        pctText,
                                      ],
                                    ],
                                  ),
                                ),
                                if (!compact) ...[
                                  const SizedBox(width: 10),
                                  pctText,
                                ],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 8,
                            backgroundColor: gc.bgRaised2,
                            valueColor: AlwaysStoppedAnimation<Color>(gc.accent),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (earned.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: Text(
                      '${t.awardsEarned.toUpperCase()} · ${earned.length}',
                      style: AppTheme.label(11, color: gc.textSecondary, letterSpacing: 1.2),
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                SliverList.separated(
                  itemCount: earned.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _MilestoneCard(milestone: earned[index]),
                ),
              ],
              if (locked.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: Text(
                      '${t.awardsLocked.toUpperCase()} · ${locked.length}',
                      style: AppTheme.label(11, color: gc.textSecondary, letterSpacing: 1.2),
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                SliverList.separated(
                  itemCount: locked.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _MilestoneCard(milestone: locked[index]),
                ),
              ],
              SliverToBoxAdapter(child: SizedBox(height: AppShell.contentBottomInset(context))),
            ],
          ),
        );
      },
    );
  }
}

class _MilestoneCard extends StatelessWidget {
  const _MilestoneCard({required this.milestone});

  final FoodMilestone milestone;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Semantics(
      button: true,
      label: '${milestone.localizedTitle(t)}, ${milestone.isEarned ? t.foodMilestoneUnlocked : t.foodMilestoneLocked}',
      child: Pressable(
        onTap: () => showFoodMedalSheet(context, milestone),
        scale: 0.98,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: gc.bgRaised,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: milestone.isEarned ? gc.accent.withValues(alpha: 0.5) : gc.border),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: milestone.isEarned ? gc.accentSoft : gc.bgRaised2,
                  shape: BoxShape.circle,
                  border: Border.all(color: milestone.isEarned ? gc.accent : gc.border, width: 1.5),
                ),
                child: Center(child: FoodMedalArt(milestone, size: 39, fallbackColor: milestone.isEarned ? gc.accent : gc.textSecondary)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      milestone.localizedTitle(t),
                      style: AppTheme.f(15.5, weight: FontWeight.w700, color: gc.text),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      milestone.localizedDescription(t),
                      style: AppTheme.body(13, color: gc.textSecondary, height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                milestone.isEarned ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.lock,
                size: 18,
                color: milestone.isEarned ? gc.accent : gc.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
