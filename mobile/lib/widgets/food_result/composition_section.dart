import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../services/label_intelligence.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../ui_kit.dart';
import 'result_palette.dart';

/// Displays ingredient composition: eligible donut (strictly gated), declared % bars,
/// item counts by category (explicitly not mass), and accessible data table fallback.
class CompositionSection extends StatefulWidget {
  const CompositionSection({
    super.key,
    required this.scanKey,
    required this.tree,
  });

  final String scanKey;
  final LabelIngredientTree tree;

  @override
  State<CompositionSection> createState() => _CompositionSectionState();
}

class _CompositionSectionState extends State<CompositionSection> with TickerProviderStateMixin {
  static final Set<String> _animatedKeys = {};

  late final AnimationController _donutCtrl;
  late final Animation<double> _donutCurve;
  late final AnimationController _barsCtrl;
  late final Animation<double> _barsCurve;

  int? _selectedIndex;
  bool _showAccessibleTable = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _donutCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _donutCurve = CurvedAnimation(parent: _donutCtrl, curve: Curves.easeOutCubic);
    _barsCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 560));
    _barsCurve = CurvedAnimation(parent: _barsCtrl, curve: Curves.easeOutCubic);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _donutCtrl.value = 1.0;
      _barsCtrl.value = 1.0;
      _initialized = true;
      return;
    }
    if (!_initialized) {
      _initialized = true;
      if (_animatedKeys.add(widget.scanKey)) {
        _donutCtrl.forward(from: 0.0);
        _barsCtrl.forward(from: 0.0);
      } else {
        _donutCtrl.value = 1.0;
        _barsCtrl.value = 1.0;
      }
    }
  }

  @override
  void didUpdateWidget(covariant CompositionSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scanKey != widget.scanKey) {
      _selectedIndex = null;
      final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduceMotion) {
        _donutCtrl.value = 1.0;
        _barsCtrl.value = 1.0;
      } else if (_animatedKeys.add(widget.scanKey)) {
        _donutCtrl.forward(from: 0.0);
        _barsCtrl.forward(from: 0.0);
      } else {
        _donutCtrl.value = 1.0;
        _barsCtrl.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _donutCtrl.dispose();
    _barsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final palette = ResultPalette.of(context);
    final tree = widget.tree;
    final quantified = [
      for (final n in tree.nodes)
        if (n.percent != null) n,
    ];

    if (tree.nodes.isEmpty) {
      return const SizedBox.shrink();
    }

    final slices = <CompositionSlice>[];
    if (tree.donutEligible) {
      for (var i = 0; i < quantified.length; i++) {
        final node = quantified[i];
        final v = node.percent!.value ?? 0.0;
        if (v > 0) {
          slices.add(
            CompositionSlice(
              label: node.name,
              percent: v,
              rawPercent: node.percent!.raw,
              color: palette.colorAt(i),
              isResidual: false,
            ),
          );
        }
      }
      if ((tree.unspecifiedResidual ?? 0) > 0.01) {
        slices.add(
          CompositionSlice(
            label: 'Unspecified ingredients',
            percent: tree.unspecifiedResidual!,
            rawPercent: '${LabelIntelligenceEngine.formatCleanNumber(tree.unspecifiedResidual!)}%',
            color: palette.residual,
            isResidual: true,
          ),
        );
      }
    }

    return Container(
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
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(PhosphorIconsRegular.chartPieSlice, size: 18, color: gc.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Composition & Ingredient Mix',
                      style: AppTheme.label(14.5, color: gc.text),
                    ),
                  ),
                ],
              ),
              Semantics(
                button: true,
                label: _showAccessibleTable ? 'Hide composition data table' : 'Show composition data table',
                child: Pressable(
                  onTap: () => setState(() => _showAccessibleTable = !_showAccessibleTable),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: gc.bgRaised2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: gc.border),
                    ),
                    child: Text(
                      _showAccessibleTable ? 'Visual view' : 'Data table',
                      style: AppTheme.f(12, weight: FontWeight.w700, color: gc.accent),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            tree.donutEligible
                ? 'Whole-product mass basis verified (100% chart includes ${LabelIntelligenceEngine.formatCleanNumber(tree.unspecifiedResidual ?? 0)}% unspecified ingredients).'
                : quantified.isEmpty
                    ? (tree.donutIneligibleReason ?? 'Composition incomplete / basis unverified.')
                    : 'Printed percentages are available in the ingredient list.',
            style: AppTheme.caption(12, color: gc.textSecondary, height: 1.35),
          ),

          if (!tree.donutEligible && quantified.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: gc.warn.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: gc.warn.withValues(alpha: 0.4)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(PhosphorIconsRegular.info, size: 16, color: gc.warn),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Composition donut hidden: ${tree.donutIneligibleReason ?? "percentage basis unverified"} Check the printed label.',
                      style: AppTheme.caption(12, weight: FontWeight.w600, color: gc.text, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_showAccessibleTable) ...[
            const SizedBox(height: 14),
            _AccessibleCompositionTable(tree: tree, gc: gc),
          ] else ...[
            if (tree.donutEligible && slices.isNotEmpty) ...[
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, bounds) {
                  final wide = bounds.maxWidth >= 340;
                  final donut = GestureDetector(
                    onTap: () => setState(() => _selectedIndex = null),
                    child: SizedBox(
                      width: 148,
                      height: 148,
                      child: RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _donutCurve,
                          builder: (context, _) {
                            final totalDeclared = tree.declaredTopLevelSum ?? 0.0;
                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                CustomPaint(
                                  size: const Size(148, 148),
                                  painter: CompositionDonutPainter(
                                    slices: slices,
                                    progress: _donutCurve.value,
                                    selectedIndex: _selectedIndex,
                                    trackColor: palette.trackBg,
                                    borderColor: gc.bgRaised,
                                  ),
                                ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _selectedIndex != null && _selectedIndex! < slices.length
                                          ? slices[_selectedIndex!].rawPercent
                                          : '${LabelIntelligenceEngine.formatCleanNumber(totalDeclared)}%',
                                      style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text),
                                    ),
                                    Text(
                                      _selectedIndex != null && _selectedIndex! < slices.length
                                          ? 'selected'
                                          : 'declared',
                                      style: AppTheme.caption(11, color: gc.textSecondary),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  );
                  final legend = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < slices.length; i++)
                        Pressable(
                          onTap: () => setState(() {
                            _selectedIndex = _selectedIndex == i ? null : i;
                          }),
                          child: AnimatedContainer(
                            duration: MediaQuery.maybeDisableAnimationsOf(context) == true
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: _selectedIndex == i ? gc.bgRaised2 : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _selectedIndex == i ? slices[i].color : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: slices[i].color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    slices[i].label,
                                    style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.text),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  slices[i].rawPercent,
                                  style: AppTheme.f(12.5, weight: FontWeight.w800, color: gc.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                  if (wide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        donut,
                        const SizedBox(width: 16),
                        Expanded(child: legend),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      donut,
                      const SizedBox(height: 12),
                      legend,
                    ],
                  );
                },
              ),
            ],

            if (tree.donutEligible && quantified.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'DECLARED PERCENTAGES (0–100% LABEL ORDER)',
                style: AppTheme.label(11, color: gc.textSecondary, letterSpacing: 0.9),
              ),
              const SizedBox(height: 8),
              AnimatedBuilder(
                animation: _barsCurve,
                builder: (context, _) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < quantified.length; i++)
                        _DeclaredBarRow(
                          node: quantified[i],
                          barColor: palette.colorAt(i),
                          trackColor: palette.trackBg,
                          progress: _barsCurve.value,
                          gc: gc,
                        ),
                    ],
                  );
                },
              ),
            ],

            if (tree.categoryCounts.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'INGREDIENT ITEM COUNTS (BY CATEGORY · NOT WEIGHT)',
                style: AppTheme.label(11, color: gc.textSecondary, letterSpacing: 0.9),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in tree.categoryCounts.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: gc.bgRaised2,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: gc.border),
                      ),
                      child: Text(
                        '${entry.key}: ${entry.value}',
                        style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class CompositionSlice {
  const CompositionSlice({
    required this.label,
    required this.percent,
    required this.rawPercent,
    required this.color,
    required this.isResidual,
  });

  final String label;
  final double percent;
  final String rawPercent;
  final Color color;
  final bool isResidual;
}

/// Result-specific composition sweep painter starting from -pi/2 clockwise with fixed arc angles.
class CompositionDonutPainter extends CustomPainter {
  CompositionDonutPainter({
    required this.slices,
    required this.progress,
    required this.selectedIndex,
    required this.trackColor,
    required this.borderColor,
  });

  final List<CompositionSlice> slices;
  final double progress;
  final int? selectedIndex;
  final Color trackColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final strokeWidth = math.min(size.width, size.height) * 0.19;
    final radius = math.max(1.0, math.min(size.width, size.height) / 2 - strokeWidth / 2 - 4);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    final totalPct = slices.fold<double>(0.0, (sum, s) => sum + math.max(0.0, s.percent));
    if (totalPct <= 0) return;
    final denom = math.max(100.0, totalPct);
    final clampedProgress = progress.clamp(0.0, 1.0);

    var startAngle = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final slice = slices[i];
      if (!slice.percent.isFinite || slice.percent <= 0) continue;
      final fullSweep = (slice.percent / denom) * 2 * math.pi;
      final sweep = fullSweep * clampedProgress;
      if (sweep > 0.0001) {
        final isSelected = selectedIndex == i;
        final paint = Paint()
          ..color = selectedIndex == null || isSelected ? slice.color : slice.color.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.butt
          ..strokeWidth = isSelected ? strokeWidth + 4 : strokeWidth;
        canvas.drawArc(rect, startAngle, sweep, false, paint);
      }
      startAngle += fullSweep;
    }
  }

  @override
  bool shouldRepaint(covariant CompositionDonutPainter old) =>
      old.progress != progress ||
      old.selectedIndex != selectedIndex ||
      old.trackColor != trackColor ||
      old.slices.length != slices.length;
}

