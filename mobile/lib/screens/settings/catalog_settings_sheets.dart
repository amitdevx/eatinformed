import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../models/food_contracts.dart';
import '../../services/analysis_capabilities.dart';
import '../../services/catalog_lookup.dart';
import '../../services/catalog_updater.dart';
import '../../services/catalog_sync_schedule.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

Future<void> showAnalysisModeSheet(BuildContext context) async {
  final owner = FoodRepository.instance.account.uid;
  final generation = FoodRepository.instance.accountGeneration;
  final selected = await AnalysisPreference.instance.read();
  if (!context.mounted || owner != FoodRepository.instance.account.uid ||
      generation != FoodRepository.instance.accountGeneration) {
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final gc = sheetContext.gc;
      return SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Analysis mode', style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text)),
          const SizedBox(height: 8),
          Text('Choose how new scans are analyzed. Existing results stay with this profile.',
              style: AppTheme.f(13, color: gc.textSecondary)),
          const SizedBox(height: 16),
          for (final engine in AnalysisEngine.values)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (engine) {
                AnalysisEngine.local => PhosphorIconsRegular.deviceMobile,
                AnalysisEngine.cloud => PhosphorIconsRegular.globe,
                AnalysisEngine.hybrid => PhosphorIconsRegular.arrowsLeftRight,
              }, color: gc.accent),
              title: Text(engine.name[0].toUpperCase() + engine.name.substring(1),
                  style: AppTheme.f(16, weight: FontWeight.w700, color: gc.text)),
              subtitle: Text(switch (engine) {
                AnalysisEngine.local => 'On-device label reading; no scan upload.',
                AnalysisEngine.cloud => 'Existing online analysis and cloud allowance.',
                AnalysisEngine.hybrid => 'Local first; ask before cloud help.',
              }, style: AppTheme.f(12, color: gc.textSecondary)),
              trailing: engine == selected ? Icon(PhosphorIconsBold.check, color: gc.accent) : null,
              onTap: engine == selected ? () => Navigator.pop(sheetContext) : () async {
                if (owner != FoodRepository.instance.account.uid ||
                    generation != FoodRepository.instance.accountGeneration) {
                  return;
                }
                if (FoodRepository.instance.account.isLocalOnly && engine != AnalysisEngine.local) {
                  ScaffoldMessenger.of(sheetContext).showSnackBar(const SnackBar(
                    content: Text('Connect an existing account before enabling cloud analysis.'),
                  ));
                  return;
                }
                final ready = engine == AnalysisEngine.cloud ? true : await CatalogLookup.instance.ready;
                if (!sheetContext.mounted) return;
                final confirmed = await showDialog<bool>(
                  context: sheetContext,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Change analysis mode?'),
                    content: Text(ready
                        ? 'New scans will use ${engine.name}. Existing scans and photos remain in history.'
                        : 'The catalog is not installed. Local scanning can read visible text, but product references are unavailable until a catalog is downloaded. Continue with limited local setup?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
                      TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Continue')),
                    ],
                  ),
                );
                if (confirmed != true || !sheetContext.mounted ||
                    owner != FoodRepository.instance.account.uid ||
                    generation != FoodRepository.instance.accountGeneration) {
                  return;
                }
                try {
                  await AnalysisPreference.instance.set(engine);
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                } catch (error) {
                  if (sheetContext.mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text('$error')));
                }
              },
            ),
        ]),
      ));
    },
  );
}

