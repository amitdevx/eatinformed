import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/l10n.dart';
import '../../models/food_contracts.dart';
import '../../services/food_scan_service.dart';
import '../../services/food_account_media.dart';
import '../../services/label_intelligence.dart';
import '../../state/app_settings.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../additive_detail_sheet.dart';
import '../glass.dart';
import '../ui_kit.dart';

/// Displays verified catalog additives, unknown printed E/INS codes, and label pack/metadata fields.
class AdditivesAndMetadataSection extends StatelessWidget {
  const AdditivesAndMetadataSection({
    super.key,
    required this.result,
    required this.inspection,
    required this.extraServerAdditives,
    required this.metadata,
  });

  final FoodScanResult result;
  final AdditiveInspection inspection;
  final List<String> extraServerAdditives;
  final LabelMetadataV2 metadata;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final totalDetectedAdditives =
        inspection.matchedEntries.length + inspection.unrecognizedCodes.length + extraServerAdditives.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Additives & INS / E-Numbers Section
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
                      Text(t.foodAdditivesSectionTitle, style: AppTheme.label(14.5, color: gc.text)),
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
              else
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
          ),
        ),

        if (metadata.hasAny) ...[
          const SizedBox(height: AppSpacing.cardGap),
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
                    Icon(PhosphorIconsRegular.package, size: 18, color: gc.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pack & Label Reference Details',
                        style: AppTheme.label(14.5, color: gc.text),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (metadata.netQuantityRaw != null) _MetaRow('Net quantity', metadata.netQuantityRaw!, gc),
                if (metadata.drainedQuantityRaw != null)
                  _MetaRow('Drained weight', metadata.drainedQuantityRaw!, gc),
                if (metadata.unitCountRaw != null) _MetaRow('Unit count', metadata.unitCountRaw!, gc),
                if (metadata.multipackUnitQuantityRaw != null)
                  _MetaRow('Multipack unit', metadata.multipackUnitQuantityRaw!, gc),
                if (metadata.servingsPerContainerRaw != null)
                  _MetaRow('Servings / pack', metadata.servingsPerContainerRaw!, gc),
                if (metadata.preparation != null) _MetaRow('Preparation', metadata.preparation!, gc),
                if (metadata.storage != null) _MetaRow('Storage', metadata.storage!, gc),
                if (metadata.dateRaw != null)
                  _MetaRow(
                    'Printed date',
                    metadata.parsedIsoDate != null
                        ? '${metadata.dateRaw} (${metadata.parsedIsoDate})'
                        : metadata.dateRaw!,
                    gc,
                  ),
                if (metadata.batch != null) _MetaRow('Batch / Lot', metadata.batch!, gc),
                if (metadata.license != null) _MetaRow('License / Reg.', metadata.license!, gc),
                if (metadata.manufacturer != null)
                  _MetaRow('Manufacturer / Marketer', metadata.manufacturer!, gc),
                if (metadata.origin != null) _MetaRow('Origin', metadata.origin!, gc),
                if (metadata.mrp != null) _MetaRow('Printed price', metadata.mrp!, gc),
                if (metadata.barcodeRaw != null) _MetaRow('Barcode text', metadata.barcodeRaw!, gc),
                if (metadata.claims.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('UNVERIFIED LABEL CLAIMS', style: AppTheme.label(10.5, color: gc.textSecondary)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in metadata.claims)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: gc.bgRaised2,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: gc.border),
                          ),
                          child: Text(c, style: AppTheme.caption(11.5, color: gc.textSecondary)),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Printed packaging details are transcribed verbatim without independent compliance or expiry verification.',
                  style: AppTheme.caption(11.5, color: gc.textSecondary, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow(this.label, this.value, this.gc);

  final String label;
  final String value;
  final AppColors gc;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(label, style: AppTheme.caption(12.5, color: gc.textSecondary)),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: AppTheme.f(12.5, weight: FontWeight.w600, color: gc.text),
            ),
          ),
        ],
      ),
    );
  }
}

class EvidenceAndActionsSection extends StatefulWidget {
  const EvidenceAndActionsSection({
    super.key,
    required this.result,
    required this.details,
    required this.ownerUid,
    required this.onRetake,
    required this.onCompare,
    required this.onEnrichPanel,
  });

