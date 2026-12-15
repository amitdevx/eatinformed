import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../services/label_intelligence.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/food_result/result_palette.dart';
import '../widgets/sheet_page.dart';
import '../widgets/ui_kit.dart';

/// Side-by-side comparison of saved scan results on compatible printed or normalized bases (R17).
class FoodCompareScreen extends StatefulWidget {
  const FoodCompareScreen({
    super.key,
    required this.primaryScan,
    this.candidatesOverride,
  });

  final FoodScanResult primaryScan;
  final List<FoodScanResult>? candidatesOverride;

  @override
  State<FoodCompareScreen> createState() => _FoodCompareScreenState();
}

class _FoodCompareScreenState extends State<FoodCompareScreen> {
  late final String _ownerUid = FoodRepository.instance.account.uid;
  late final int _ownerGen = FoodRepository.instance.accountGeneration;
  FoodScanResult? _secondary;

  List<FoodScanResult> get _candidates {
    final pool = widget.candidatesOverride ?? FoodRepository.instance.scans;
    return [
      for (final item in pool)
        if (item.scanId != widget.primaryScan.scanId && !item.isSummary) item,
    ];
  }

  @override
  void initState() {
    super.initState();
    final list = _candidates;
    if (list.isNotEmpty) _secondary = list.first;
    if (widget.candidatesOverride == null) {
      FoodRepository.instance.hydrateAllDetails().then((_) {
        if (!mounted) return;
        final updated = _candidates;
        if (updated.isEmpty) return;
        setState(() {
          if (_secondary == null) {
            _secondary = updated.first;
          } else {
            final match = updated.where((c) => c.scanId == _secondary!.scanId).firstOrNull;
            if (match != null) _secondary = match;
          }
        });
      });
    }
  }