Future<void> showCatalogSyncSheet(BuildContext context) async {
  final schedule = await CatalogSyncSchedule.instance.read();
  if (!context.mounted) return;
  var enabled = schedule.enabled;
  var days = schedule.days;
  var wifiOnly = schedule.wifiOnly;
  var status = schedule;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        final gc = sheetContext.gc;
        final updater = CatalogUpdater.instance;
        return SafeArea(child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Catalog sync', style: AppTheme.f(22, weight: FontWeight.w800, color: gc.text)),
            const SizedBox(height: 8),
            Text('Automatic checks are off until you turn them on. Seven days and Wi-Fi only are suggested. The catalog is public reference data; personal records are never uploaded.',
                style: AppTheme.f(13, color: gc.textSecondary)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Automatic checks'),
              value: enabled,
              onChanged: (value) async {
                await CatalogSyncSchedule.instance.set(enabled: value, days: days, wifiOnly: wifiOnly);
                final latest = await CatalogSyncSchedule.instance.read();
                if (sheetContext.mounted) setSheetState(() { enabled = value; status = latest; });
              },
            ),
            if (enabled) ...[
              DropdownButtonFormField<int>(
                initialValue: days,
                decoration: const InputDecoration(labelText: 'Check interval'),
                items: [for (final interval in CatalogSyncSchedule.intervals)
                  DropdownMenuItem(value: interval, child: Text('$interval ${interval == 1 ? 'day' : 'days'}'))],
                onChanged: (value) async {
                  if (value == null) return;
                  await CatalogSyncSchedule.instance.set(enabled: enabled, days: value, wifiOnly: wifiOnly);
                  final latest = await CatalogSyncSchedule.instance.read();
                  if (sheetContext.mounted) setSheetState(() { days = value; status = latest; });
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Wi-Fi only'),
                value: wifiOnly,
                onChanged: (value) async {
                  await CatalogSyncSchedule.instance.set(enabled: enabled, days: days, wifiOnly: value);
                  final latest = await CatalogSyncSchedule.instance.read();
                  if (sheetContext.mounted) setSheetState(() { wifiOnly = value; status = latest; });
                },
              ),
            ],
            if (enabled && !status.scheduled)
              Text(status.activeMode == 'cloud'
                  ? 'Automatic catalog checks pause in Cloud mode.'
                  : 'Automatic catalog checks are not scheduled. Change the interval to retry.',
                  style: AppTheme.f(12, color: gc.textSecondary)),
            Row(children: [
              Expanded(child: Text('Last check: ${status.lastCheckedAt == null ? 'Never' : status.lastCheckedAt!.toLocal()} · ${status.lastStatus}',
                  style: AppTheme.f(12, color: gc.textTertiary))),
              IconButton(
                tooltip: 'Refresh catalog status',
                onPressed: () async {
                  final latest = await CatalogSyncSchedule.instance.read();
                  if (sheetContext.mounted) setSheetState(() => status = latest);
                },
                icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              ),
            ]),
            if (status.progressTotal > 0)
              LinearProgressIndicator(value: (status.progressCurrent / status.progressTotal).clamp(0.0, 1.0)),
            FutureBuilder<({String version, DateTime publishedAt})?>(
              future: CatalogLookup.instance.installedRelease,
              builder: (context, snapshot) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(snapshot.hasError ? 'Catalog status unavailable.' :
                      snapshot.data == null ? 'No catalog installed.' :
                      'Installed: ${snapshot.data!.version}',
                    style: AppTheme.f(13, color: gc.textSecondary)),
                  if (snapshot.data != null)
                    TextButton.icon(
                      icon: const Icon(PhosphorIconsRegular.trash),
                      label: const Text('Remove downloaded catalog'),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: sheetContext,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('Remove offline catalog?'),
                            content: const Text('Product references will be unavailable until the catalog is downloaded again. Personal scans and photos stay on this device.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
                              TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Remove catalog')),
                            ],
                          ),
                        );
                        if (confirmed != true || !sheetContext.mounted) return;
                        try {
                          await updater.cancel();
                          await CatalogLookup.instance.removeDownloadedCatalog();
                          if (sheetContext.mounted) setSheetState(() {});
                        } catch (error) {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              SnackBar(content: Text('Could not remove catalog: $error')),
                            );
                          }
                        }
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<CatalogProgress>(
              valueListenable: updater.progress,
              builder: (context, value, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(value.message ?? value.stage, style: AppTheme.f(12, color: gc.textSecondary)),
                if (value.total > 0) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: (value.current / value.total).clamp(0.0, 1.0)),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(PhosphorIconsRegular.downloadSimple),
              label: const Text('Check for update'),
              onPressed: () async {
                try {
                  await updater.checkAndUpdate();
                  if (sheetContext.mounted) setSheetState(() {});
                } catch (error) {
                  if (sheetContext.mounted) ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(content: Text('$error')));
                }
              },
            ),
            TextButton(onPressed: () => updater.cancel(), child: const Text('Cancel download')),
          ]),
        ));
      },
    ),
  );
}