  final FoodScanResult result;
  final ParsedLabelDetails details;
  final String ownerUid;
  final VoidCallback? onRetake;
  final VoidCallback? onCompare;
  final Future<void> Function(String panelType)? onEnrichPanel;

  @override
  State<EvidenceAndActionsSection> createState() => _EvidenceAndActionsSectionState();
}

class _EvidenceAndActionsSectionState extends State<EvidenceAndActionsSection> {
  bool _showEvidencePhoto = false;
  bool _showOcr = false;
  List<({String id, String label, String path})> _availablePhotos = const [];
  String? _selectedPhotoId;

  @override
  void initState() {
    super.initState();
    _refreshLocalPhotos();
  }

  @override
  void didUpdateWidget(covariant EvidenceAndActionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerUid != widget.ownerUid ||
        oldWidget.result.scanId != widget.result.scanId ||
        oldWidget.result.imagePath != widget.result.imagePath ||
        oldWidget.result.revision != widget.result.revision ||
        oldWidget.result.labelDetails != widget.result.labelDetails) {
      _availablePhotos = const [];
      _refreshLocalPhotos();
    }
  }

  Future<void> _refreshLocalPhotos() async {
    final result = widget.result;
    final repo = FoodRepository.instance;
    final owner = widget.ownerUid;
    final generation = repo.accountGeneration;
    final rawCandidates = <({String id, String label, String path})>[];
    final seenPaths = <String>{};
    final rawMap = result.labelDetails?['localPanelImages'];
    if (rawMap is Map) {
      var idx = 1;
      for (final entry in rawMap.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        String? path;
        String label = key;
        if (value is String) {
          path = value;
        } else if (value is Map) {
          if (value['path'] is String) path = value['path'] as String;
          final panelType = value['panelType'] is String ? value['panelType'] as String : key;
          label = panelType == 'primary' ? 'Primary photo' : '$panelType #$idx';
        }
        if (path != null && path.isNotEmpty && seenPaths.add(path)) {
          rawCandidates.add((id: key, label: label, path: path));
          idx++;
        }
      }
    }
    if (result.imagePath != null && result.imagePath!.isNotEmpty && seenPaths.add(result.imagePath!)) {
      rawCandidates.insert(0, (id: 'primary', label: 'Primary photo', path: result.imagePath!));
    }
    final candidates = repo.account.uid != owner
        ? <({String id, String label, String path})>[]
        : (await Future.wait(rawCandidates.map((candidate) async {
            final path = await FoodAccountMedia.resolvePanelEvidence(
              uid: owner, scanId: result.scanId, path: candidate.path,
            );
            return path == null ? null : (id: candidate.id, label: candidate.label, path: path);
          }))).nonNulls.toList();
    if (!mounted || !identical(result, widget.result) || repo.account.uid != owner ||
        repo.accountGeneration != generation) {
      return;
    }
    setState(() {
      _availablePhotos = candidates;
      if (_selectedPhotoId == null || !candidates.any((p) => p.id == _selectedPhotoId)) {
        _selectedPhotoId = candidates.isNotEmpty ? candidates.first.id : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final result = widget.result;
    final details = widget.details;
    final sameAccount = FoodRepository.instance.account.uid == widget.ownerUid;
    final isAlreadySaved = FoodRepository.instance.scans.any((s) => s.scanId == result.scanId);
    final annotation = FoodRepository.instance.annotationFor(result.scanId);
    final local = result.labelDetails?['localObservedEvidence'];
    final evidence = local is Map ? local : result.labelDetails;
    final lines = evidence?['ocrLines'];
    final hasLocalPhoto = sameAccount && _availablePhotos.isNotEmpty;
    final activePhoto = hasLocalPhoto
        ? (_availablePhotos.where((p) => p.id == _selectedPhotoId).firstOrNull ?? _availablePhotos.first)
        : null;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Evidence & Section Coverage Card (R12, LI-08)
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
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Source Evidence · Rev ${details.revision}',
                    style: AppTheme.label(14.5, color: gc.text),
                  ),
                  Text(
                    '${details.sourcePanels.length} panel${details.sourcePanels.length == 1 ? '' : 's'}',
                    style: AppTheme.caption(12, weight: FontWeight.w700, color: gc.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (sameAccount && evidence?['catalogReferenceOnly'] == true)
                Text(evidence?['catalogReviewRequired'] == true
                    ? 'Catalog reference requires review. Check the package.'
                    : 'Barcode matched a catalog reference. Verify the name on the package.',
                  style: AppTheme.body(13, color: gc.textSecondary)),
              if (sameAccount && lines is List && lines.isNotEmpty) ...[
                Pressable(
                  onTap: () => setState(() => _showOcr = !_showOcr),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_showOcr ? 'Hide original OCR' : 'Review original OCR',
                        style: AppTheme.label(14, color: gc.accent)),
                  ),
                ),
                if (_showOcr)
                  SelectableText(
                    ['Unverified text from this photo', for (final line in lines.whereType<Map>())
                      if (line['text'] is String) line['text'] as String].join('\n'),
                    style: AppTheme.body(13, color: gc.textSecondary),
                  ),
              ],
              if (details.coverage.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in details.coverage.entries)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: entry.value == 'readable'
                              ? gc.accentSoft
                              : (entry.value == 'partial' ? gc.warn.withValues(alpha: 0.14) : gc.bgRaised2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: entry.value == 'readable'
                                ? gc.accent.withValues(alpha: 0.4)
                                : (entry.value == 'partial' ? gc.warn.withValues(alpha: 0.4) : gc.border),
                          ),
                        ),
                        child: Text(
                          '${entry.key}: ${entry.value.replaceAll('_', ' ')}',
                          style: AppTheme.caption(
                            11.5,
                            weight: FontWeight.w600,
                            color: entry.value == 'readable' ? gc.accent : gc.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: () => setState(() => _showEvidencePhoto = !_showEvidencePhoto),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: gc.bgRaised2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: gc.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              hasLocalPhoto ? PhosphorIconsRegular.image : PhosphorIconsRegular.info,
                              size: 16,
                              color: gc.accent,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _showEvidencePhoto
                                    ? 'Hide source photo preview'
                                    : (hasLocalPhoto
                                          ? 'Inspect ${_availablePhotos.length > 1 ? '${_availablePhotos.length} local label photos' : 'local label photo'}'
                                          : 'Photo availability'),
                                style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              AnimatedSwitcher(
                duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 180),
                child: !_showEvidencePhoto
                    ? const SizedBox.shrink()
                    : Padding(
                        key: const ValueKey('evidence-photo'),
                        padding: const EdgeInsets.only(top: 12),
                        child: activePhoto != null
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_availablePhotos.length > 1)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          for (final p in _availablePhotos)
                                            ChoiceChip(
                                              label: Text(p.label),
                                              selected: p.id == activePhoto.id,
                                              onSelected: (_) => setState(() => _selectedPhotoId = p.id),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: InteractiveViewer(
                                      minScale: 1.0,
                                      maxScale: 4.0,
                                      child: Image.file(File(activePhoto.path), fit: BoxFit.contain),
                                    ),
                                  ),
                                ],
                              )
                            : Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: gc.bgRaised2,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: gc.border),
                                ),
                                child: Text(
                                  'Photo not stored on this device. Label photos remain local to the capture device for privacy; server history retains extracted text only.',
                                  style: AppTheme.caption(12, color: gc.textSecondary, height: 1.4),
                                ),
                              ),
                      ),
              ),
              if (widget.onEnrichPanel != null &&
                  !result.isFixture &&
                  !result.isSummary &&
                  sameAccount &&
                  (details.missingNutritionPanel || details.missingIngredients)) ...[
                const SizedBox(height: 12),
                Pressable(
                  onTap: () => _confirmAndEnrichPanel(
                    context,
                    gc,
                    details.missingNutritionPanel ? 'nutrition' : 'ingredients',
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: gc.accentSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: gc.accent.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      children: [
                        Icon(PhosphorIconsBold.cameraPlus, size: 18, color: gc.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                details.missingNutritionPanel
                                    ? 'Add nutrition panel photo'
                                    : 'Add missing ingredients panel',
                                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text),
                              ),
                              Text(
                                'Uses 1 scan credit on success to merge the missing side of this package.',
                                style: AppTheme.caption(11.5, color: gc.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(PhosphorIconsRegular.caretRight, size: 16, color: gc.accent),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.cardGap),

        // Personal Notes & Manual Corrections Card (R15, R16)
        if (!result.isFixture && sameAccount) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: gc.bgRaised,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: gc.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Your Notes & Corrections (Local)', style: AppTheme.label(14, color: gc.text)),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          button: true,
                          label: annotation.isFavorite ? 'Remove favorite' : 'Mark favorite',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => FoodRepository.instance.toggleFavorite(result.scanId),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                annotation.isFavorite
                                    ? PhosphorIconsFill.bookmarkSimple
                                    : PhosphorIconsRegular.bookmarkSimple,
                                size: 20,
                                color: annotation.isFavorite ? gc.accent : gc.textSecondary,
                              ),
                            ),
                          ),
                        ),
                        Flexible(
                          child: Pressable(
                            onTap: () => _openEditAnnotationsSheet(context, gc, annotation),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: gc.bgRaised2,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: gc.border),
                              ),
                              child: Text(
                                annotation.hasCorrections || annotation.userNote.isNotEmpty
                                    ? 'Edit notes/fixes'
                                    : 'Add note / fix',
                                softWrap: true,
                                style: AppTheme.f(12, weight: FontWeight.w700, color: gc.accent),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (annotation.userNote.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(annotation.userNote, style: AppTheme.body(13, color: gc.text)),
                ],
                if (annotation.hasCorrections) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Manual edits stored locally without altering the original label extraction (${annotation.correctionHistory.length} change${annotation.correctionHistory.length == 1 ? '' : 's'} recorded).',
                    style: AppTheme.caption(11.5, color: gc.info),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.cardGap),
        ],

        // Caution Note
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            t.foodCautionBanner,
            style: AppTheme.caption(12.5, color: gc.textSecondary, height: 1.45),
          ),
        ),
        const SizedBox(height: 16),

        // Export / Compare Row (R17, R19)
        if (!result.isSummary) ...[
          Row(
            children: [
              Expanded(
                child: Pressable(
                  onTap: () => _shareRedactedReport(context, gc, annotation),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: gc.bgRaised,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: gc.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(PhosphorIconsRegular.shareNetwork, size: 17, color: gc.text),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Share report',
                              style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onCompare != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Pressable(
                    onTap: widget.onCompare!,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: AppSpacing.minTarget),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: gc.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(PhosphorIconsRegular.gitDiff, size: 17, color: gc.text),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'Compare',
                                style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
        ],

        // Save / Saved / Retake / Done (preserving existing UI-040 semantics)
        if (isAlreadySaved) ...[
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
                    appSettings.goScanHistory();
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
          PrimaryButton(label: t.done, onTap: () => Navigator.of(context).pop()),
        ] else
          PrimaryButton(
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
          ),
        const SizedBox(height: 10),
        if (widget.onRetake != null)
          Pressable(
            onTap: () {
              final cb = widget.onRetake!;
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
    );
  }

  Future<void> _confirmAndEnrichPanel(BuildContext context, AppColors gc, String panelType) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        title: Text(
          panelType == 'nutrition' ? 'Add nutrition panel?' : 'Add missing panel?',
          style: AppTheme.f(17, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          'Capture the missing side of "${widget.result.productName}". This uses 1 scan credit if accepted (service errors/timeouts are refunded) and updates this existing record cleanly without creating a duplicate.',
          style: AppTheme.body(13.5, color: gc.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: AppTheme.f(13.5, color: gc.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Continue',
              style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.accent),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && widget.onEnrichPanel != null) {
      await widget.onEnrichPanel!(panelType);
    }
  }

  void _openEditAnnotationsSheet(BuildContext context, AppColors gc, FoodScanAnnotation current) {
    final noteCtrl = TextEditingController(text: current.userNote);
    final nameCtrl = TextEditingController(text: current.correctedProductName ?? widget.result.productName);
    final brandCtrl = TextEditingController(
      text: current.correctedBrand ?? widget.result.normalizedBrand ?? '',
    );
    final ingCtrl = TextEditingController(
      text: current.correctedIngredientsRaw ?? widget.result.ingredients.join(', '),
    );
    showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.88),
        padding: sheetPad(sheetCtx, bottom: 20),
        decoration: sheetDecoration(gc),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetHandle(),
              const SizedBox(height: 16),
              Text('PERSONAL NOTE & LABEL CORRECTIONS', style: AppTheme.label(11, color: gc.textSecondary)),
              const SizedBox(height: 6),
              Text(
                'Original scan extraction remains untouched. Edits are saved only under your account on this device.',
                style: AppTheme.caption(12, color: gc.textSecondary),
              ),
              const SizedBox(height: 14),
              _LabeledField('Personal note', noteCtrl, gc, maxLines: 2),
              const SizedBox(height: 10),
              _LabeledField('Product name', nameCtrl, gc),
              const SizedBox(height: 10),
              _LabeledField('Brand', brandCtrl, gc),
              const SizedBox(height: 10),
              _LabeledField('Ingredients text', ingCtrl, gc, maxLines: 3),
              const SizedBox(height: 16),
              PrimaryButton(
                label: 'Save edits',
                onTap: () {
                  FoodRepository.instance.saveUserNote(widget.result.scanId, noteCtrl.text);
                  FoodRepository.instance.saveManualCorrection(
                    widget.result,
                    productName: nameCtrl.text,
                    brand: brandCtrl.text,
                    ingredientsRaw: ingCtrl.text,
                  );
                  Navigator.of(sheetCtx).pop();
                },
              ),
              if (current.hasCorrections) ...[
                const SizedBox(height: 8),
                GhostButton(
                  icon: PhosphorIconsRegular.arrowCounterClockwise,
                  label: 'Revert corrections to original',
                  onTap: () {
                    FoodRepository.instance.revertManualCorrections(widget.result.scanId);
                    Navigator.of(sheetCtx).pop();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _shareRedactedReport(BuildContext context, AppColors gc, FoodScanAnnotation annotation) async {
    final name = annotation.correctedProductName ?? widget.result.productName;
    final brand = annotation.correctedBrand ?? widget.result.normalizedBrand;
    final buf = StringBuffer()
      ..writeln('EatInformed Label Report${widget.result.isFixture ? " (Demo)" : ""}')
      ..writeln('Product: $name${brand != null ? " ($brand)" : ""}')
      ..writeln(
        'Revision: ${widget.details.revision} · ${widget.details.sourcePanels.length} source panel(s)',
      );
    if (widget.result.containsStatements.isNotEmpty) {
      buf.writeln('Contains: ${widget.result.containsStatements.join("; ")}');
    }
    if (widget.result.mayContainStatements.isNotEmpty) {
      buf.writeln('May contain: ${widget.result.mayContainStatements.join("; ")}');
    }
    if (widget.result.ingredients.isNotEmpty) {
      buf.writeln(
        'Ingredients: ${annotation.correctedIngredientsRaw ?? widget.result.ingredients.join(", ")}',
      );
    }
    if (widget.details.nutritionTables.isNotEmpty) {
      final t0 = widget.details.nutritionTables.first;
      buf.writeln('Nutrition (${t0.state.name}): ${t0.columns.map((c) => c.rawHeader).join(" | ")}');
      for (final r in t0.rows.take(10)) {
        final vals = t0.columns.map((c) => r.cells[c.id]?.raw ?? '—').join(' | ');
        buf.writeln('  - ${r.name}: $vals');
      }
    }
    buf.writeln('Caution: Informational transcription only; always verify physical packaging.');
    final report = buf.toString();
    try {
      await SharePlus.instance.share(ShareParams(text: report, subject: 'EatInformed: $name'));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: report));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text('Report copied to clipboard.', style: AppTheme.f(13, color: gc.text)),
          ),
        );
      }
    }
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
                      'body': 'Issue: $reason\nScan reference: ${widget.result.scanId}',
                    },
                  );
                  final opened = await launchUrl(uri);
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: gc.bgRaised,
                        content: Text(
                          'Support email: support@eatinformed.com (Ref: ${widget.result.scanId})',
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

class _LabeledField extends StatelessWidget {
  const _LabeledField(this.label, this.controller, this.gc, {this.maxLines = 1});

  final String label;
  final TextEditingController controller;
  final AppColors gc;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTheme.caption(12, weight: FontWeight.w600, color: gc.textSecondary),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          maxLines: maxLines,
          style: AppTheme.f(13.5, color: gc.text),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: gc.bgRaised2,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: gc.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: gc.accent, width: 2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: gc.border),
            ),
          ),
        ),
      ],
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
              border: Border.all(
                color: isUnknownCode ? gc.warn.withValues(alpha: 0.45) : gc.border,
                width: 1,
              ),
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
