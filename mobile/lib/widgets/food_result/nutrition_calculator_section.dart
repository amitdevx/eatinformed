import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/l10n.dart';
import '../../models/food_contracts.dart';
import '../../services/label_intelligence.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../ui_kit.dart';
import 'result_palette.dart';

/// Column-aware Nutrition Facts, reference % bars, macro arcs, preparation selector,
/// and strictly offline serving calculator (no network/quota calls).
class NutritionCalculatorSection extends StatefulWidget {
  const NutritionCalculatorSection({
    super.key,
    required this.scanKey,
    required this.result,
    required this.details,
  });

  final String scanKey;
  final FoodScanResult result;
  final ParsedLabelDetails details;

  @override
  State<NutritionCalculatorSection> createState() => _NutritionCalculatorSectionState();
}

enum _ServingMode { printedColumn, customGrams, customServings, fullPack }

class _NutritionCalculatorSectionState extends State<NutritionCalculatorSection>
    with SingleTickerProviderStateMixin {
  static final Set<String> _animatedKeys = {};

  late final AnimationController _arcCtrl;
  late final Animation<double> _arcCurve;
  bool _initialized = false;

  int _selectedTableIdx = 0;
  String? _selectedColId;
  _ServingMode _mode = _ServingMode.printedColumn;
  double _customGrams = 100.0;
  double _servingMultiplier = 1.0;
  bool _showKjEnergy = false;
  String? _customAmountError;
  final TextEditingController _amountCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _arcCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _arcCurve = CurvedAnimation(parent: _arcCtrl, curve: Curves.easeOutCubic);
    _syncDefaults();
  }

  void _syncDefaults() {
    final tables = widget.details.nutritionTables;
    if (tables.isEmpty) return;
    _selectedTableIdx = _selectedTableIdx.clamp(0, tables.length - 1);
    final cols = tables[_selectedTableIdx].columns;
    if (cols.isNotEmpty) {
      final preferred = cols
              .where((c) =>
                  c.kind == LabelColumnKind.amount &&
                  (c.basis == LabelColumnBasis.per100g ||
                      c.basis == LabelColumnBasis.per100mL ||
                      c.basis == LabelColumnBasis.serving ||
                      c.basis == LabelColumnBasis.pack))
              .firstOrNull ??
          cols.where((c) => c.kind == LabelColumnKind.amount).firstOrNull ??
          cols.first;
      _selectedColId = cols.any((c) => c.id == _selectedColId) ? _selectedColId : preferred.id;
    }
    final servMetric = widget.details.servingDefinitions.firstOrNull?.metricQuantity;
    if (servMetric?.value != null && LabelIntelligenceEngine.isMassUnit(servMetric?.unit)) {
      _customGrams = LabelIntelligenceEngine.massToGrams(servMetric!.value!, servMetric.unit!);
    } else if (cols.any((c) => c.basis == LabelColumnBasis.per100g)) {
      _customGrams = 100.0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _arcCtrl.value = 1.0;
      _initialized = true;
      return;
    }
    if (!_initialized) {
      _initialized = true;
      if (_animatedKeys.add(widget.scanKey)) {
        _arcCtrl.forward(from: 0.0);
      } else {
        _arcCtrl.value = 1.0;
      }
    }
  }

  @override
  void didUpdateWidget(covariant NutritionCalculatorSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scanKey != widget.scanKey) {
      _selectedTableIdx = 0;
      _selectedColId = null;
      _mode = _ServingMode.printedColumn;
      _servingMultiplier = 1.0;
      _syncDefaults();
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduce) {
        _arcCtrl.value = 1.0;
      } else if (_animatedKeys.add(widget.scanKey)) {
        _arcCtrl.forward(from: 0.0);
      } else {
        _arcCtrl.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _arcCtrl.dispose();
    _amountCtrl.dispose();
    super.dispose();
  }

  ({double qty, String unit, LabelColumnBasis basis, LabelNutritionColumn sourceCol})? _compatibleMassSource(
    LabelNutritionTableV2 table,
  ) {
    for (final c in table.columns) {
      if (c.kind != LabelColumnKind.amount) continue;
      if (c.basis == LabelColumnBasis.per100g) {
        return (qty: 100.0, unit: 'g', basis: c.basis, sourceCol: c);
      }
      if (c.basis == LabelColumnBasis.per100mL) {
        return (qty: 100.0, unit: 'mL', basis: c.basis, sourceCol: c);
      }
      if (c.basis == LabelColumnBasis.serving) {
        final def = c.servingId != null
            ? widget.details.servingDefinitions.where((s) => s.id == c.servingId).firstOrNull
            : widget.details.servingDefinitions.firstOrNull;
        final m = def?.metricQuantity;
        if (m?.value != null && m!.unit != null &&
            (LabelIntelligenceEngine.isMassUnit(m.unit) || LabelIntelligenceEngine.isVolumeUnit(m.unit))) {
          final qty = LabelIntelligenceEngine.isMassUnit(m.unit)
              ? LabelIntelligenceEngine.massToGrams(m.value!, m.unit!)
              : LabelIntelligenceEngine.volumeToMl(m.value!, m.unit!);
          final normUnit = LabelIntelligenceEngine.isMassUnit(m.unit) ? 'g' : 'mL';
          return (qty: qty, unit: normUnit, basis: c.basis, sourceCol: c);
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final palette = ResultPalette.of(context);
    final tables = widget.details.nutritionTables;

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
                  Icon(PhosphorIconsRegular.scales, size: 18, color: gc.accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(t.foodNutritionFactsTitle, style: AppTheme.label(14.5, color: gc.text)),
                  ),
                ],
              ),
              if (tables.isNotEmpty)
                Pressable(
                  onTap: () => setState(() => _showKjEnergy = !_showKjEnergy),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: gc.bgRaised2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: gc.border),
                    ),
                    child: Text(
                      _showKjEnergy ? 'Show kcal' : 'Convert kcal/kJ',
                      style: AppTheme.f(11.5, weight: FontWeight.w700, color: gc.accent),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (tables.isEmpty && widget.result.nutrition.isEmpty)
            Text(
              widget.details.coverage['nutrition'] == 'unreadable'
                  ? 'Include the nutrition heading, serving size, units and values in one clear photo.'
                  : t.foodNutritionMissing,
              style: AppTheme.body(13.5, color: gc.textSecondary),
            )
          else if (tables.isEmpty)
            // Legacy rawText-only nutrition fallback
            for (final entry in widget.result.nutrition.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(entry.key, style: AppTheme.body(13.5, color: gc.textSecondary)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Text(
                        entry.value,
                        textAlign: TextAlign.end,
                        style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                      ),
                    ),
                  ],
                ),
              )
          else
            _buildStructuredNutrition(context, gc, palette, tables),
        ],
      ),
    );
  }

  Widget _buildStructuredNutrition(
    BuildContext context,
    AppColors gc,
    ResultPalette palette,
    List<LabelNutritionTableV2> tables,
  ) {
    final table = tables[_selectedTableIdx.clamp(0, tables.length - 1)];
    final selectedCol = table.columns.where((c) => c.id == _selectedColId).firstOrNull ?? table.columns.first;
    final refCols = table.columns.where((c) => c.kind == LabelColumnKind.referencePercent).toList();
    final compatSource = _compatibleMassSource(table);
    final servingCol = table.columns.where((c) => c.basis == LabelColumnBasis.serving && c.kind == LabelColumnKind.amount).firstOrNull;
    final packCol = table.columns.where((c) => c.basis == LabelColumnBasis.pack && c.kind == LabelColumnKind.amount).firstOrNull;
    final netQty = widget.details.metadata.netQuantityRaw != null
        ? LabelIntelligenceEngine.parsePackOrServingQuantity(widget.details.metadata.netQuantityRaw)
        : null;
    final packMass = netQty != null && netQty.value != null && compatSource != null &&
            ((LabelIntelligenceEngine.isMassUnit(netQty.unit) && compatSource.unit == 'g') ||
                (LabelIntelligenceEngine.isVolumeUnit(netQty.unit) && compatSource.unit == 'mL'))
        ? (LabelIntelligenceEngine.isMassUnit(netQty.unit)
            ? LabelIntelligenceEngine.massToGrams(netQty.value!, netQty.unit!)
            : LabelIntelligenceEngine.volumeToMl(netQty.value!, netQty.unit!))
        : null;
    final canFullPack = packCol != null || (compatSource != null && packMass != null);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    String? activeModeLabel;
    if (_mode == _ServingMode.customGrams && compatSource != null) {
      activeModeLabel = 'Calculated for ${LabelIntelligenceEngine.formatCleanNumber(_customGrams)} ${compatSource.unit} (${_prepName(table.state)})';
    } else if (_mode == _ServingMode.customServings) {
      activeModeLabel = 'Calculated for ${LabelIntelligenceEngine.formatCleanNumber(_servingMultiplier)}× serving (${_prepName(table.state)})';
    } else if (_mode == _ServingMode.fullPack) {
      activeModeLabel = packCol != null ? 'Printed full pack' : 'Calculated full pack (${widget.details.metadata.netQuantityRaw ?? ""})';
    } else {
      activeModeLabel = 'Printed · ${selectedCol.rawHeader.isNotEmpty ? selectedCol.rawHeader : selectedCol.basis.name}';
    }

    // Extract top macro rows for MacroArcReveal (strictly printed amount basis)
    final macroPreview = <({String label, double grams, Color color})>[];
    final amountColForArc = selectedCol.kind == LabelColumnKind.amount
        ? selectedCol
        : (table.columns
                .where((c) =>
                    c.kind == LabelColumnKind.amount &&
                    (c.basis == LabelColumnBasis.per100g ||
                        c.basis == LabelColumnBasis.per100mL ||
                        c.basis == LabelColumnBasis.serving ||
                        c.basis == LabelColumnBasis.pack))
                .firstOrNull ??
            table.columns.where((c) => c.kind == LabelColumnKind.amount).firstOrNull);
    if (amountColForArc != null && amountColForArc.basis == LabelColumnBasis.per100g) {
      var colorIdx = 0;
      for (final r in table.rows) {
        if (!const {'protein', 'carbohydrates', 'total_fat', 'dietary_fiber'}.contains(r.canonicalId)) continue;
        final cell = r.cells[amountColForArc.id];
        if (cell?.value != null && cell?.unit == 'g' && cell!.qualifier == LabelValueQualifier.exact && !cell.ambiguousNumber && cell.value! <= 100) {
          macroPreview.add((label: r.name, grams: cell.value!, color: palette.colorAt(colorIdx++)));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Preparation state tabs when multiple tables exist (never mix as_sold vs as_prepared)
        if (tables.length > 1) ...[
          Text('PREPARATION STATE (SEPARATE TABLES)', style: AppTheme.label(10.5, color: gc.textSecondary)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < tables.length; i++)
                _ChoicePill(
                  label: _prepName(tables[i].state),
                  selected: _selectedTableIdx == i,
                  gc: gc,
                  onTap: () => setState(() {
                    _selectedTableIdx = i;
                    _selectedColId = tables[i].columns.first.id;
                    _mode = _ServingMode.printedColumn;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],

        // Printed columns switcher
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final col in table.columns)
              _ChoicePill(
                label: col.rawHeader.isNotEmpty ? col.rawHeader : col.basis.name,
                selected: _mode == _ServingMode.printedColumn && selectedCol.id == col.id,
                gc: gc,
                onTap: () => setState(() {
                  _selectedColId = col.id;
                  _mode = _ServingMode.printedColumn;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Interactive Offline Serving Calculator Controls
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: gc.bgRaised2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: gc.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('SERVING VIEW (OFFLINE CALCULATION)', style: AppTheme.label(10.5, color: gc.textSecondary)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (compatSource != null)
                    _ChoicePill(
                      label: '100 ${compatSource.unit}',
                      selected: _mode == _ServingMode.customGrams && (_customGrams - 100.0).abs() < 0.01,
                      gc: gc,
                      onTap: () => setState(() {
                        _mode = _ServingMode.customGrams;
                        _customGrams = 100.0;
                        _customAmountError = null;
                        _amountCtrl.text = '100';
                      }),
                    ),
                  if (servingCol != null)
                    _ChoicePill(
                      label: '1 serving',
                      selected: _mode == _ServingMode.customServings && (_servingMultiplier - 1.0).abs() < 0.01,
                      gc: gc,
                      onTap: () => setState(() {
                        _mode = _ServingMode.customServings;
                        _servingMultiplier = 1.0;
                      }),
                    ),
                  if (servingCol != null)
                    _ChoicePill(
                      label: '2 servings',
                      selected: _mode == _ServingMode.customServings && (_servingMultiplier - 2.0).abs() < 0.01,
                      gc: gc,
                      onTap: () => setState(() {
                        _mode = _ServingMode.customServings;
                        _servingMultiplier = 2.0;
                      }),
                    ),
                  if (canFullPack)
                    _ChoicePill(
                      label: 'Full pack',
                      selected: _mode == _ServingMode.fullPack,
                      gc: gc,
                      onTap: () => setState(() => _mode = _ServingMode.fullPack),
                    ),
                ],
              ),
              if (compatSource != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: 'Custom quantity in ${compatSource.unit}',
                        child: TextField(
                          controller: _amountCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: AppTheme.f(13.5, color: gc.text),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Custom ${compatSource.unit} (e.g. 40)',
                            hintStyle: AppTheme.body(12.5, color: gc.textSecondary),
                            filled: true,
                            fillColor: gc.bgRaised,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: _customAmountError != null ? gc.danger : gc.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: _customAmountError != null ? gc.danger : gc.border),
                            ),
                          ),
                          onChanged: (txt) {
                            final trimmed = txt.trim();
                            if (trimmed.isEmpty) {
                              setState(() => _customAmountError = null);
                              return;
                            }
                            final parsed = double.tryParse(trimmed.replaceAll(',', '.'));
                            if (parsed != null && parsed > 0 && parsed <= 10000) {
                              setState(() {
                                _mode = _ServingMode.customGrams;
                                _customGrams = parsed;
                                _customAmountError = null;
                              });
                            } else {
                              setState(() {
                                _customAmountError =
                                    'Enter a valid amount between 0.1 and 10,000 ${compatSource.unit}.';
                              });
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                if (_customAmountError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _customAmountError!,
                    style: AppTheme.caption(11.5, weight: FontWeight.w600, color: gc.danger),
                  ),
                ],
              ] else if (servingCol != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Serving weight/volume not printed — count-based servings only.',
                  style: AppTheme.caption(11.5, color: gc.textSecondary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Macro Arc Reveal for printed amount basis
        if (macroPreview.isNotEmpty) ...[
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _arcCurve,
              builder: (context, _) {
                final denom = math.max(
                  100.0,
                  macroPreview.fold<double>(0.0, (s, e) => s + e.grams),
                );
                return Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final m in macroPreview)
                      SizedBox(
                        width: 72,
                        child: Column(
                          children: [
                            SizedBox(
                              width: 50,
                              height: 50,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CustomPaint(
                                    size: const Size(50, 50),
                                    painter: MacroArcPainter(
                                      fraction: (m.grams / denom).clamp(0.0, 1.0) * _arcCurve.value,
                                      color: m.color,
                                      trackColor: palette.trackBg,
                                    ),
                                  ),
                                  Text(
                                    '${LabelIntelligenceEngine.formatCleanNumber(m.grams)}g',
                                    style: AppTheme.f(11, weight: FontWeight.w800, color: gc.text),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              m.label,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              style: AppTheme.caption(11, color: gc.textSecondary),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Active mode & provenance indicator
        AnimatedSwitcher(
          duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          child: Container(
            key: ValueKey(activeModeLabel),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _mode == _ServingMode.printedColumn ? gc.bgRaised2 : gc.accentSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              activeModeLabel,
              style: AppTheme.caption(
                11.5,
                weight: FontWeight.w700,
                color: _mode == _ServingMode.printedColumn ? gc.textSecondary : gc.accent,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Nutrient Rows
        for (final row in table.rows)
          _buildNutrientRow(
            context: context,
            gc: gc,
            table: table,
            row: row,
            selectedCol: selectedCol,
            refCols: refCols,
            compatSource: compatSource,
            servingCol: servingCol,
            packCol: packCol,
            packMass: packMass,
            reduceMotion: reduceMotion,
          ),

        if (table.footnotes.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final fn in table.footnotes)
            Text(
              fn,
              style: AppTheme.caption(11.5, color: gc.textSecondary, height: 1.35),
            ),
        ],
      ],
    );
  }

  Widget _buildNutrientRow({
    required BuildContext context,
    required AppColors gc,
    required LabelNutritionTableV2 table,
    required LabelNutritionRowV2 row,
    required LabelNutritionColumn selectedCol,
    required List<LabelNutritionColumn> refCols,
    required ({double qty, String unit, LabelColumnBasis basis, LabelNutritionColumn sourceCol})? compatSource,
    required LabelNutritionColumn? servingCol,
    required LabelNutritionColumn? packCol,
    required double? packMass,
    required bool reduceMotion,
  }) {
    final isSubRow = row.parentRowId != null;
    String displayValue = '—';
    String provenanceTag = '';

    if (_mode == _ServingMode.printedColumn) {
      final cell = row.cells[selectedCol.id];
      if (cell != null && cell.qualifier != LabelValueQualifier.unknown) {
        if (_showKjEnergy && row.canonicalId == 'energy' && cell.unit == 'kcal' && cell.value != null && !cell.ambiguousNumber && cell.qualifier == LabelValueQualifier.exact) {
          final kj = LabelIntelligenceEngine.roundClean(cell.value! * 4.184, 1);
          displayValue = '${LabelIntelligenceEngine.formatCleanNumber(kj)} kJ';
          provenanceTag = 'Calculated from kcal';
        } else {
          displayValue = cell.raw ?? '—';
          provenanceTag = selectedCol.kind == LabelColumnKind.referencePercent
              ? (selectedCol.reference ?? '% ref')
              : 'Printed';
        }
      }
    } else if (_mode == _ServingMode.customGrams && compatSource != null) {
      final srcCell = row.cells[compatSource.sourceCol.id];
      if (srcCell != null) {
        final scaled = LabelIntelligenceEngine.scaleQuantity(
          srcCell,
          compatSource.qty,
          _customGrams,
          sourcePrepState: table.state,
          targetPrepState: table.state,
        );
        if (scaled.allowed && scaled.formatted != null) {
          displayValue = scaled.formatted!;
          provenanceTag = scaled.derived ? 'Calculated' : 'Printed';
        } else if (srcCell.qualifier == LabelValueQualifier.trace) {
          displayValue = 'Trace';
          provenanceTag = 'Printed';
        }
      }
    } else if (_mode == _ServingMode.customServings && servingCol != null) {
      final srcCell = row.cells[servingCol.id];
      if (srcCell != null) {
        final scaled = LabelIntelligenceEngine.scaleQuantity(srcCell, 1.0, _servingMultiplier);
        if (scaled.allowed && scaled.formatted != null) {
          displayValue = scaled.formatted!;
          provenanceTag = (_servingMultiplier - 1.0).abs() < 0.01 ? 'Printed' : 'Calculated';
        }
      }
    } else if (_mode == _ServingMode.fullPack) {
      if (packCol != null && row.cells[packCol.id]?.raw != null) {
        displayValue = row.cells[packCol.id]!.raw!;
        provenanceTag = 'Printed pack';
      } else if (compatSource != null && packMass != null) {
        final srcCell = row.cells[compatSource.sourceCol.id];
        if (srcCell != null) {
          final isApproxPack = widget.details.metadata.servingsPerContainerRaw?.contains('about') == true ||
              widget.details.metadata.servingsPerContainerRaw?.contains('~') == true;
          final scaled = LabelIntelligenceEngine.scaleQuantity(
            srcCell,
            compatSource.qty,
            packMass,
            approximateFactor: isApproxPack,
          );
          if (scaled.allowed && scaled.formatted != null) {
            displayValue = scaled.formatted!;
            provenanceTag = isApproxPack ? 'Approx. calculated' : 'Calculated';
          }
        }
      }
    }

    // Optional reference percentage bar matching this row (never cap data, cap visual track at 100%)
    final refCell = refCols.isNotEmpty ? row.cells[refCols.first.id] : null;
    final refPct = refCell?.value;

    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: 5,
        bottom: 5,
        start: isSubRow ? 14.0 : 0.0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  isSubRow ? '↳ ${row.name}' : row.name,
                  style: AppTheme.body(
                    isSubRow ? 12.5 : 13.5,
                    color: isSubRow ? gc.textSecondary : gc.text,
                    weight: isSubRow ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    AnimatedSwitcher(
                      duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
                      child: Text(
                        displayValue,
                        key: ValueKey('${row.id}:$displayValue:$provenanceTag'),
                        textAlign: TextAlign.end,
                        style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text),
                      ),
                    ),
                    if (provenanceTag.isNotEmpty)
                      Text(
                        provenanceTag,
                        style: AppTheme.caption(10.5, color: gc.textSecondary),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (refPct != null && _mode == _ServingMode.printedColumn && selectedCol.kind == LabelColumnKind.amount) ...[
            const SizedBox(height: 3),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 4,
                      child: Stack(
                        children: [
                          Positioned.fill(child: ColoredBox(color: gc.bgRaised2)),
                          FractionallySizedBox(
                            widthFactor: (refPct / 100.0).clamp(0.0, 1.0),
                            heightFactor: 1.0,
                            child: ColoredBox(color: refPct > 100 ? gc.warn : gc.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${LabelIntelligenceEngine.formatCleanNumber(refPct)}% ${refCols.first.reference ?? "ref"}',
                  style: AppTheme.caption(10.5, color: refPct > 100 ? gc.warn : gc.textSecondary),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  String _prepName(LabelPrepState s) => switch (s) {
    LabelPrepState.asSold => 'As sold',
    LabelPrepState.asPrepared => 'As prepared',
    LabelPrepState.unknown => 'Declared',
  };
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.gc,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AppColors gc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? gc.accentSoft : gc.bgRaised,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? gc.accent : gc.border),
          ),
          child: Text(
            label,
            style: AppTheme.f(
              12,
              weight: FontWeight.w700,
              color: selected ? gc.accent : gc.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class MacroArcPainter extends CustomPainter {
  MacroArcPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;
    const stroke = 5.0;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    final sweep = fraction.clamp(0.0, 1.0) * 2 * math.pi;
    if (sweep > 0.001) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant MacroArcPainter old) =>
      old.fraction != fraction || old.color != color || old.trackColor != trackColor;
}
