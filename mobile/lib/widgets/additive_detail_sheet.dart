import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'glass.dart';
import 'ui_kit.dart';

Future<void> showAdditiveDetail(
  BuildContext context, {
  required String name,
  String? code,
  String? category,
  bool identifiedOnLabel = false,
}) {
  final gc = context.gc;
  return showAppSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) => Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85),
      padding: sheetPad(sheetContext, bottom: 16),
      decoration: sheetDecoration(gc),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            const SizedBox(height: 16),
            Text(
              identifiedOnLabel ? 'LABEL INGREDIENT' : 'ADDITIVE REFERENCE',
              style: AppTheme.label(10.5, color: gc.textSecondary, letterSpacing: 1.2),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              style: AppTheme.f(21, weight: FontWeight.w800, color: gc.text, height: 1.2),
            ),
            if (code != null || category != null) ...[
              const SizedBox(height: 7),
              Text(
                [code, category].whereType<String>().where((value) => value.isNotEmpty).join(' · '),
                style: AppTheme.body(13.5, color: gc.textSecondary),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              identifiedOnLabel
                  ? 'This name was returned from the readable ingredient text. It does not establish a health effect or product safety.'
                  : 'This offline catalogue is a general reference. It does not assess a specific product or establish a health effect.',
              style: AppTheme.body(13.5, color: gc.textSecondary, height: 1.45),
            ),
            const SizedBox(height: 20),
            PrimaryButton(
              label: 'Close',
              height: AppSpacing.minTarget,
              onTap: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    ),
  );
}
