import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../models/food_contracts.dart';
import '../services/food_scan_service.dart';
import '../services/label_intelligence.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogs.dart';
import '../widgets/entrance.dart';
import '../widgets/food_result/additive_metadata_and_actions.dart';
import '../widgets/food_result/allergen_and_notes_card.dart';
import '../widgets/food_result/composition_section.dart';
import '../widgets/food_result/ingredient_explorer_card.dart';
import '../widgets/food_result/nutrition_calculator_section.dart';
import '../widgets/photo_source_sheet.dart';
import '../widgets/sheet_page.dart';
import '../widgets/ui_kit.dart';
import 'food_compare_screen.dart';

class FoodResultScreen extends StatefulWidget {
  const FoodResultScreen({
    super.key,
    required this.result,
    this.onRetake,
    this.onEnrichPanel,
  });

  final FoodScanResult result;
  final VoidCallback? onRetake;
  final Future<FoodScanResult?> Function(FoodScanResult current, String panelType)? onEnrichPanel;

  /// Splits comma/semicolon-separated ingredient statements outside (), [], and {} (UI-038, R3-013).
  static List<String> parseStructuredIngredients(List<String> raw) {
    final out = <String>[];
    for (final entry in raw) {
      out.addAll(LabelIntelligenceEngine.splitBalancedList(entry));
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
  late final int _ownerGeneration = FoodRepository.instance.accountGeneration;
  late FoodScanResult _result = widget.result;
  bool _catalogReady = false;
  bool _enriching = false;
  String? _pendingEnrichKey;
  String? _pendingEnrichPanelType;
  String? _pendingEnrichPath;

  FoodScanResult get result => _result;
  VoidCallback? get onRetake => widget.onRetake;

  @override
  void initState() {
    super.initState();
    FoodScanService.ensureAdditiveCatalogLoaded().then((_) {
      if (mounted) setState(() => _catalogReady = true);
    });
  }

  Future<void> _handleEnrichPanel(String panelType) async {
    if (_enriching || _result.isFixture) return;
    setState(() => _enriching = true);
    final gc = context.gc;
    try {
      if (widget.onEnrichPanel != null) {
        final updated = await widget.onEnrichPanel!(_result, panelType);
        if (updated != null &&
            mounted &&
            FoodRepository.instance.account.uid == _ownerUid &&
            FoodRepository.instance.accountGeneration == _ownerGeneration) {
          setState(() => _result = updated);
        }
        return;
      }

      // Disclose 1-credit enrichment cost before capturing/uploading another panel (D7-024).
      final approved = await askConfirm(
        context,
        title: 'Add ${panelType[0].toUpperCase()}${panelType.substring(1)} Panel?',
        body: 'Adding another panel photo analyzes it with your existing scan and uses 1 scan credit.',
        confirmLabel: 'Choose Photo (1 Credit)',
      );
      if (!approved || !mounted) return;

      final source = await pickPhotoSource(context);
      if (source == null || !mounted) return;
      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(source: source, maxWidth: 2048, maxHeight: 2048);
      if (picked == null ||
          !mounted ||
          FoodRepository.instance.account.uid != _ownerUid ||
          FoodRepository.instance.accountGeneration != _ownerGeneration) {
        return;
      }
      if (_pendingEnrichPath != picked.path || _pendingEnrichPanelType != panelType) {
        _pendingEnrichPath = picked.path;
        _pendingEnrichPanelType = panelType;
        _pendingEnrichKey = FoodScanService.instance.newSubmissionKey();
      }
      FoodScanSubmission submission;
      try {
        submission = await FoodScanService.instance.enrichScanPanel(
          File(picked.path),
          baseScanId: _result.scanId,
          panelType: panelType,
          idempotencyKey: _pendingEnrichKey,
        );
      } on FoodScanFailure catch (e) {
        if (e.code == 'panel_conflict' && mounted) {
          final forceMerge = await askConfirm(
            context,
            title: 'Different Product Details Detected',
            body: '${e.message} Merge this panel anyway?',
            confirmLabel: 'Merge Anyway',
          );
          if (!forceMerge || !mounted) return;
          _pendingEnrichKey = FoodScanService.instance.newSubmissionKey();
          submission = await FoodScanService.instance.enrichScanPanel(
            File(picked.path),
            baseScanId: _result.scanId,
            panelType: panelType,
            idempotencyKey: _pendingEnrichKey,
            confirmConflict: true,
          );
        } else {
          rethrow;
        }
      }
      if (!mounted ||
          FoodRepository.instance.account.uid != _ownerUid ||
          FoodRepository.instance.accountGeneration != _ownerGeneration) {
        return;
      }

      var isQuarantined = _isLatestPanelQuarantined(submission.result);
      if (isQuarantined && mounted) {
        final forceMerge = await askConfirm(
          context,
          title: 'Different Product Details Detected',
          body:
              'The extra $panelType panel appears to belong to a different product or pack size and was quarantined unmerged. Merge it into this report anyway (uses 1 scan credit)?',
          confirmLabel: 'Merge Anyway',
        );
        if (forceMerge && mounted) {
          _pendingEnrichKey = FoodScanService.instance.newSubmissionKey();
          submission = await FoodScanService.instance.enrichScanPanel(
            File(picked.path),
            baseScanId: _result.scanId,
            panelType: panelType,
            idempotencyKey: _pendingEnrichKey,
            confirmConflict: true,
          );
          isQuarantined = _isLatestPanelQuarantined(submission.result);
        }
      }
      if (!mounted ||
          FoodRepository.instance.account.uid != _ownerUid ||
          FoodRepository.instance.accountGeneration != _ownerGeneration) {
        return;
      }

      // Preserve primary image path & durable per-panel photos keyed by unique panel ID (D7-029).
      final existingPanelImages = Map<String, dynamic>.from(
        (_result.labelDetails?['localPanelImages'] as Map?) ?? const {},
      );
      if (_result.imagePath != null && _result.imagePath!.isNotEmpty) {
        existingPanelImages.putIfAbsent(
          'primary',
          () => {'panelId': 'primary', 'panelType': 'primary', 'path': _result.imagePath!},
        );
      }
      final newPanelImages = submission.result.labelDetails?['localPanelImages'];
      if (newPanelImages is Map) {
        existingPanelImages.addAll(Map<String, dynamic>.from(newPanelImages));
      }
      final mergedDetails = {
        ...?submission.result.labelDetails,
        'localPanelImages': existingPanelImages,
      };
      final hydrated = submission.result.copyWith(
        imagePath: _result.imagePath ?? submission.result.imagePath,
        labelDetails: mergedDetails,
      );
      _pendingEnrichKey = null;
      _pendingEnrichPath = null;
      _pendingEnrichPanelType = null;
      FoodRepository.instance.mergeHistoryDetail(hydrated);
      setState(() => _result = hydrated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: gc.bgRaised,
          content: Text(
            isQuarantined
                ? 'Additional $panelType panel quarantined without merging values.'
                : 'Added $panelType panel cleanly (Rev ${hydrated.revision}).',
            style: AppTheme.f(13, color: gc.text),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      if (error is FoodScanFailure && error.terminal) {
        _pendingEnrichKey = null;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: gc.bgRaised,
          content: Text(
            error.toString().replaceFirst('Exception: ', ''),
            style: AppTheme.f(13, color: gc.text),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _enriching = false);
    }
  }

  bool _isLatestPanelQuarantined(FoodScanResult scan) {
    final details = scan.labelDetails;
    if (details == null) return false;
    if (details['panelQuarantined'] == true) return true;
    final panels = details['sourcePanels'];
    if (panels is List && panels.isNotEmpty && panels.last is Map) {
      return (panels.last as Map)['quarantined'] == true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final _ = _catalogReady;

    return ListenableBuilder(
      listenable: FoodRepository.instance,
      builder: (context, _) {
        final annotation = FoodRepository.instance.annotationFor(result.scanId);
        final details = ParsedLabelDetails.fromResult(result);
        final inspection = FoodScanService.inspectAdditives(result.ingredients, serverAdditives: result.additives);
        final matchedNames = {for (final e in inspection.matchedEntries) e.name};
        final extraServerAdditives = [
          for (final a in result.additives)
            if (!matchedNames.contains(a) && !inspection.unrecognizedCodes.contains(a)) a,
        ];
        final notes = FoodResultScreen.distinctNotes(result.warnings);
        final displayName = annotation.correctedProductName ?? result.productName;
        final displayBrand = annotation.correctedBrand ?? result.normalizedBrand;
        final scanKey = '${result.scanId}:rev${details.revision}';

        return Scaffold(
          backgroundColor: gc.bg,
          body: RiseScope(
            id: 'food_result',
            child: SheetPage(
              title: t.foodLabelAnalysis,
              eyebrow: 'EATINFORMED',
              onBack: () => Navigator.of(context).pop(),
              children: [
                // 1. Compact Header Card
                _ProductHeaderCard(
                  result: result,
                  displayName: displayName,
                  displayBrand: displayBrand,
                  details: details,
                  hasCorrections: annotation.hasCorrections,
                  isFavorite: annotation.isFavorite,
                  gc: gc,
                ),
                const SizedBox(height: AppSpacing.cardGap),

                // 2. Immediate Critical Safety, Preference Matches, & Notes (static, never delayed)
                if (details.coverage['ingredients'] == 'unreadable' || details.coverage['allergens'] == 'unreadable') ...[
                  SoftCard(
                    radius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        ExcludeSemantics(
                          child: Image.asset('assets/img/ux-unreadable-label.webp', width: 48, height: 48),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Label text was unreadable in one or more sections. Retake in brighter light or check the physical package.',
                            style: AppTheme.body(13, weight: FontWeight.w600, color: gc.warn, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.cardGap),
                ],
                AllergenAndNotesSection(
                  result: result,
                  notes: notes,
                  conflicts: details.conflicts,
                ),
                const SizedBox(height: AppSpacing.cardGap),

                // 3. Composition Graphs & Accessible Fallback
                if (details.ingredientTree.nodes.isNotEmpty) ...[
                  CompositionSection(
                    scanKey: scanKey,
                    tree: details.ingredientTree,
                  ),
                  const SizedBox(height: AppSpacing.cardGap),
                ],

                // 4. Ingredient Explorer (structured nested order + search/filter + raw text)
                IngredientExplorerCard(
                  result: result,
                  tree: details.ingredientTree,
                  correctedRawText: annotation.correctedIngredientsRaw,
                ),
                const SizedBox(height: AppSpacing.cardGap),

                // 5. Multi-column Nutrition Facts & Offline Serving Calculator
                NutritionCalculatorSection(
                  scanKey: scanKey,
                  result: result,
                  details: details,
                ),
                const SizedBox(height: AppSpacing.cardGap),

                // 6. Additives & Pack/Reference Metadata
                AdditivesAndMetadataSection(
                  result: result,
                  inspection: inspection,
                  extraServerAdditives: extraServerAdditives,
                  metadata: details.metadata,
                ),
                const SizedBox(height: AppSpacing.cardGap),

                // 7. Coverage, Label Evidence, Notes/Corrections, Compare, Share & Actions
                EvidenceAndActionsSection(
                  result: result,
                  details: details,
                  ownerUid: _ownerUid,
                  onRetake: onRetake,
                  onCompare: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => FoodCompareScreen(primaryScan: result),
                    ),
                  ),
                  onEnrichPanel: _enriching ? null : _handleEnrichPanel,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ProductHeaderCard extends StatelessWidget {
  const _ProductHeaderCard({
    required this.result,
    required this.displayName,
    required this.displayBrand,
    required this.details,
    required this.hasCorrections,
    required this.isFavorite,
    required this.gc,
  });

  final FoodScanResult result;
  final String displayName;
  final String? displayBrand;
  final ParsedLabelDetails details;
  final bool hasCorrections;
  final bool isFavorite;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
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
            if (displayBrand != null) ...[
              Text(
                displayBrand!.toUpperCase(),
                style: AppTheme.label(11, color: gc.textSecondary, letterSpacing: 1.2),
              ),
              const SizedBox(height: 4),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    displayName,
                    style: AppTheme.title(22, color: gc.text, height: 1.18),
                  ),
                ),
                if (isFavorite) ...[
                  const SizedBox(width: 8),
                  Icon(PhosphorIconsFill.bookmarkSimple, size: 18, color: gc.accent),
                ],
              ],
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
              if (hasCorrections) ...[
                const SizedBox(height: 10),
                Text(
                  'Includes local manual corrections (original scan preserved)',
                  style: AppTheme.caption(11.5, color: gc.info, weight: FontWeight.w600),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
