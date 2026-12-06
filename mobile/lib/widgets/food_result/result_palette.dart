import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';

/// Chart and data visualization colors aligned with THEME_AND_UX.md across dark, AMOLED, and light surfaces.
class ResultPalette {
  const ResultPalette({
    required this.series,
    required this.residual,
    required this.trackBg,
    required this.tableStripe,
  });

  final List<Color> series;
  final Color residual;
  final Color trackBg;
  final Color tableStripe;

  static ResultPalette of(BuildContext context) {
    final gc = context.gc;
    final isDark = gc.pageBg.computeLuminance() < 0.2;
    if (isDark) {
      return ResultPalette(
        series: const [
          Color(0xFF8FBC78),
          Color(0xFF86A9D5),
          Color(0xFFD9A441),
          Color(0xFFA58ABF),
        ],
        residual: const Color(0xFF777777),
        trackBg: gc.bgRaised2,
        tableStripe: gc.bgRaised2.withValues(alpha: 0.45),
      );
    }
    return ResultPalette(
      series: const [
        Color(0xFF2B6E43),
        Color(0xFF3268A0),
        Color(0xFF805710),
        Color(0xFF674B8A),
      ],
      residual: const Color(0xFF6E655D),
      trackBg: gc.mutedFill,
      tableStripe: gc.bgRaised2.withValues(alpha: 0.55),
    );
  }

  Color colorAt(int index) => series[index % series.length];
}
