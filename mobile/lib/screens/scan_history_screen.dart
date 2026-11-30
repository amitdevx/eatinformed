import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../models/food_contracts.dart';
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

  void _confirmDelete(BuildContext context, String scanId, String name) {
    final gc = context.gc;
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Remove Local Copy?', style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text)),
        content: Text('Remove "$name" from this device? Its server record will remain.', style: AppTheme.f(14, color: gc.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: AppTheme.f(14, color: gc.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Remove', style: AppTheme.f(14, weight: FontWeight.w700, color: gc.danger)),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        setState(() {
          FoodFixtureRepository.instance.deleteScan(scanId);
        });
      }
    });
  }

  void _confirmClearCache(BuildContext context) {
    final gc = context.gc;
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Clear Local Cache?', style: AppTheme.f(18, weight: FontWeight.w700, color: gc.text)),
        content: Text('This removes saved scan results from this device. Server records are unchanged.',
            style: AppTheme.f(14, color: gc.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: AppTheme.f(14, color: gc.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Clear', style: AppTheme.f(14, weight: FontWeight.w700, color: gc.danger)),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true && mounted) {
        setState(() {
          FoodFixtureRepository.instance.clearLocalCache();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListenableBuilder(
      listenable: FoodFixtureRepository.instance,
      builder: (context, _) {
        final allScans = FoodFixtureRepository.instance.scans;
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
            title: 'Scan History',
            eyebrow: 'EATINFORMED',
            onBack: fit.goHome,
            children: [
              if (allScans.isEmpty)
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
                          'No analyzed products yet',
                          textAlign: TextAlign.center,
                          style: AppTheme.f(20, weight: FontWeight.w700, color: gc.text),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Your saved food label scans and allergen analyses will appear here. Scan a product label to get started.',
                          textAlign: TextAlign.center,
                          style: AppTheme.f(14, color: gc.textSecondary, height: 1.5),
                        ),
                        const SizedBox(height: 24),
                        PrimaryButton(
                          label: 'Scan a food label',
                          iconData: PhosphorIconsRegular.scan,
                          onTap: () => showScannerSheet(context),
                        ),
                      ],
                    ),
                  ),
                )
          else ...[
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
                              hintText: 'Search saved scans...',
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
                    child: Text(
                      'Clear',
                      style: AppTheme.f(13, weight: FontWeight.w600, color: gc.danger),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text('No matching scans found.', style: AppTheme.f(14, color: gc.textSecondary)),
                ),
              )
            else
              for (final scan in filtered)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Pressable(
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FoodResultScreen(result: scan),
                        ),
                      );
                    },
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
                              color: gc.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              scan.warnings.isEmpty ? PhosphorIconsRegular.shieldCheck : PhosphorIconsRegular.warningOctagon,
                              color: scan.warnings.isEmpty ? gc.accent : gc.ember,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (scan.brand != null)
                                  Text(
                                    scan.brand!.toUpperCase(),
                                    style: AppTheme.f(10, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1),
                                  ),
                                Text(
                                  scan.productName,
                                  style: AppTheme.f(15.5, weight: FontWeight.w700, color: gc.text),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  scan.warnings.isEmpty
                                      ? 'No flagged allergens'
                                      : '${scan.warnings.length} ${scan.warnings.length == 1 ? 'warning flag' : 'warning flags'}',
                                  style: AppTheme.f(12.5, color: scan.warnings.isEmpty ? gc.textSecondary : gc.ember),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                            tooltip: 'Delete scan from history',
                            onPressed: () => _confirmDelete(context, scan.scanId, scan.productName),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
          const SizedBox(height: 100),
        ],
      ),
    );
  },
);
  }
}
