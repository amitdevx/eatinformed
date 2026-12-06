import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

/// Exact E/Leaf SVG master path in its canonical 128x128 viewBox.
const String kELeafSvgPath =
    'M47 22H55C64 22 70 27 72 35C82 22 96 17 111 19C112 35 101 47 85 47H48V53H83Q94 53 94 64T83 75H48V84H96Q108 84 108 96T96 108H46Q20 108 20 82V48Q20 22 47 22Z';

/// Shared geometry and easing math for the V3 E/Leaf -> EatInformed reveal.
class BrandRevealTimings {
  const BrandRevealTimings._();

  static const Duration totalDuration = Duration(milliseconds: 560);
  static const Duration handoffDuration = Duration(milliseconds: 80);
  static const Duration compactDuration = Duration(milliseconds: 200);
  static const Duration unfoldDuration = Duration(milliseconds: 280);
  static const Duration exitDuration = Duration(milliseconds: 160);
  static const Duration watchdogDuration = Duration(seconds: 20);
  static const Duration destinationStallDuration = Duration(seconds: 8);

  static const double holdEndFraction = 80.0 / 560.0;
  static const double compactEndFraction = 280.0 / 560.0;

  static ({double compactProgress, double unfoldProgress}) compute(double timeline) {
    final t = timeline.clamp(0.0, 1.0);
    final compactProgress = t <= holdEndFraction
        ? 0.0
        : t >= compactEndFraction
        ? 1.0
        : Curves.easeOutCubic.transform((t - holdEndFraction) / (compactEndFraction - holdEndFraction));
    final unfoldProgress = t <= compactEndFraction
        ? 0.0
        : t >= 1.0
        ? 1.0
        : Curves.easeOutCubic.transform((t - compactEndFraction) / (1.0 - compactEndFraction));
    return (compactProgress: compactProgress, unfoldProgress: unfoldProgress);
  }
}

/// Measured responsive geometry for [BrandWordmark] at a concrete viewport size.
class BrandWordmarkMetrics {
  const BrandWordmarkMetrics({
    required this.scale,
    required this.initialWidth,
    required this.compactWidth,
    required this.gap,
    required this.suffixWidth,
    required this.suffixHeight,
    required this.suffixFontSize,
    required this.finalWidth,
  });

  final double scale;
  final double initialWidth;
  final double compactWidth;
  final double gap;
  final double suffixWidth;
  final double suffixHeight;
  final double suffixFontSize;
  final double finalWidth;

  double markWidthAt(double compactProgress) => lerpDouble(initialWidth, compactWidth, compactProgress)!;
}

class _CachedMarkGeometry {
  _CachedMarkGeometry._() {
    rawPath = parseSvgPathData(kELeafSvgPath);
    bounds = rawPath.getBounds();
  }

  static final _CachedMarkGeometry instance = _CachedMarkGeometry._();

  late final Path rawPath;
  late final Rect bounds;

  double get aspectRatio => bounds.height / bounds.width;

  final Map<double, TextPainter> _suffixPainters = {};

