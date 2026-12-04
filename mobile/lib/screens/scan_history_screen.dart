import '../l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../services/food_scan_service.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/ui_kit.dart';
import 'food_result_screen.dart';
import 'scanner_sheet.dart';

class ScanHistoryScreen extends StatefulWidget {
  const ScanHistoryScreen({super.key});

  @override
  State<ScanHistoryScreen> createState() => _ScanHistoryScreenState();
}

class _ScanHistoryScreenState extends State<ScanHistoryScreen> {
  String _searchQuery = '';
  String? _nextCursor;
  String? _historyError;
  bool _loadingHistory = true;
  bool _loadingMore = false;
  int _historyGeneration = 0;
  final Set<String> _deletingScanIds = {};
  String? _openingScanId;

  @override
  void initState() {
    super.initState();
    _loadHistory(replace: true);
  }

  Future<void> _openScanDetail(BuildContext context, FoodScanResult scan) async {
    if (_openingScanId != null) return;
    if (!scan.isSummary) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FoodResultScreen(result: scan)));
      return;
    }
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    setState(() => _openingScanId = scan.scanId);
    try {
      final detail = await FoodScanService.instance.loadHistoryDetail(scan.scanId);
      if (!context.mounted ||
          FoodRepository.instance.account.uid != ownerUid ||
          FoodRepository.instance.accountGeneration != ownerGen) {
        return;
      }
      FoodRepository.instance.mergeHistoryDetail(detail);
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => FoodResultScreen(result: detail)));
    } catch (error) {
      if (!context.mounted) return;
      final gc = context.gc;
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
      if (mounted) setState(() => _openingScanId = null);
    }
  }

  Future<void> _loadHistory({required bool replace}) async {
    if (_loadingMore || (!replace && _nextCursor == null)) return;
    final generation = ++_historyGeneration;
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    final cursor = replace ? null : _nextCursor;
    setState(() {
      _loadingHistory = replace;
      _loadingMore = !replace;
      _historyError = null;
    });
    try {
      final page = await FoodScanService.instance.loadHistory(cursor: cursor, summary: true);
      if (!mounted ||
          generation != _historyGeneration ||
          FoodRepository.instance.account.uid != ownerUid ||
          FoodRepository.instance.accountGeneration != ownerGen) {
        return;
      }
      FoodRepository.instance.applyServerHistoryPage(
        page.scans,
        replace: replace,
        hasMore: page.nextCursor != null,
        totalScans: page.totalScans,
        lifetimeScans: page.lifetimeScans,
      );
      setState(() => _nextCursor = page.nextCursor);
    } catch (error) {
      if (mounted && generation == _historyGeneration) {
        setState(() => _historyError = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted && generation == _historyGeneration) {
        setState(() {
          _loadingHistory = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _deleteScan(BuildContext context, String scanId, String name) async {
    if (!_deletingScanIds.add(scanId)) return;
    if (mounted) setState(() {});
    try {
      await FoodScanService.instance.deleteHistoryScan(scanId);
      FoodRepository.instance.deleteScan(scanId);
    } catch (error) {
      if (!context.mounted) return;
      final gc = context.gc;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: gc.bgRaised,
          content: Text(
            'Could not delete $name from server history. ${error.toString().replaceFirst('Exception: ', '')}',
            style: AppTheme.f(13, color: gc.text),
          ),
        ),
      );
    } finally {
      _deletingScanIds.remove(scanId);
      if (mounted) setState(() {});
    }
  }

  void _confirmDelete(BuildContext context, String scanId, String name) {
    final gc = context.gc;
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          t.foodHistoryDeleteConfirmTitle,
          style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          t.foodHistoryDeleteConfirmBody(name),
          style: AppTheme.f(14, color: gc.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.cancel, style: AppTheme.f(14, color: gc.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              t.delete,
              style: AppTheme.f(14, weight: FontWeight.w700, color: gc.danger),
            ),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && context.mounted) _deleteScan(context, scanId, name);
    });
  }

  void _confirmClearCache(BuildContext context) {
    final gc = context.gc;
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Clear Local Cache?',
          style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          'This removes saved scan results from this device. Server records are unchanged.',
          style: AppTheme.f(14, color: gc.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.cancel, style: AppTheme.f(14, color: gc.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Clear',
              style: AppTheme.f(14, weight: FontWeight.w700, color: gc.danger),
            ),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        setState(() {
          FoodRepository.instance.clearLocalCache();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListenableBuilder(
      listenable: FoodRepository.instance,
      builder: (context, _) {
        final allScans = FoodRepository.instance.scans;
        final filtered = allScans.where((s) {
          if (_searchQuery.isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          return s.productName.toLowerCase().contains(q) ||
              (s.brand?.toLowerCase().contains(q) ?? false) ||
              s.ingredients.any((i) => i.toLowerCase().contains(q));
        }).toList();

        return RiseScope(
          id: 'scan-history',
          child: SheetPage(
            title: t.foodScanHistory,
            eyebrow: 'EATINFORMED',
            onBack: fit.goHome,
            children: [
              if (FoodRepository.instance.storagePersistenceError != null)
                SoftCard(
                  radius: 16,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      FoodRepository.instance.storagePersistenceError!,
                      style: AppTheme.f(12.5, color: gc.warn),
                    ),
                  ),
                ),
              if (_historyError != null)
                SoftCard(
                  radius: 16,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'History could not refresh. $_historyError',
                            style: AppTheme.f(13, color: gc.textSecondary),
                          ),
                        ),
                        TextButton(onPressed: () => _loadHistory(replace: true), child: const Text('Retry')),
                      ],
                    ),
                  ),
                ),
              if (_loadingHistory && allScans.isEmpty)
                const Center(
                  child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
                )
              else if (allScans.isEmpty && _historyError == null)
                SoftCard(
                  radius: 22,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(PhosphorIconsRegular.clockCounterClockwise, size: 36, color: gc.textSecondary),
                        const SizedBox(height: 18),
                        Text(
                          t.foodNoAnalyzedProducts,
                          textAlign: TextAlign.center,
                          style: AppTheme.f(20, weight: FontWeight.w700, color: gc.text),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          t.foodHistoryEmptyBody,
                          textAlign: TextAlign.center,
                          style: AppTheme.f(14, color: gc.textSecondary, height: 1.5),
                        ),
                        const SizedBox(height: 24),
                        PrimaryButton(
                          label: t.foodScanLabel,
                          iconData: PhosphorIconsRegular.scan,
                          onTap: () => showScannerSheet(context),
                        ),
                      ],
                    ),
                  ),
                )
              else if (allScans.isNotEmpty) ...[
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 44,
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: gc.border, width: 1),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            Icon(PhosphorIconsRegular.magnifyingGlass, size: 16, color: gc.textTertiary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                onChanged: (v) => setState(() => _searchQuery = v.trim()),
                                style: AppTheme.f(14, color: gc.text),
                                decoration: InputDecoration(
                                  isDense: true,
                                  border: InputBorder.none,
                                  hintText: t.foodSearchSavedScans,
                                  hintStyle: AppTheme.f(14, color: gc.textTertiary),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GestureDetector(
                      onTap: () => _confirmClearCache(context),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: gc.bgRaised,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: gc.border, width: 1),
                        ),
                        alignment: Alignment.center,
                        child: Tooltip(
                          message: 'Clear local cache only',
                          child: Text(
                            t.foodClearCache,
                            style: AppTheme.f(13, weight: FontWeight.w600, color: gc.danger),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_searchQuery.isNotEmpty && _nextCursor != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Searching ${allScans.length} loaded scans. Load more below to include older history.',
                      style: AppTheme.f(11.5, color: gc.textTertiary),
                    ),
                  ),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(t.foodNoMatchingScans, style: AppTheme.f(14, color: gc.textSecondary)),
                    ),
                  )
                else
                  for (final scan in filtered)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Pressable(
                        onTap: () => _openScanDetail(context, scan),
                        scale: 0.98,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: gc.bgRaised,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: gc.border, width: 1),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: scan.effectiveWarningCount > 0
                                      ? gc.warn.withValues(alpha: 0.14)
                                      : gc.primaryActionSoft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: _openingScanId == scan.scanId
                                    ? Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: CircularProgressIndicator(strokeWidth: 2, color: gc.primaryAction),
                                      )
                                    : Icon(
                                        scan.effectiveWarningCount > 0
                                            ? PhosphorIconsRegular.warningOctagon
                                            : PhosphorIconsRegular.checkCircle,
                                        color: scan.effectiveWarningCount > 0 ? gc.warn : gc.primaryAction,
                                        size: 22,
                                      ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (scan.normalizedBrand != null)
                                      Text(
                                        scan.normalizedBrand!.toUpperCase(),
                                        style: AppTheme.f(
                                          10,
                                          weight: FontWeight.w700,
                                          color: gc.textTertiary,
                                          letterSpacing: 1,
                                        ),
                                      ),
                                    Text(
                                      scan.productName,
                                      style: AppTheme.f(15.5, weight: FontWeight.w700, color: gc.text),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      scan.effectiveWarningCount > 0
                                          ? '${t.foodHistoryWarningsCount(scan.effectiveWarningCount)} · ${t.foodHistoryIngredientsCount(scan.effectiveIngredientCount)}'
                                          : t.foodHistoryIngredientsCount(scan.effectiveIngredientCount),
                                      style: AppTheme.f(
                                        12.5,
                                        color: scan.effectiveWarningCount > 0 ? gc.warn : gc.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: _deletingScanIds.contains(scan.scanId)
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                                tooltip: 'Delete scan from history',
                                onPressed: _deletingScanIds.contains(scan.scanId)
                                    ? null
                                    : () => _confirmDelete(context, scan.scanId, scan.productName),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
              if (_nextCursor != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: TextButton.icon(
                      onPressed: _loadingMore ? null : () => _loadHistory(replace: false),
                      icon: _loadingMore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.expand_more),
                      label: Text(_loadingMore ? t.foodLoadingMore : t.foodLoadMoreScans),
                    ),
                  ),
                ),
              const SizedBox(height: 100),
            ],
          ),
        );
      },
    );
  }
}
