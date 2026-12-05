import '../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/food_contracts.dart';
import '../services/food_scan_service.dart';
import '../state/fit_state.dart';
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

  /// Splits comma/semicolon-separated ingredient statements outside (), [], and {} (UI-038, R3-013).
  static List<String> parseStructuredIngredients(List<String> raw) {
    final out = <String>[];
    for (final entry in raw) {
      final buf = StringBuffer();
      final stack = <String>[];
      for (final rune in entry.runes) {
        final ch = String.fromCharCode(rune);
        if (ch == '(' || ch == '[' || ch == '{') {
          stack.add(ch);
        } else if (ch == ')' || ch == ']' || ch == '}') {
          final expectedOpen = ch == ')' ? '(' : (ch == ']' ? '[' : '{');
          if (stack.isNotEmpty && stack.last == expectedOpen) {
            stack.removeLast();
          } else if (stack.contains(expectedOpen)) {
            while (stack.isNotEmpty && stack.last != expectedOpen) {
              stack.removeLast();
            }
            if (stack.isNotEmpty) stack.removeLast();
          }
        }
        if ((ch == ',' || ch == ';') && stack.isEmpty) {
          final item = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
          if (item.isNotEmpty) out.add(item);
          buf.clear();
        } else {
          buf.write(ch);
        }
      }
      final tail = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (tail.isNotEmpty) out.add(tail);
    }
    return out;
  }

  /// Deduplicates notes and preference matches per allergen and evidence category (R3-014).
  static List<String> distinctNotes(List<String> raw) {
    final seenExact = <String>{};
    final prefBuckets = <String, ({String templatePrefix, String templateSuffix, List<String> terms})>{};
    final orderedEntries = <({String? bucketKey, String? literal})>[];
    const genericTrailing =
        'automated label analysis can miss text and does not establish safety. check the physical packaging.';
    final prefRe = RegExp(
      r'^(Your (.+?) preference: possible ingredient match|A contains statement mentions your (.+?) preference|A may-contain or cross-contact statement mentions your (.+?) preference)\s*\(([^)]+)\)(.*)$',
      caseSensitive: false,
    );

    for (final item in raw) {
      final cleaned = item
          .replaceAll(RegExp(r'\s*automated[^.]*check the physical packaging\.?', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s*check (the )?(original|physical) packaging\.?$', caseSensitive: false), '')
          .trim();
      if (cleaned.isEmpty) continue;
      final lower = cleaned.toLowerCase();
      if (lower == genericTrailing) continue;

      final prefMatch = prefRe.firstMatch(cleaned);
      if (prefMatch != null) {
        final allergen = (prefMatch.group(2) ?? prefMatch.group(3) ?? prefMatch.group(4) ?? '').trim().toLowerCase();
        final category = prefMatch.group(2) != null
            ? 'ingredient'
            : (prefMatch.group(3) != null ? 'contains' : 'may_contain');
        final bucketKey = 'pref:$allergen:$category';
        final terms = prefMatch
            .group(5)!
            .split(',')
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .toList();
        final existing = prefBuckets[bucketKey];
        if (existing == null) {
          prefBuckets[bucketKey] = (
            templatePrefix: prefMatch.group(1)!,
            templateSuffix: prefMatch.group(6) ?? '',
            terms: List<String>.of(terms),
          );
          orderedEntries.add((bucketKey: bucketKey, literal: null));
        } else {
          final seenTerms = existing.terms.map((t) => t.toLowerCase()).toSet();
          for (final term in terms) {
            if (seenTerms.add(term.toLowerCase())) existing.terms.add(term);
          }
        }
        continue;
      }

      if (seenExact.add(lower)) {
        orderedEntries.add((bucketKey: null, literal: cleaned));
      }
    }

    return [
      for (final entry in orderedEntries)
        if (entry.bucketKey != null)
          () {
            final b = prefBuckets[entry.bucketKey!]!;
            return '${b.templatePrefix} (${b.terms.join(', ')})${b.templateSuffix}';
          }()
        else
          entry.literal!,
    ];
  }

  @override
  State<FoodResultScreen> createState() => _FoodResultScreenState();
}

class _FoodResultScreenState extends State<FoodResultScreen> {
  late final String _ownerUid = FoodRepository.instance.account.uid;
  bool _catalogReady = false;
  bool _showRawIngredients = false;

  FoodScanResult get result => widget.result;
  VoidCallback? get onRetake => widget.onRetake;

  @override
  void initState() {
    super.initState();
    FoodScanService.ensureAdditiveCatalogLoaded().then((_) {
      if (mounted) setState(() => _catalogReady = true);
    });
  }

  List<String> _structuredIngredients(List<String> raw) => FoodResultScreen.parseStructuredIngredients(raw);

  List<String> _distinctNotes(List<String> raw) => FoodResultScreen.distinctNotes(raw);

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    // Reference _catalogReady so catalog load triggers rebuild of additive chips.
    final _ = _catalogReady;
    final inspection = FoodScanService.inspectAdditives(result.ingredients, serverAdditives: result.additives);
    final matchedNames = {for (final e in inspection.matchedEntries) e.name};
    final extraServerAdditives = [
      for (final a in result.additives)
        if (!matchedNames.contains(a) && !inspection.unrecognizedCodes.contains(a)) a,
    ];
    final totalDetectedAdditives =
        inspection.matchedEntries.length + inspection.unrecognizedCodes.length + extraServerAdditives.length;
    final notes = _distinctNotes(result.warnings);
    final structuredIngredients = _structuredIngredients(result.ingredients);
    final hasAnyStatements = result.containsStatements.isNotEmpty || result.mayContainStatements.isNotEmpty;

    return Scaffold(
      backgroundColor: gc.bg,
      body: RiseScope(
        id: 'food_result',
        child: SheetPage(
          title: t.foodLabelAnalysis,
          eyebrow: 'EATINFORMED',
          onBack: () => Navigator.of(context).pop(),
          children: [
            // Product Header Card (responsive badges for 320 dp / 2x text scale - UI-041)
            LayoutBuilder(
              builder: (context, constraints) {
                final stackBadges = constraints.maxWidth < 330 || MediaQuery.textScalerOf(context).scale(14) > 20;
                final badges = Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: stackBadges ? WrapAlignment.start : WrapAlignment.end,
                  children: [
                    if (result.novaGroup != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                          color: gc.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: gc.accent, width: 1.2),
                        ),
                        child: Text(
                          'Rating ${result.healthRating}',
                          style: AppTheme.f(12.5, weight: FontWeight.w800, color: gc.accent),
                        ),
                      ),
                  ],
                );
                final titleBlock = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (result.normalizedBrand != null) ...[
                      Text(
                        result.normalizedBrand!.toUpperCase(),
                        style: AppTheme.label(11, color: gc.textSecondary, letterSpacing: 1.2),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      result.productName,
                      style: AppTheme.title(22, color: gc.text, height: 1.18),
                    ),
                  ],
                );
                return Container(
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
                      if (stackBadges) ...[
                        titleBlock,
                        if (result.novaGroup != null || result.healthRating != null) ...[
                          const SizedBox(height: 12),
                          badges,
                        ],
                      ] else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: titleBlock),
                            if (result.novaGroup != null || result.healthRating != null) ...[
                              const SizedBox(width: 12),
                              badges,
                            ],
                          ],
                        ),
                      if (result.isFixture) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: gc.bgRaised2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: gc.border),
                          ),
                          child: Text(
                            'SAMPLE PREVIEW · DEMO DATA (NOT FROM PHOTO)',
                            style: AppTheme.label(10.5, color: gc.textSecondary, letterSpacing: 0.7),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpacing.cardGap),

            // Declared Allergens & Cross-Contact Declarations (UI-037, UI-043)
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
                        hasAnyStatements ? PhosphorIconsBold.warningCircle : PhosphorIconsRegular.shieldCheck,
                        size: 18,
                        color: hasAnyStatements ? gc.warn : gc.textSecondary,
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
                  if (result.allergenEvidenceStatus == 'partial' ||
                      result.allergenEvidenceStatus == 'unreadable') ...[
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

            // Analysis Notes (UI-037, UI-043, UI-051)
            if (notes.isNotEmpty)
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
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(color: gc.warn, shape: BoxShape.circle),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                note,
                                style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.text),
                              ),
                            ),
                          ],
                        ),
                      ),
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
                  color: gc.accentSoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: gc.accent.withValues(alpha: 0.4), width: 1.2),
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
            const SizedBox(height: AppSpacing.cardGap),

            // Additives & INS / E-Numbers Section (UI-036, UI-039, UI-041)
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
                  LayoutBuilder(
                    builder: (context, bounds) => SizedBox(
                      width: bounds.maxWidth,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            t.foodAdditivesSectionTitle,
                            style: AppTheme.label(14.5, color: gc.text),
                          ),
                          Text(
                            t.foodAdditivesDetectedCount(totalDetectedAdditives),
                            style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!inspection.hasAny && extraServerAdditives.isEmpty)
                    Text(
                      result.ingredients.isEmpty
                          ? 'Additive data is not available because no ingredients were extracted.'
                          : 'No recognized additive names or INS/E codes were found in the extracted ingredients. Automated extraction may be incomplete.',
                      style: AppTheme.body(13.5, color: gc.textSecondary),
                    )
                  else ...[
                    LayoutBuilder(
                      builder: (context, chipBounds) => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in inspection.matchedEntries)
                            _AdditiveChip(
                              maxWidth: chipBounds.maxWidth,
                              title: entry.name,
                              subtitle: [entry.code, entry.category].where((s) => s.isNotEmpty).join(' · '),
                              isUnknownCode: false,
                              gc: gc,
                              onTap: () => showAdditiveDetail(
                                context,
                                name: entry.name,
                                code: entry.code,
                                category: entry.category,
                                identifiedOnLabel: true,
                              ),
                            ),
                          for (final code in inspection.unrecognizedCodes)
                            _AdditiveChip(
                              maxWidth: chipBounds.maxWidth,
                              title: code,
                              subtitle: 'Code visible on label · Not in offline catalog',
                              isUnknownCode: true,
                              gc: gc,
                              onTap: () => showAdditiveDetail(
                                context,
                                name: code,
                                category: 'Extracted label code (not in offline catalog)',
                                identifiedOnLabel: true,
                              ),
                            ),
                          for (final extra in extraServerAdditives)
                            _AdditiveChip(
                              maxWidth: chipBounds.maxWidth,
                              title: extra,
                              subtitle: 'Reported in scan analysis',
                              isUnknownCode: false,
                              gc: gc,
                              onTap: () => showAdditiveDetail(context, name: extra, identifiedOnLabel: true),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.cardGap),

            // Declared Ingredients Section (UI-038)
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
                    children: [
                      Expanded(
                        child: Text(
                          t.foodDeclaredIngredientsTitle,
                          style: AppTheme.label(14.5, color: gc.text),
                        ),
                      ),
                      if (result.ingredients.isNotEmpty)
                        Semantics(
                          button: true,
                          label: _showRawIngredients ? 'Show formatted ingredients' : 'View raw extracted text',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => _showRawIngredients = !_showRawIngredients),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              child: Text(
                                _showRawIngredients ? 'Structured view' : 'Raw text',
                                style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.accent),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (result.ingredients.isEmpty)
                    Text(
                      'No ingredient text was extracted from this photo.',
                      style: AppTheme.body(13.5, color: gc.textSecondary),
                    )
                  else if (_showRawIngredients)
                    SelectableText(
                      result.ingredients.join(', '),
                      style: AppTheme.body(13.5, color: gc.text, height: 1.5),
                    )
                  else
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < structuredIngredients.length; i++)
                          Padding(
                            padding: EdgeInsets.only(bottom: i < structuredIngredients.length - 1 ? 6 : 0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 7),
                                  child: Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(color: gc.textSecondary, shape: BoxShape.circle),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    structuredIngredients[i],
                                    style: AppTheme.body(13.5, weight: FontWeight.w500, color: gc.text),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.cardGap),

            // Nutrition Facts Card (always explains availability - UI-042)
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
                    t.foodNutritionFactsTitle,
                    style: AppTheme.label(14.5, color: gc.text),
                  ),
                  const SizedBox(height: 10),
                  if (result.nutrition.isEmpty)
                    Text(
                      t.foodNutritionMissing,
                      style: AppTheme.body(13.5, color: gc.textSecondary),
                    )
                  else
                    for (final entry in result.nutrition.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                                style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text, height: 1.3),
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.cardGap),

            // Caution Note (high contrast - UI-039)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                t.foodCautionBanner,
                style: AppTheme.caption(12.5, color: gc.textSecondary, height: 1.45),
              ),
            ),
            const SizedBox(height: 20),

            // Saved Status & Actions (clear distinction between saved and unsaved - UI-040)
            Builder(
              builder: (context) {
                final sameAccount = FoodRepository.instance.account.uid == _ownerUid;
                final isAlreadySaved = FoodRepository.instance.scans.any((s) => s.scanId == result.scanId);
                if (isAlreadySaved) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: gc.primaryActionSoft,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: gc.primaryAction.withValues(alpha: 0.45)),
                        ),
                        child: Row(
                          children: [
                            Icon(PhosphorIconsFill.checkCircle, size: 18, color: gc.primaryAction),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Saved on this device',
                                style: AppTheme.f(14, weight: FontWeight.w700, color: gc.text),
                              ),
                            ),
                            TextButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                                fit.goScanHistory();
                              },
                              child: Text(
                                'View history',
                                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.primaryAction),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      PrimaryButton(
                        label: t.done,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                    ],
                  );
                }
                return PrimaryButton(
                  label: result.isFixture
                      ? 'Demo result · cannot save'
                      : (!sameAccount ? 'Account changed · cannot save' : 'Save offline copy'),
                  iconData: PhosphorIconsRegular.bookmarkSimple,
                  onTap: !sameAccount || result.isFixture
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
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                  child: Container(
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: gc.border, width: 1.2),
                    ),
                    child: Text(
                      'Retake Photo',
                      style: AppTheme.f(14, weight: FontWeight.w700, color: gc.text),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Center(
              child: Semantics(
                button: true,
                label: 'Report an issue with this label',
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _reportIssue(context, gc),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                      child: Text(
                        'Report an issue with this label',
                        textAlign: TextAlign.center,
                        style: AppTheme.f(
                          13,
                          weight: FontWeight.w700,
                          color: gc.textSecondary,
                        ).copyWith(decoration: TextDecoration.underline),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 56),
          ],
        ),
      ),
    );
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
              style: AppTheme.body(13, color: gc.textSecondary),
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
                trailing: Icon(PhosphorIconsRegular.caretRight, size: 16, color: gc.textSecondary),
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
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: gc.bgRaised,
                        content: Text(
                          'Support email: support@eatinformed.com (Ref: ${result.scanId})',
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

class _AdditiveChip extends StatelessWidget {
  const _AdditiveChip({
    required this.maxWidth,
    required this.title,
    required this.subtitle,
    required this.isUnknownCode,
    required this.gc,
    required this.onTap,
  });

  final double maxWidth;
  final String title;
  final String subtitle;
  final bool isUnknownCode;
  final AppColors gc;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title, $subtitle',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth, minHeight: AppSpacing.minTarget),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isUnknownCode ? gc.warn.withValues(alpha: 0.12) : gc.bgRaised2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: isUnknownCode ? gc.warn.withValues(alpha: 0.45) : gc.border, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        softWrap: true,
                        style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text, height: 1.25),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          softWrap: true,
                          style: AppTheme.caption(11.5, color: gc.textSecondary, height: 1.25),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(PhosphorIconsRegular.arrowUpRight, size: 14, color: gc.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