  @override
  void didUpdateWidget(covariant FoodCompareScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final list = _candidates;
    if (list.isEmpty) {
      _secondary = null;
    } else if (_secondary == null || !list.any((c) => c.scanId == _secondary!.scanId)) {
      _secondary = list.first;
    } else {
      _secondary = list.firstWhere((c) => c.scanId == _secondary!.scanId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final palette = ResultPalette.of(context);
    final sameOwner = FoodRepository.instance.account.uid == _ownerUid &&
        FoodRepository.instance.accountGeneration == _ownerGen;
    final candidates = _candidates;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (!sameOwner) {
      return Scaffold(
        backgroundColor: gc.bg,
        body: SheetPage(
          title: 'Compare Products',
          eyebrow: 'EATINFORMED',
          onBack: () => Navigator.of(context).pop(),
          children: [
            SoftCard(
              radius: 20,
              padding: const EdgeInsets.all(20),
              child: Text(
                'Account changed. Reopen saved history under the active account to compare products.',
                style: AppTheme.body(14, color: gc.textSecondary),
              ),
            ),
          ],
        ),
      );
    }

    final aDetails = ParsedLabelDetails.fromResult(widget.primaryScan);
    final bDetails = _secondary != null ? ParsedLabelDetails.fromResult(_secondary!) : null;
    final comparison = bDetails != null ? _compareTables(aDetails, bDetails) : null;

    return Scaffold(
      backgroundColor: gc.bg,
      body: SheetPage(
        title: 'Compare Products',
        eyebrow: 'EATINFORMED',
        onBack: () => Navigator.of(context).pop(),
        children: [
          if (candidates.isEmpty)
            SoftCard(
              radius: 20,
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  ExcludeSemantics(
                    child: Image.asset('assets/img/ux-compare-labels.webp', width: 60, height: 60),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Scan or save another full product record to compare nutrition facts and ingredient profiles.',
                    textAlign: TextAlign.center,
                    style: AppTheme.body(14, color: gc.textSecondary),
                  ),
                ],
              ),
            )
          else ...[
            Text('SELECT COMPARISON PRODUCT', style: AppTheme.label(11, color: gc.textSecondary)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in candidates.take(8))
                  Pressable(
                    onTap: () => setState(() => _secondary = c),
                    child: AnimatedContainer(
                      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _secondary?.scanId == c.scanId ? gc.accentSoft : gc.bgRaised,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _secondary?.scanId == c.scanId ? gc.accent : gc.border,
                        ),
                      ),
                      child: Text(
                        c.productName,
                        style: AppTheme.f(
                          12.5,
                          weight: FontWeight.w700,
                          color: _secondary?.scanId == c.scanId ? gc.accent : gc.text,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.cardGap),
            if (_secondary != null && comparison != null)
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: gc.bgRaised,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: gc.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _LegendHeader(
                            title: widget.primaryScan.productName,
                            color: palette.colorAt(0),
                            gc: gc,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _LegendHeader(
                            title: _secondary!.productName,
                            color: palette.colorAt(1),
                            gc: gc,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (!comparison.compatible)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: gc.warn.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: gc.warn.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            Icon(PhosphorIconsRegular.warning, size: 18, color: gc.warn),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                comparison.reason ?? 'Bases or preparation states are not comparable.',
                                style: AppTheme.body(13, color: gc.text),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Text(
                        'Comparable basis: ${comparison.basisLabel} (unknown values remain unplotted).',
                        style: AppTheme.caption(12, color: gc.textSecondary),
                      ),
                      const SizedBox(height: 14),
                      for (final row in comparison.rows) ...[
                        _CompareRowVisual(
                          row: row,
                          colorA: palette.colorAt(0),
                          colorB: palette.colorAt(1),
                          reduceMotion: reduceMotion,
                          gc: gc,
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                  ],
                ),
              ),
          ],
          const SizedBox(height: 48),
        ],
      ),
    );
  }

  _ComparisonResult _compareTables(ParsedLabelDetails a, ParsedLabelDetails b) {
    if (a.nutritionTables.isEmpty || b.nutritionTables.isEmpty) {
      return const _ComparisonResult(
        compatible: false,
        reason: 'One or both products do not have structured nutrition tables.',
      );
    }
    final tA = a.nutritionTables.first;
    final tB = b.nutritionTables.first;
    if (tA.state != LabelPrepState.unknown && tB.state != LabelPrepState.unknown && tA.state != tB.state) {
      return const _ComparisonResult(
        compatible: false,
        reason: 'Cannot compare an as-sold product against an as-prepared table.',
      );
    }

    // Match common comparable basis column (`per100g`, `per100mL`, `serving`)
    LabelColumnBasis? matchedBasis;
    for (final candidate in [LabelColumnBasis.per100g, LabelColumnBasis.per100mL]) {
      if (tA.columns.any((c) => c.basis == candidate && c.kind == LabelColumnKind.amount) &&
          tB.columns.any((c) => c.basis == candidate && c.kind == LabelColumnKind.amount)) {
        matchedBasis = candidate;
        break;
      }
    }
    if (matchedBasis == null) {
      return const _ComparisonResult(
        compatible: false,
        reason: 'No shared compatible measurement basis (e.g., per 100 g or per 100 mL). Missing units cannot be guessed.',
      );
    }

    final colA = tA.columns.firstWhere((c) => c.basis == matchedBasis && c.kind == LabelColumnKind.amount);
    final colB = tB.columns.firstWhere((c) => c.basis == matchedBasis && c.kind == LabelColumnKind.amount);

    final rowKeys = <String>[];
    final byKeyA = <String, LabelNutritionRowV2>{};
    final byKeyB = <String, LabelNutritionRowV2>{};
    for (final r in tA.rows) {
      final k = r.canonicalId ?? r.name.toLowerCase();
      byKeyA[k] = r;
      if (!rowKeys.contains(k)) rowKeys.add(k);
    }
    for (final r in tB.rows) {
      final k = r.canonicalId ?? r.name.toLowerCase();
      byKeyB[k] = r;
      if (!rowKeys.contains(k)) rowKeys.add(k);
    }

    final rows = <_CompareMetricRow>[];
    for (final k in rowKeys) {
      final rA = byKeyA[k];
      final rB = byKeyB[k];
      final cA = rA?.cells[colA.id];
      final cB = rB?.cells[colB.id];
      // Raw cells remain visible even when their magnitudes cannot be compared.
      final comparable = cA != null && cB != null &&
          !cA.ambiguousNumber && !cB.ambiguousNumber &&
          cA.unit != null && cA.unit == cB.unit &&
          cA.qualifier == LabelValueQualifier.exact &&
          cB.qualifier == LabelValueQualifier.exact;
      final valA = comparable ? cA.value : null;
      final valB = comparable ? cB.value : null;
      rows.add(
        _CompareMetricRow(
          label: rA?.name ?? rB?.name ?? k,
          rawA: cA?.raw ?? '—',
          rawB: cB?.raw ?? '—',
          valA: valA,
          valB: valB,
        ),
      );
    }

    return _ComparisonResult(
      compatible: true,
      basisLabel: matchedBasis == LabelColumnBasis.per100g ? 'Per 100 g' : 'Per 100 mL',
      rows: rows,
    );
  }
}

class _ComparisonResult {
  const _ComparisonResult({required this.compatible, this.reason, this.basisLabel = '', this.rows = const []});
  final bool compatible;
  final String? reason;
  final String basisLabel;
  final List<_CompareMetricRow> rows;
}

class _CompareMetricRow {
  const _CompareMetricRow({
    required this.label,
    required this.rawA,
    required this.rawB,
    required this.valA,
    required this.valB,
  });

  final String label;
  final String rawA;
  final String rawB;
  final double? valA;
  final double? valB;
}

class _LegendHeader extends StatelessWidget {
  const _LegendHeader({required this.title, required this.color, required this.gc});

  final String title;
  final Color color;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text),
          ),
        ),
      ],
    );
  }
}

