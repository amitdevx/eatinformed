import '../app/app_shell.dart';
import '../l10n/l10n.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
import '../services/food_account_media.dart';
import '../services/food_scan_service.dart';
import '../state/app_settings.dart';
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
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _nextCursor;
  String? _historyError;
  bool _loadingHistory = true;
  bool _loadingMore = false;
  bool _clearingServerHistory = false;
  bool _hydratingSearchDetails = false;
  int _historyGeneration = 0;
  final Set<String> _deletingScanIds = {};
  String? _openingScanId;

  @override
  void initState() {
    super.initState();
    _loadHistory(replace: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openScanDetail(BuildContext context, FoodScanResult scan) async {
    if (_openingScanId != null) return;
    final repo = FoodRepository.instance;
    final ownerUid = repo.account.uid;
    final ownerGen = repo.accountGeneration;
    final historyGen = repo.historyGeneration;
    bool isCurrent() =>
        context.mounted &&
        repo.account.uid == ownerUid &&
        repo.accountGeneration == ownerGen &&
        repo.historyGeneration == historyGen;
    // Device records can be compact index summaries after a restart. Hydrate
    // them locally; they must never be fetched through the server history API.
    if (!scan.isSummary || scan.isDeviceOnly) {
      final hydrated = await repo.ensureScanDetailLoaded(scan.scanId) ?? scan;
      if (!context.mounted || !isCurrent()) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => FoodResultScreen(result: hydrated)));
      return;
    }
    setState(() => _openingScanId = scan.scanId);
    try {
      final detail = await FoodScanService.instance.loadHistoryDetail(scan.scanId);
      if (!context.mounted || !isCurrent()) return;
      repo.mergeHistoryDetail(detail);
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => FoodResultScreen(result: detail)));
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
    if (_clearingServerHistory || _loadingMore || (!replace && _nextCursor == null)) return;
    final generation = ++_historyGeneration;
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    final repoHistoryGen = FoodRepository.instance.historyGeneration;
    final cursor = replace ? null : _nextCursor;
    setState(() {
      _loadingHistory = replace;
      _loadingMore = !replace;
      _historyError = null;
    });
    try {
      if (FoodRepository.instance.account.isLocalOnly || ownerUid == 'guest-local') {
        await FoodRepository.instance.ensureHistoryLoaded();
        if (mounted && generation == _historyGeneration) setState(() => _nextCursor = null);
        return;
      }
      final page = await FoodScanService.instance.loadHistory(cursor: cursor, summary: true);
      if (!mounted ||
          generation != _historyGeneration ||
          FoodRepository.instance.account.uid != ownerUid ||
          FoodRepository.instance.accountGeneration != ownerGen ||
          FoodRepository.instance.historyGeneration != repoHistoryGen) {
        return;
      }
      FoodRepository.instance.applyServerHistoryPage(
        page.scans,
        replace: replace,
        hasMore: page.nextCursor != null,
        totalScans: page.totalScans,
        lifetimeScans: page.lifetimeScans,
        historyEpoch: page.historyEpoch,
      );
      setState(() => _nextCursor = page.nextCursor);
    } on FoodHistoryChanged catch (error) {
      if (!mounted ||
          generation != _historyGeneration ||
          FoodRepository.instance.accountGeneration != ownerGen ||
          FoodRepository.instance.historyGeneration != repoHistoryGen) {
        return;
      }
      if (!replace) {
        _loadingMore = false;
        await _loadHistory(replace: true);
      } else {
        setState(() => _historyError = error.toString());
      }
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

  Future<void> _deleteScan(BuildContext context, FoodScanResult scan) async {
    final scanId = scan.scanId;
    final name = scan.productName;
    if (_clearingServerHistory || !_deletingScanIds.add(scanId)) return;
    _historyGeneration++;
    FoodRepository.instance.advanceHistoryGeneration();
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    if (mounted) {
      setState(() {
        _loadingHistory = false;
        _loadingMore = false;
      });
    }
    try {
      final remoteId = scan.remoteScanId ?? (scan.isDeviceOnly ? null : scanId);
      final total = remoteId == null ? null : await FoodScanService.instance.deleteHistoryScan(remoteId);
      if (FoodRepository.instance.account.uid != ownerUid ||
          FoodRepository.instance.accountGeneration != ownerGen) {
        return;
      }
      await FoodRepository.instance.deleteScan(scanId);
      if (total != null && FoodRepository.instance.accountGeneration == ownerGen) {
        FoodRepository.instance.updateServerTotalScans(total);
      }
      unawaited(FoodAccountMedia.purgePanelEvidence(ownerUid, scanId: scanId));
    } catch (error) {
      if (!context.mounted) return;
      final gc = context.gc;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: gc.bgRaised,
          content: Text(
            'Could not finish deleting $name. ${error.toString().replaceFirst('Exception: ', '')}',
            style: AppTheme.f(13, color: gc.text),
          ),
        ),
      );
    } finally {
      _deletingScanIds.remove(scanId);
      if (mounted) setState(() {});
    }
  }

  void _confirmDelete(BuildContext context, FoodScanResult scan) {
    final confirmationOwner = FoodRepository.instance.accountGeneration;
    final gc = context.gc;
    final isLocalOnly = scan.isDeviceOnly && scan.remoteScanId == null;
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          isLocalOnly ? 'Remove from device?' : t.foodHistoryDeleteConfirmTitle,
          style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          isLocalOnly
              ? 'This removes "${scan.productName}" from this device only.'
              : t.foodHistoryDeleteConfirmBody(scan.productName),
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
      if (confirmed == true &&
          context.mounted &&
          confirmationOwner == FoodRepository.instance.accountGeneration) {
        _deleteScan(context, scan);
      }
    });
  }

  Future<void> _confirmClearCache(BuildContext context) async {
    final confirmationOwner = FoodRepository.instance.accountGeneration;
    final gc = context.gc;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Clear Downloaded Cache?',
          style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          'Removes downloaded scan copies from this device. Your server history, notes, favorites, and manual corrections stay intact.',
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
              'Clear Cache',
              style: AppTheme.f(14, weight: FontWeight.w700, color: gc.accent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || confirmationOwner != FoodRepository.instance.accountGeneration) {
      return;
    }
    _historyGeneration++;
    _loadingHistory = false;
    _loadingMore = false;
    try {
      await FoodRepository.instance.clearLocalCache();
      if (mounted) {
        setState(() => _nextCursor = null);
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text(
              'Downloaded cache cleared; server records kept.',
              style: AppTheme.f(13, color: gc.text),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text('Could not clear cache: $e', style: AppTheme.f(13, color: gc.text)),
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteAllServerHistory(BuildContext context) async {
    if (_clearingServerHistory || _deletingScanIds.isNotEmpty) return;
    final confirmationOwner = FoodRepository.instance.accountGeneration;
    final gc = context.gc;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete All Server History?',
          style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text),
        ),
        content: Text(
          'Permanently removes all saved scans from your server account history and clears them from this device. Quota & lifetime milestones are preserved.',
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
              'Delete All',
              style: AppTheme.f(14, weight: FontWeight.w700, color: gc.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || confirmationOwner != FoodRepository.instance.accountGeneration) {
      return;
    }
    if (_clearingServerHistory || _deletingScanIds.isNotEmpty) return;
    _historyGeneration++;
    FoodRepository.instance.advanceHistoryGeneration();
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    setState(() {
      _clearingServerHistory = true;
      _loadingHistory = true;
      _loadingMore = false;
      _historyError = null;
    });
    try {
      final deletion = await FoodScanService.instance.deleteAllServerHistory();
      if (!mounted ||
          FoodRepository.instance.account.uid != ownerUid ||
          FoodRepository.instance.accountGeneration != ownerGen) {
        return;
      }
      final serverIds = [
        for (final s in FoodRepository.instance.scans)
          if (!s.isDeviceOnly) s.scanId,
      ];
      await FoodRepository.instance.clearServerHistoryLocal(
        historyEpoch: deletion.epoch,
        totalScans: deletion.total,
      );
      unawaited(
        Future.wait([
          for (final sid in serverIds) FoodAccountMedia.purgePanelEvidence(ownerUid, scanId: sid),
        ]),
      );
      if (mounted) {
        setState(() => _nextCursor = null);
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text('All server scan history deleted.', style: AppTheme.f(13, color: gc.text)),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: gc.bgRaised,
            content: Text(
              'Could not delete all server history. ${error.toString().replaceFirst('Exception: ', '')}',
              style: AppTheme.f(13, color: gc.text),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _clearingServerHistory = false;
          _loadingHistory = false;
        });
      }
    }
  }

  Future<void> _confirmDeleteAllLocalHistory(BuildContext context) async {
    final repo = FoodRepository.instance;
    if (!repo.account.isLocalOnly || _clearingServerHistory || _deletingScanIds.isNotEmpty) return;
    final ownerUid = repo.account.uid;
    final ownerGen = repo.accountGeneration;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete all local scans?'),
        content: const Text('Removes this profile’s saved scans and photos from this device. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(t.cancel)),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete scans')),
        ],
      ),
    );
    if (confirmed != true || !mounted || repo.account.uid != ownerUid ||
        repo.accountGeneration != ownerGen) {
      return;
    }
    try {
      await repo.clearLocalProfileHistory(expectedUid: ownerUid, expectedGeneration: ownerGen);
      await FoodAccountMedia.purgePanelEvidence(ownerUid);
      if (mounted && repo.account.uid == ownerUid && repo.accountGeneration == ownerGen) {
        setState(() => _nextCursor = null);
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete local scans: $error')),
        );
      }
    }
  }

  Future<void> _hydrateSummaryScansForSearch() async {
    if (_hydratingSearchDetails || _clearingServerHistory) return;
    final ownerUid = FoodRepository.instance.account.uid;
    final ownerGen = FoodRepository.instance.accountGeneration;
    final repoHistoryGen = FoodRepository.instance.historyGeneration;
    final historyGen = _historyGeneration;
    final targets = <FoodScanResult>[
      for (final scan in FoodRepository.instance.scans)
        if (scan.isDeviceOnly && scan.ingredients.isEmpty) scan,
      ...FoodRepository.instance.scans
          .where((scan) => scan.isSummary && scan.ingredients.isEmpty && !scan.isDeviceOnly)
          .take(25),
    ];
    if (targets.isEmpty) return;
    setState(() => _hydratingSearchDetails = true);
    try {
      for (final item in targets) {
        if (!mounted ||
            historyGen != _historyGeneration ||
            FoodRepository.instance.account.uid != ownerUid ||
            FoodRepository.instance.accountGeneration != ownerGen ||
            FoodRepository.instance.historyGeneration != repoHistoryGen) {
          return;
        }
        try {
          final detail = item.isDeviceOnly
              ? await FoodRepository.instance.ensureScanDetailLoaded(item.scanId)
              : await FoodScanService.instance.loadHistoryDetail(item.scanId);
          if (!mounted ||
              historyGen != _historyGeneration ||
              FoodRepository.instance.account.uid != ownerUid ||
              FoodRepository.instance.accountGeneration != ownerGen ||
              FoodRepository.instance.historyGeneration != repoHistoryGen) {
            return;
          }
          if (detail != null && !item.isDeviceOnly) {
            FoodRepository.instance.mergeHistoryDetail(detail);
          }
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _hydratingSearchDetails = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final intlLocale = Localizations.localeOf(context).toLanguageTag();
    return ListenableBuilder(
      listenable: FoodRepository.instance,
      builder: (context, _) {
        final allScans = FoodRepository.instance.scans;
        final summaryOnlyCount = allScans.where((s) => s.isSummary && s.ingredients.isEmpty).length;
        final scopeParts = <String>[
          'Searching names & brands across ${allScans.length} loaded scan${allScans.length == 1 ? '' : 's'}',
          if (_nextCursor != null) 'load more for older history',
          if (summaryOnlyCount > 0)
            '$summaryOnlyCount unopened summary record${summaryOnlyCount == 1 ? '' : 's'} exclude full ingredients until loaded',
        ];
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
            onBack: appSettings.goHome,
            actions: [
              if (allScans.any((scan) => !scan.isDeviceOnly))
                RoundAction(
                  label: t.foodClearCache,
                  onTap: () => _confirmClearCache(context),
                  child: Icon(PhosphorIconsRegular.broom, size: 17, color: gc.text),
                ),
              if (FoodRepository.instance.account.isLocalOnly && allScans.isNotEmpty)
                RoundAction(
                  label: 'Delete all local scans',
                  onTap: () => _confirmDeleteAllLocalHistory(context),
                  child: Icon(PhosphorIconsRegular.trash, size: 17, color: gc.danger),
                ),
              if (!FoodRepository.instance.account.isLocalOnly &&
                  FoodRepository.instance.account.uid != 'guest-local')
                RoundAction(
                  label: 'Delete all server history',
                  onTap: () => _confirmDeleteAllServerHistory(context),
                  child: Icon(PhosphorIconsRegular.trash, size: 17, color: gc.danger),
                ),
            ],
            slivers: [
              if (FoodRepository.instance.storagePersistenceError != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SoftCard(
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        FoodRepository.instance.storagePersistenceError!,
                        style: AppTheme.body(12.5, color: gc.warn),
                      ),
                    ),
                  ),
                ),
              if (_historyError != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SoftCard(
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: Image.asset('assets/img/ux-network-retry.webp', width: 40, height: 40),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'History could not refresh. $_historyError',
                              style: AppTheme.body(13, color: gc.textSecondary),
                            ),
                          ),
                          TextButton(
                            onPressed: () => _loadHistory(replace: true),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_loadingHistory && allScans.isEmpty)
                const SliverToBoxAdapter(
                  child: Center(
                    child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
                  ),
                )
              else if (allScans.isEmpty && _historyError == null)
                SliverToBoxAdapter(
                  child: SoftCard(
                    radius: 22,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Image.asset(
                            'assets/img/ux-empty-history.webp',
                            width: 76,
                            height: 76,
                            excludeFromSemantics: true,
                          ),
                        ),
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
                          style: AppTheme.body(14, color: gc.textSecondary, height: 1.5),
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
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      FoodRepository.instance.serverTotalScans != null
                          ? '${FoodRepository.instance.serverTotalScans} on server · ${allScans.length} loaded on device'
                          : '${allScans.length} loaded on device',
                      style: AppTheme.caption(12, color: gc.textSecondary),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SearchField(
                    controller: _searchController,
                    hint: t.foodSearchSavedScans,
                    semanticsLabel: t.foodSearchSavedScans,
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 12)),
                if (_searchQuery.isNotEmpty && (_nextCursor != null || summaryOnlyCount > 0))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              scopeParts.join(' · '),
                              style: AppTheme.caption(12, color: gc.textSecondary),
                            ),
                          ),
                          if (summaryOnlyCount > 0) ...[
                            const SizedBox(width: 8),
                            TextButton(
                              onPressed: _hydratingSearchDetails ? null : _hydrateSummaryScansForSearch,
                              child: Text(_hydratingSearchDetails ? 'Loading...' : 'Search ingredients'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (filtered.isEmpty)
                  SliverToBoxAdapter(
                    child: SoftCard(
                      radius: 20,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            t.foodNoMatchingScans,
                            textAlign: TextAlign.center,
                            style: AppTheme.body(14, color: gc.textSecondary),
                          ),
                          if (_searchQuery.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            GhostButton(
                              label: 'Clear search',
                              icon: PhosphorIconsRegular.x,
                              onTap: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final scan = filtered[index];
                      final dateLabel = DateFormat.yMMMd(intlLocale).format(scan.scannedAt);
                      final sourceLabel = scan.storageOrigin == 'device'
                          ? 'Saved on device'
                          : scan.isLocalImport
                          ? 'Local import only'
                          : scan.isSummary
                          ? 'Synced'
                          : 'Cached detail';
                      final summaryParts = [
                        if (scan.effectiveWarningCount > 0)
                          t.foodHistoryWarningsCount(scan.effectiveWarningCount),
                        t.foodHistoryIngredientsCount(scan.effectiveIngredientCount),
                        if (scan.effectiveHasAdditives) t.foodAdditives,
                      ];
                      final summaryLine = summaryParts.join(' · ');
                      return Padding(
                        key: ValueKey(scan.scanId),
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
                                    color:
                                        (scan.effectiveWarningCount > 0 ||
                                            scan.containsStatements.isNotEmpty ||
                                            scan.allergenEvidenceStatus == 'unreadable' ||
                                            scan.allergenEvidenceStatus == 'partial')
                                        ? gc.warn.withValues(alpha: 0.14)
                                        : scan.mayContainStatements.isNotEmpty
                                        ? gc.info.withValues(alpha: 0.14)
                                        : gc.bgRaised2,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: _openingScanId == scan.scanId
                                      ? Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: gc.primaryAction,
                                          ),
                                        )
                                      : Icon(
                                          scan.effectiveWarningCount > 0 || scan.containsStatements.isNotEmpty
                                              ? PhosphorIconsRegular.warningOctagon
                                              : scan.mayContainStatements.isNotEmpty
                                              ? PhosphorIconsRegular.info
                                              : (scan.allergenEvidenceStatus == 'unreadable' ||
                                                    scan.allergenEvidenceStatus == 'partial')
                                              ? PhosphorIconsRegular.warning
                                              : PhosphorIconsRegular.fileText,
                                          color:
                                              (scan.effectiveWarningCount > 0 ||
                                                  scan.containsStatements.isNotEmpty ||
                                                  scan.allergenEvidenceStatus == 'unreadable' ||
                                                  scan.allergenEvidenceStatus == 'partial')
                                              ? gc.warn
                                              : scan.mayContainStatements.isNotEmpty
                                              ? gc.info
                                              : gc.textSecondary,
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
                                          style: AppTheme.label(
                                            10.5,
                                            color: gc.textSecondary,
                                            letterSpacing: 1,
                                          ),
                                        ),
                                      Text(
                                        scan.productName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTheme.f(
                                          15.5,
                                          weight: FontWeight.w700,
                                          color: gc.text,
                                          height: 1.2,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        summaryLine,
                                        style: AppTheme.body(
                                          12.5,
                                          weight: FontWeight.w600,
                                          color: scan.effectiveWarningCount > 0 ? gc.warn : gc.textSecondary,
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$dateLabel · $sourceLabel',
                                        style: AppTheme.caption(11.5, color: gc.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                Semantics(
                                  button: true,
                                  label: scan.isDeviceOnly
                                      ? 'Remove ${scan.productName} from device'
                                      : 'Delete ${scan.productName} from server history',
                                  child: IconButton(
                                    constraints: const BoxConstraints(
                                      minWidth: AppSpacing.minTarget,
                                      minHeight: AppSpacing.minTarget,
                                    ),
                                    icon: _deletingScanIds.contains(scan.scanId)
                                        ? const SizedBox.square(
                                            dimension: 16,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textSecondary),
                                    tooltip: scan.isDeviceOnly
                                        ? 'Remove from device'
                                        : 'Delete scan from server history',
                                    onPressed: _deletingScanIds.contains(scan.scanId)
                                        ? null
                                        : () => _confirmDelete(context, scan),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
              if (_nextCursor != null)
                SliverToBoxAdapter(
                  child: Padding(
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
                ),
              SliverToBoxAdapter(child: SizedBox(height: AppShell.contentBottomInset(context))),
            ],
          ),
        );
      },
    );
  }
}