class _DeclaredBarRow extends StatelessWidget {
  const _DeclaredBarRow({
    required this.node,
    required this.barColor,
    required this.trackColor,
    required this.progress,
    required this.gc,
  });

  final LabelIngredientNode node;
  final Color barColor;
  final Color trackColor;
  final double progress;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    final pct = node.percent!;
    final val = (pct.value ?? pct.maxValue ?? 0.0).clamp(0.0, 100.0);
    final fraction = (val / 100.0) * progress.clamp(0.0, 1.0);
    final isCompoundRelative = pct.basis == 'compound' || pct.footnoteMarker != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  node.name,
                  style: AppTheme.f(13, weight: FontWeight.w600, color: gc.text),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                pct.raw,
                style: AppTheme.f(
                  13,
                  weight: FontWeight.w800,
                  color: isCompoundRelative ? gc.warn : gc.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 8,
              width: double.infinity,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: trackColor)),
                  FractionallySizedBox(
                    widthFactor: fraction,
                    heightFactor: 1.0,
                    child: ColoredBox(color: isCompoundRelative ? gc.warn : barColor),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccessibleCompositionTable extends StatelessWidget {
  const _AccessibleCompositionTable({required this.tree, required this.gc});

  final LabelIngredientTree tree;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: gc.bgRaised2.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gc.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text('Ingredient', style: AppTheme.label(11, color: gc.textSecondary)),
                ),
                Expanded(
                  flex: 2,
                  child: Text('Declared %', style: AppTheme.label(11, color: gc.textSecondary), textAlign: TextAlign.end),
                ),
                Expanded(
                  flex: 2,
                  child: Text('Basis', style: AppTheme.label(11, color: gc.textSecondary), textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final n in tree.nodes)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text('${n.order}. ${n.name}', style: AppTheme.body(12.5, color: gc.text)),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      n.percent?.raw ?? 'Not stated',
                      style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.text),
                      textAlign: TextAlign.end,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      n.percent == null
                          ? '—'
                          : (n.percent!.footnoteMarker != null ? 'Unresolved ${n.percent!.footnoteMarker}' : n.basis),
                      style: AppTheme.caption(11.5, color: gc.textSecondary),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