  TextPainter suffixPainterFor(double fontSize) {
    final rounded = double.parse(fontSize.toStringAsFixed(2));
    return _suffixPainters.putIfAbsent(rounded, () {
      return TextPainter(
        text: TextSpan(
          text: 'atInformed',
          style: TextStyle(
            fontFamily: 'Nunito',
            fontWeight: FontWeight.w800,
            fontSize: rounded,
            letterSpacing: -0.6 * (rounded / 32.0),
            height: 1.0,
            color: const Color(0xFFFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
        maxLines: 1,
      )..layout();
    });
  }
}

/// Computes and exposes geometry for widget and frame tests without duplication.
BrandWordmarkMetrics computeBrandWordmarkMetrics(Size availableSize) {
  const baseInitial = 86.0;
  const baseCompact = 32.0;
  const baseGap = 5.0;
  const baseFontSize = 31.5;

  final naturalPainter = _CachedMarkGeometry.instance.suffixPainterFor(baseFontSize);
  final naturalFinalWidth = baseCompact + baseGap + naturalPainter.width;

  var scale = 1.0;
  final maxSafeWidth = (availableSize.width - 48.0).clamp(80.0, double.infinity);
  if (naturalFinalWidth > maxSafeWidth) {
    scale = (maxSafeWidth / naturalFinalWidth).clamp(0.45, 1.0);
  }
  final maxSafeHeight = (availableSize.height - 32.0).clamp(64.0, double.infinity);
  final naturalInitialHeight = baseInitial * _CachedMarkGeometry.instance.aspectRatio;
  if (naturalInitialHeight * scale > maxSafeHeight) {
    scale = (maxSafeHeight / naturalInitialHeight).clamp(0.45, scale);
  }

  final fontSize = baseFontSize * scale;
  final painter = _CachedMarkGeometry.instance.suffixPainterFor(fontSize);
  final compact = baseCompact * scale;
  final gap = baseGap * scale;

  return BrandWordmarkMetrics(
    scale: scale,
    initialWidth: baseInitial * scale,
    compactWidth: compact,
    gap: gap,
    suffixWidth: painter.width,
    suffixHeight: painter.height,
    suffixFontSize: fontSize,
    finalWidth: compact + gap + painter.width,
  );
}

/// Single-reveal or static completed white E/Leaf + "atInformed" wordmark on `#000000`.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, required this.timeline, this.semanticsEnabled = true});

  /// Normalized timeline value in `[0.0, 1.0]`.
  /// `0.0` matches the centered native splash mark; `1.0` is the settled final lockup.
  final double timeline;
  final bool semanticsEnabled;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final mediaSize = MediaQuery.sizeOf(context);
        final width = constraints.hasBoundedWidth && constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : mediaSize.width;
        final height = constraints.hasBoundedHeight && constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : mediaSize.height;

        final metrics = computeBrandWordmarkMetrics(Size(width, height));
        final phases = BrandRevealTimings.compute(timeline);
        final markWidth = metrics.markWidthAt(phases.compactProgress);
        final markHeight = markWidth * _CachedMarkGeometry.instance.aspectRatio;
        final suffixPainter = _CachedMarkGeometry.instance.suffixPainterFor(metrics.suffixFontSize);

        final boxHeight = markHeight > metrics.suffixHeight ? markHeight : metrics.suffixHeight;
        final startLeft = (width - markWidth) / 2.0;
        final finalLeft = (width - metrics.finalWidth) / 2.0;
        final markLeft = lerpDouble(startLeft, finalLeft, phases.unfoldProgress)!;
        final markTop = (boxHeight - markHeight) / 2.0;
        final suffixLeft = markLeft + markWidth + metrics.gap;
        // Align wordmark baseline with the bottom stem of the E/Leaf while keeping leaf crest balanced.
        final baselineOffset = suffixPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
        final markBottom = markTop + markHeight;
        final suffixTop = (markBottom - baselineOffset).clamp(0.0, boxHeight - suffixPainter.height);
        final revealWidth = metrics.suffixWidth * phases.unfoldProgress;

        final lockup = SizedBox(
          width: width,
          height: boxHeight,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ExcludeSemantics(
              child: CustomPaint(
                painter: _BrandWordmarkPainter(
                  markRect: Rect.fromLTWH(markLeft, markTop, markWidth, markHeight),
                  suffixPainter: suffixPainter,
                  suffixOffset: Offset(suffixLeft, suffixTop),
                  revealWidth: revealWidth,
                ),
              ),
            ),
          ),
        );

        if (!semanticsEnabled) return lockup;
        return Semantics(label: 'EatInformed', image: true, child: lockup);
      },
    );
  }
}

class _BrandWordmarkPainter extends CustomPainter {
  const _BrandWordmarkPainter({
    required this.markRect,
    required this.suffixPainter,
    required this.suffixOffset,
    required this.revealWidth,
  });

  final Rect markRect;
  final TextPainter suffixPainter;
  final Offset suffixOffset;
  final double revealWidth;

  static final Paint _whitePaint = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = _CachedMarkGeometry.instance.bounds;
    final scaleX = markRect.width / bounds.width;
    final scaleY = markRect.height / bounds.height;

    canvas.save();
    canvas.translate(markRect.left - bounds.left * scaleX, markRect.top - bounds.top * scaleY);
    canvas.scale(scaleX, scaleY);
    canvas.drawPath(_CachedMarkGeometry.instance.rawPath, _whitePaint);
    canvas.restore();

    if (revealWidth > 0.25) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(suffixOffset.dx - 1.0, 0.0, revealWidth + 2.0, size.height));
      suffixPainter.paint(canvas, suffixOffset);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BrandWordmarkPainter oldDelegate) {
    return oldDelegate.markRect != markRect ||
        oldDelegate.suffixOffset != suffixOffset ||
        oldDelegate.revealWidth != revealWidth ||
        !identical(oldDelegate.suffixPainter, suffixPainter);
  }
}
