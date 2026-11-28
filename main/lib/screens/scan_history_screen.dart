import 'package:flutter/material.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/entrance.dart';
import '../widgets/sheet_page.dart';
import '../widgets/ui_kit.dart';
import 'scanner_sheet.dart';

/// No fitness sessions are presented as food scans while the API is disconnected.
class ScanHistoryScreen extends StatelessWidget {
  const ScanHistoryScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return RiseScope(id: 'scan-history', child: SheetPage(
      title: 'Scan History', eyebrow: 'EATINFORMED', onBack: fit.goHome,
      children: [
        SoftCard(radius: 22, child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Icon(Icons.history, size: 36, color: gc.textSecondary),
            const SizedBox(height: 18),
            Text('No analyzed products yet', textAlign: TextAlign.center,
                style: AppTheme.f(20, weight: FontWeight.w700, color: gc.text)),
            const SizedBox(height: 12),
            Text('Product analysis and account history are not connected in this preview. Sample results are not saved as scans.',
                textAlign: TextAlign.center, style: AppTheme.f(14, color: gc.textSecondary, height: 1.5)),
            const SizedBox(height: 24),
            PrimaryButton(label: 'Preview a food label', onTap: () => showScannerSheet(context)),
          ]),
        )),
        const SizedBox(height: 100),
      ],
    ));
  }
}