class _CompareRowVisual extends StatelessWidget {
  const _CompareRowVisual({
    required this.row,
    required this.colorA,
    required this.colorB,
    required this.reduceMotion,
    required this.gc,
  });

  final _CompareMetricRow row;
  final Color colorA;
  final Color colorB;
  final bool reduceMotion;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    final maxV = [row.valA ?? 0.0, row.valB ?? 0.0, 1.0].reduce((a, b) => a > b ? a : b);
    final fA = row.valA != null ? (row.valA! / maxV).clamp(0.0, 1.0) : 0.0;
    final fB = row.valB != null ? (row.valB! / maxV).clamp(0.0, 1.0) : 0.0;
    final animMs = reduceMotion ? 0 : 220;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(row.label, style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text)),
        const SizedBox(height: 5),
        _BarLine(label: row.rawA, fraction: fA, color: colorA, durationMs: animMs, gc: gc),
        const SizedBox(height: 4),
        _BarLine(label: row.rawB, fraction: fB, color: colorB, durationMs: animMs, gc: gc),
      ],
    );
  }
}

class _BarLine extends StatelessWidget {
  const _BarLine({
    required this.label,
    required this.fraction,
    required this.color,
    required this.durationMs,
    required this.gc,
  });

  final String label;
  final double fraction;
  final Color color;
  final int durationMs;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: gc.bgRaised2)),
                  AnimatedFractionallySizedBox(
                    duration: Duration(milliseconds: durationMs),
                    curve: Curves.easeOutCubic,
                    widthFactor: fraction,
                    heightFactor: 1.0,
                    child: ColoredBox(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 72,
          child: Text(
            label,
            textAlign: TextAlign.end,
            style: AppTheme.caption(12, weight: FontWeight.w700, color: gc.text),
          ),
        ),
      ],
    );
  }
}
