import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/l10n.dart';
import '../../models/food_contracts.dart';
import '../../services/analysis_capabilities.dart';
import '../../services/catalog_lookup.dart';
import '../../services/catalog_updater.dart';
import '../../services/catalog_sync_schedule.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/catalog_progress.dart';
import '../../widgets/glass.dart';
import '../../widgets/liquid_notch.dart';
import '../../widgets/ui_kit.dart';

void _feedback(BuildContext context, String message) {
  if (!context.mounted) return;
  showNotchToast(context, message, icon: PhosphorIconsFill.warningCircle,
      accent: context.gc.danger);
}

Future<bool> _confirmAction(BuildContext context, String title, String description,
    String action) async {
  final value = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheet) => AppSheet(children: [
      SheetTitle(title, subtitle: description),
      const SizedBox(height: 20),
      PrimaryButton(label: action, onTap: () => Navigator.of(sheet).pop(true)),
      const SizedBox(height: 8),
      Pressable(
        onTap: () => Navigator.of(sheet).pop(false),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(t.cancel, textAlign: TextAlign.center,
              style: AppTheme.f(13, color: sheet.gc.textSecondary)),
        ),
      ),
    ]),
  );
  return value == true;
}

Future<void> showAnalysisModeSheet(BuildContext context) async {
  final owner = FoodRepository.instance.account.uid;
  final generation = FoodRepository.instance.accountGeneration;
  final selected = await AnalysisPreference.instance.read();
  if (!context.mounted || owner != FoodRepository.instance.account.uid ||
      generation != FoodRepository.instance.accountGeneration) {
    return;
  }
  await showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return AppSheet(children: [
          const SheetTitle('Analysis mode',
              subtitle: 'Choose how new scans are analyzed. Existing results stay with this profile.'),
          const SizedBox(height: 18),
          OptionGroup([
          for (final engine in AnalysisEngine.values)
            OptionItem(
              engine.name[0].toUpperCase() + engine.name.substring(1),
              icon: switch (engine) {
                AnalysisEngine.local => PhosphorIconsRegular.deviceMobile,
                AnalysisEngine.cloud => PhosphorIconsRegular.globe,
                AnalysisEngine.hybrid => PhosphorIconsRegular.arrowsLeftRight,
              },
              detail: switch (engine) {
                AnalysisEngine.local => 'On-device label reading; no scan upload.',
                AnalysisEngine.cloud => 'Existing online analysis and cloud allowance.',
                AnalysisEngine.hybrid => 'Local first; ask before cloud help.',
              },
              selected: engine == selected,
              onTap: engine == selected ? () => Navigator.pop(sheetContext) : () async {
                if (owner != FoodRepository.instance.account.uid ||
                    generation != FoodRepository.instance.accountGeneration) {
                  return;
                }
                if (FoodRepository.instance.account.isLocalOnly && engine != AnalysisEngine.local) {
                  _feedback(sheetContext, 'Connect an existing account before enabling cloud analysis.');
                  return;
                }
                final ready = engine == AnalysisEngine.cloud ? true : await CatalogLookup.instance.ready;
                if (!sheetContext.mounted) return;
                final confirmed = await _confirmAction(sheetContext, 'Change analysis mode?',
                    ready
                        ? 'New scans will use ${engine.name}. Existing scans and photos remain in history.'
                        : 'The catalog is not installed. Visible label text can still be read locally, but product references are unavailable until download.',
                    'Continue');
                if (!confirmed || !sheetContext.mounted ||
                    owner != FoodRepository.instance.account.uid ||
                    generation != FoodRepository.instance.accountGeneration) {
                  return;
                }
                try {
                  await AnalysisPreference.instance.set(engine);
                  if (sheetContext.mounted) Navigator.pop(sheetContext);
                } catch (_) {
                  if (sheetContext.mounted) {
                    _feedback(sheetContext, 'Could not change analysis mode. Your previous choice is still active.');
                  }
                }
              },
            ),
          ]),
      ]);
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
  Future<({String version, bool ready})?> inspectRelease() async {
    final release = await CatalogLookup.instance.installedRelease;
    final ready = await CatalogLookup.instance.ready;
    if (release == null && (await CatalogLookup.instance.space()).installedBytes == 0) return null;
    return (version: release?.version ?? '', ready: ready);
  }
  var installed = inspectRelease();
  BuildContext? activeSheet;
  StateSetter? refreshSheet;
  final refresh = Timer.periodic(const Duration(seconds: 2), (_) async {
    if (activeSheet?.mounted != true) return;
    try {
      final latest = await CatalogSyncSchedule.instance.read();
      if (activeSheet?.mounted == true) {
        refreshSheet?.call(() {
          if ((status.lastCheckedAt != latest.lastCheckedAt || status.operation != 'idle') &&
              latest.operation == 'idle') {
            installed = inspectRelease();
          }
          status = latest;
        });
      }
    } catch (_) {
      // Keep the last known state until the sheet can read the scheduler again.
    }
  });
  try {
  await showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheetState) {
        activeSheet = sheetContext;
        refreshSheet = setSheetState;
        final gc = sheetContext.gc;
        final updater = CatalogUpdater.instance;
        return AppSheet(children: [
            const SheetTitle('Catalog sync',
                subtitle: 'Automatic checks are optional. Seven days and Wi-Fi only are suggested. Personal records are never uploaded.'),
            const SizedBox(height: 18),
            OptionGroup([
              if (status.activeMode != 'cloud') OptionItem('Automatic checks', icon: PhosphorIconsRegular.arrowsClockwise,
                detail: enabled ? 'On' : 'Off', trailing: TinySwitch(on: enabled),
                onTap: () async {
                  try {
                    await CatalogSyncSchedule.instance.set(enabled: !enabled, days: days, wifiOnly: wifiOnly);
                    final latest = await CatalogSyncSchedule.instance.read();
                    if (sheetContext.mounted) setSheetState(() { enabled = !enabled; status = latest; });
                  } catch (_) {
                    if (sheetContext.mounted) {
                      _feedback(sheetContext, 'Could not save the catalog schedule. Try again.');
                    }
                  }
                },
              ),
              if (enabled && status.activeMode != 'cloud') OptionItem('Wi-Fi only', icon: PhosphorIconsRegular.wifiHigh,
                detail: wifiOnly ? 'On' : 'Off', trailing: TinySwitch(on: wifiOnly),
                onTap: () async {
                  try {
                    await CatalogSyncSchedule.instance.set(enabled: enabled, days: days, wifiOnly: !wifiOnly);
                    final latest = await CatalogSyncSchedule.instance.read();
                    if (sheetContext.mounted) setSheetState(() { wifiOnly = !wifiOnly; status = latest; });
                  } catch (_) {
                    if (sheetContext.mounted) {
                      _feedback(sheetContext, 'Could not save the Wi-Fi preference. Try again.');
                    }
                  }
                },
              ),
            ]),
            if (enabled && status.activeMode != 'cloud' && !status.notifications)
              OptionGroup([
                OptionItem('Allow update notifications', icon: PhosphorIconsRegular.bell,
                  detail: 'Progress is also available here.',
                  onTap: () async {
                    try {
                      await CatalogSyncSchedule.instance.requestNotifications();
                    } catch (_) {
                      if (sheetContext.mounted) _feedback(sheetContext, 'Check notification access in Android settings.');
                    }
                  }),
              ]),
            if (enabled && status.activeMode != 'cloud') ...[
              const SizedBox(height: 18),
              Text('CHECK INTERVAL', style: AppTheme.label(10.5, color: gc.textSecondary)),
              const SizedBox(height: 8),
              OptionGroup([
                for (final interval in CatalogSyncSchedule.intervals)
                  OptionItem('$interval ${interval == 1 ? 'day' : 'days'}',
                    selected: days == interval,
                    onTap: () async {
                      try {
                        await CatalogSyncSchedule.instance.set(enabled: enabled, days: interval, wifiOnly: wifiOnly);
                        final latest = await CatalogSyncSchedule.instance.read();
                        if (sheetContext.mounted) setSheetState(() { days = interval; status = latest; });
                      } catch (_) {
                        if (sheetContext.mounted) {
                          _feedback(sheetContext, 'Could not save the check interval. Try again.');
                        }
                      }
                    },
                  ),
              ]),
            ],
            if (enabled && !status.scheduled)
              Text(status.activeMode == 'cloud'
                  ? 'Automatic catalog checks pause in Cloud mode.'
                  : 'Automatic catalog checks are not scheduled. Change the interval to retry.',
                  style: AppTheme.f(12, color: gc.textSecondary)),
            const SizedBox(height: 16),
            Text(status.lastCheckedAt == null
                ? 'Catalog has not been checked yet.'
                : 'Last check: ${status.lastCheckedAt!.toLocal()} · ${status.lastStatus}',
                style: AppTheme.f(12, color: gc.textTertiary)),
            const SizedBox(height: 10),
            OptionGroup([
              OptionItem('Refresh status', icon: PhosphorIconsRegular.arrowClockwise,
                onTap: () async {
                  final latest = await CatalogSyncSchedule.instance.read();
                  if (sheetContext.mounted) setSheetState(() => status = latest);
                },
              ),
            ]),
            const SizedBox(height: 16),
            FutureBuilder<({String version, bool ready})?>(
              future: installed,
              builder: (context, snapshot) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(snapshot.hasError ? 'Catalog status unavailable.' :
                      snapshot.connectionState == ConnectionState.waiting ? 'Checking installed catalog…' :
                      snapshot.data == null ? 'No catalog installed.' :
                      !snapshot.data!.ready ? 'Catalog cannot be opened. Download again to repair it.' :
                      'Installed: ${snapshot.data!.version}',
                    style: AppTheme.f(13, color: gc.textSecondary)),
                  if (snapshot.data != null) ...[
                    const SizedBox(height: 10),
                    OptionGroup([
                      OptionItem('Remove downloaded catalog', icon: PhosphorIconsRegular.trash,
                        danger: true,
                        onTap: () async {
                          if (updater.progress.value.isActive || status.operation != 'idle') return;
                          final confirmed = await _confirmAction(sheetContext,
                              'Remove offline catalog?',
                              'Product references will be unavailable until download. Personal scans and photos stay on this device.',
                              'Remove catalog');
                          if (!confirmed || !sheetContext.mounted) return;
                          try {
                            await CatalogLookup.instance.removeDownloadedCatalog();
                            updater.progress.value = const CatalogProgress('removed', 0, 0);
                            final latest = await CatalogSyncSchedule.instance.read();
                            if (sheetContext.mounted) {
                              setSheetState(() {
                                status = latest;
                                installed = inspectRelease();
                              });
                            }
                          } catch (_) {
                            if (sheetContext.mounted) {
                              _feedback(sheetContext, 'Could not remove the catalog. Try again.');
                            }
                          }
                        },
                      ),
                    ]),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<CatalogProgress>(
              valueListenable: updater.progress,
              builder: (context, value, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (status.activeMode != 'cloud')
                CatalogProgressView(progress: !value.isActive && (status.operation == 'background' ||
                        status.lastStatus == 'interrupted' || status.lastStatus == 'updated' ||
                        (value.stage == 'idle' && status.lastStatus != 'never'))
                    ? CatalogProgress(status.lastStatus, status.progressCurrent, status.progressTotal)
                    : value),
                const SizedBox(height: 16),
                if (status.activeMode != 'cloud') PrimaryButton(
                  label: value.stage == 'failed' ? 'Retry catalog check' : 'Check for update',
                  iconData: PhosphorIconsRegular.downloadSimple,
                  onTap: value.isActive || status.operation != 'idle' ? null : () async {
                    try {
                      await updater.checkAndUpdate();
                      final latest = await CatalogSyncSchedule.instance.read();
                      if (sheetContext.mounted) {
                        setSheetState(() {
                          status = latest;
                          installed = inspectRelease();
                        });
                      }
                    } catch (_) {
                      // CatalogProgressView displays the sanitized failure.
                    }
                  },
                ),
                if (value.isActive) ...[
                  const SizedBox(height: 8),
                  Pressable(
                    onTap: updater.cancel,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(t.cancel, textAlign: TextAlign.center,
                          style: AppTheme.f(13, color: gc.textSecondary)),
                    ),
                  ),
                ],
                if (status.operation == 'background') ...[
                  const SizedBox(height: 8),
                  Pressable(
                    onTap: () async {
                      await CatalogSyncSchedule.instance.cancelBackground();
                      final latest = await CatalogSyncSchedule.instance.read();
                      if (sheetContext.mounted) setSheetState(() => status = latest);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(t.cancel, textAlign: TextAlign.center,
                          style: AppTheme.f(13, color: gc.textSecondary)),
                    ),
                  ),
                ],
              ]),
            ),
          ]);
      },
    ),
  );
  } finally {
    refresh.cancel();
  }
}
