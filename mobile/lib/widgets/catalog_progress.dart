import 'package:flutter/material.dart';

import '../services/catalog_updater.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// The same truthful operation state is shown during onboarding and in Settings.
class CatalogProgressView extends StatelessWidget {
  const CatalogProgressView({super.key, required this.progress});

  final CatalogProgress progress;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final label = switch (progress.stage) {
      'check' => 'Checking the catalog release…',
      'download' => 'Downloading catalog',
      'verify' => 'Checking download integrity',
      'extract' => 'Preparing offline catalog',
      'activate' => 'Installing offline catalog',
      'done' || 'updated' => 'Offline catalog is ready.',
      'unchanged' => 'The catalog is already up to date.',
      'removed' => 'Downloaded catalog removed.',
      'paused' => 'Automatic check paused.',
      'cancelled' => 'Catalog update cancelled.',
      'interrupted' => 'Catalog update stopped before installation. Retry when ready.',
      'failed' => progress.message ?? 'Catalog update failed. Try again.',
      _ => 'Catalog is ready to check.',
    };
    final active = progress.isActive;
    final determinate = progress.total > 0 && active;
    final fraction = determinate
        ? (progress.current / progress.total).clamp(0.0, 1.0).toDouble()
        : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, style: AppTheme.f(12.5, color: progress.stage == 'failed' ? gc.danger : gc.textSecondary)),
      if (active) ...[
        const SizedBox(height: 8),
        LinearProgressIndicator(value: fraction, color: gc.accent, backgroundColor: gc.bgRaised2),
        if (determinate) ...[
          const SizedBox(height: 5),
          Text('${(progress.current / (1024 * 1024)).toStringAsFixed(1)} of '
              '${(progress.total / (1024 * 1024)).toStringAsFixed(1)} MB',
              style: AppTheme.f(11, color: gc.textTertiary)),
        ],
      ],
    ]);
  }
}
