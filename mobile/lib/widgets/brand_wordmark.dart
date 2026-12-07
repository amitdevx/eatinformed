import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:path_drawing/path_drawing.dart';

/// Exact E/Leaf SVG master path in its canonical 128x128 viewBox.
const String kELeafSvgPath =
    'M47 22H55C64 22 70 27 72 35C82 22 96 17 111 19C112 35 101 47 85 47H48V53H83Q94 53 94 64T83 75H48V84H96Q108 84 108 96T96 108H46Q20 108 20 82V48Q20 22 47 22Z';

/// Overlapping V3.1 timing curves and durations for E/Leaf -> EatInformed reveal.
class BrandRevealTimings {
  const BrandRevealTimings._();

  static const Duration totalDuration = Duration(milliseconds: 680);
  static const Duration compactDuration = Duration(milliseconds: 320);
  static const Duration translateStart = Duration(milliseconds: 160);
  static const Duration translateEnd = Duration(milliseconds: 560);
  static const Duration suffixStart = Duration(milliseconds: 280);
  static const Duration exitDuration = Duration(milliseconds: 180);
  static const Duration watchdogDuration = Duration(seconds: 20);
  static const Duration destinationStallDuration = Duration(seconds: 8);

  static const double compactEndFraction = 320.0 / 680.0;
  static const double translateStartFraction = 160.0 / 680.0;
  static const double translateEndFraction = 560.0 / 680.0;
  static const double suffixStartFraction = 280.0 / 680.0;

  static ({double compactProgress, double translateProgress, double suffixProgress, double unfoldProgress})
  compute(double timeline) {
    final t = timeline.clamp(0.0, 1.0);

    final compactLinear = (t / compactEndFraction).clamp(0.0, 1.0);
    final compactProgress = compactLinear <= 0.0
        ? 0.0
        : compactLinear >= 1.0
        ? 1.0
        : Curves.easeInOutCubic.transform(compactLinear);

    final translateSpan = translateEndFraction - translateStartFraction;
    final translateLinear = ((t - translateStartFraction) / translateSpan).clamp(0.0, 1.0);
    final translateProgress = translateLinear <= 0.0
        ? 0.0
        : translateLinear >= 1.0
        ? 1.0
        : Curves.easeInOutCubic.transform(translateLinear);

    final suffixSpan = 1.0 - suffixStartFraction;
    final suffixLinear = ((t - suffixStartFraction) / suffixSpan).clamp(0.0, 1.0);
    final suffixProgress = suffixLinear <= 0.0
        ? 0.0
        : suffixLinear >= 1.0
        ? 1.0
        : Curves.easeOutCubic.transform(suffixLinear);

    return (
      compactProgress: compactProgress,
      translateProgress: translateProgress,
      suffixProgress: suffixProgress,
      unfoldProgress: suffixProgress,
    );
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

/// Immutable cached render geometry prepared once per viewport size for [BrandRevealPainter].
class BrandGeometry {
  const BrandGeometry({
    required this.viewportSize,
    required this.metrics,
    required this.boxHeight,
    required this.markAspectRatio,
    required this.markPath,
    required this.markBounds,
    required this.suffixPainter,
    required this.finalMarkLeft,
    required this.finalSuffixOffset,
    required this.suffixSlideDistance,
  });

  final Size viewportSize;
  final BrandWordmarkMetrics metrics;
  final double boxHeight;
  final double markAspectRatio;
  final Path markPath;
  final Rect markBounds;
  final TextPainter suffixPainter;
  final double finalMarkLeft;
  final Offset finalSuffixOffset;
  final double suffixSlideDistance;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BrandGeometry &&
          other.viewportSize == viewportSize &&
          other.metrics.scale == metrics.scale &&
          other.boxHeight == boxHeight &&
          other.finalMarkLeft == finalMarkLeft &&
          other.finalSuffixOffset == finalSuffixOffset &&
          identical(other.suffixPainter, suffixPainter));

  @override
  int get hashCode =>
      Object.hash(viewportSize, metrics.scale, boxHeight, finalMarkLeft, finalSuffixOffset, suffixPainter);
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
  final Map<Size, BrandGeometry> _geometryCache = {};
  static const int _maxCachedPainters = 16;

  TextPainter suffixPainterFor(double fontSize) {
    final rounded = double.parse(fontSize.toStringAsFixed(2));
    final existing = _suffixPainters[rounded];
    if (existing != null) return existing;
    while (_suffixPainters.length >= _maxCachedPainters) {
      final oldestKey = _suffixPainters.keys.first;
      final removed = _suffixPainters.remove(oldestKey);
      if (removed != null) {
        _geometryCache.removeWhere((_, g) => identical(g.suffixPainter, removed));
        removed.dispose();
      }
    }
    return _suffixPainters[rounded] = TextPainter(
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
  }

  BrandGeometry geometryFor(Size viewportSize) {
    final metrics = computeBrandWordmarkMetrics(viewportSize);
    final suffixPainter = suffixPainterFor(metrics.suffixFontSize);
    final cached = _geometryCache[viewportSize];
    if (cached != null && identical(cached.suffixPainter, suffixPainter)) {
      return cached;
    }

    final initialHeight = metrics.initialWidth * aspectRatio;
    final compactHeight = metrics.compactWidth * aspectRatio;
    final boxHeight = [initialHeight, compactHeight, metrics.suffixHeight].reduce((a, b) => a > b ? a : b);

    final finalMarkLeft = (viewportSize.width - metrics.finalWidth) / 2.0;
    final finalMarkTop = (boxHeight - compactHeight) / 2.0;
    final finalMarkBottom = finalMarkTop + compactHeight;
    final finalSuffixLeft = finalMarkLeft + metrics.compactWidth + metrics.gap;
    final baselineOffset = suffixPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final finalSuffixTop = (finalMarkBottom - baselineOffset).clamp(0.0, boxHeight - suffixPainter.height);

    final geo = BrandGeometry(
      viewportSize: viewportSize,
      metrics: metrics,
      boxHeight: boxHeight,
      markAspectRatio: aspectRatio,
      markPath: rawPath,
      markBounds: bounds,
      suffixPainter: suffixPainter,
      finalMarkLeft: finalMarkLeft,
      finalSuffixOffset: Offset(finalSuffixLeft, finalSuffixTop),
      suffixSlideDistance: 12.0 * metrics.scale,
    );
    if (_geometryCache.length > 24) {
      _geometryCache.clear();
    }
    _geometryCache[viewportSize] = geo;
    return geo;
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

/// Paint-only white E/Leaf + "atInformed" wordmark driven directly by an [Animation].
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.animation, this.timeline, this.semanticsEnabled = true})
    : assert(animation != null || timeline != null);

  /// Live animation controller listened directly via [CustomPainter.repaint]
  /// so ticks never trigger widget rebuilds or layout recalculations.
  final Animation<double>? animation;

  /// Static normalized timeline in `[0.0, 1.0]` when no live controller is supplied.
  final double? timeline;
  final bool semanticsEnabled;

  double get progressValue => animation?.value ?? timeline!;

  @override
  Widget build(BuildContext context) {
    final effectiveAnimation = animation ?? AlwaysStoppedAnimation<double>(timeline!.clamp(0.0, 1.0));
    return LayoutBuilder(
      builder: (context, constraints) {
        final mediaSize = MediaQuery.sizeOf(context);
        final width = constraints.hasBoundedWidth && constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : mediaSize.width;
        final height = constraints.hasBoundedHeight && constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : mediaSize.height;

        final geometry = _CachedMarkGeometry.instance.geometryFor(Size(width, height));

        final lockup = SizedBox(
          width: width,
          height: geometry.boxHeight,
          child: RepaintBoundary(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ExcludeSemantics(
                child: CustomPaint(
                  isComplex: false,
                  willChange: effectiveAnimation is AnimationController,
                  painter: BrandRevealPainter(animation: effectiveAnimation, geometry: geometry),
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

/// Zero-rebuild, zero-allocation CustomPainter driven directly by [animation].
class BrandRevealPainter extends CustomPainter {
  BrandRevealPainter({required this.animation, required this.geometry}) : super(repaint: animation);

  final Animation<double> animation;
  final BrandGeometry geometry;

  static final Paint _whitePaint = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  static final Paint _suffixLayerPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final phases = BrandRevealTimings.compute(animation.value);
    final metrics = geometry.metrics;
    final markWidth = metrics.markWidthAt(phases.compactProgress);
    final markHeight = markWidth * geometry.markAspectRatio;

    final startLeft = (size.width - markWidth) / 2.0;
    final markLeft = lerpDouble(startLeft, geometry.finalMarkLeft, phases.translateProgress)!;
    final markTop = (geometry.boxHeight - markHeight) / 2.0;

    final bounds = geometry.markBounds;
    final scaleX = markWidth / bounds.width;
    final scaleY = markHeight / bounds.height;

    canvas.save();
    canvas.translate(markLeft - bounds.left * scaleX, markTop - bounds.top * scaleY);
    canvas.scale(scaleX, scaleY);
    canvas.drawPath(geometry.markPath, _whitePaint);
    canvas.restore();

    final suffixProgress = phases.suffixProgress;
    if (suffixProgress > 0.001) {
      final dx = geometry.finalSuffixOffset.dx + (1.0 - suffixProgress) * geometry.suffixSlideDistance;
      final dy = geometry.finalSuffixOffset.dy;
      final offset = Offset(dx, dy);

      if (suffixProgress >= 0.999) {
        geometry.suffixPainter.paint(canvas, offset);
      } else {
        _suffixLayerPaint.color = Color.fromRGBO(255, 255, 255, suffixProgress);
        final layerBounds = Rect.fromLTWH(
          dx - 2.0,
          dy - 2.0,
          metrics.suffixWidth + 4.0,
          metrics.suffixHeight + 4.0,
        );
        canvas.saveLayer(layerBounds, _suffixLayerPaint);
        geometry.suffixPainter.paint(canvas, offset);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant BrandRevealPainter oldDelegate) {
    return oldDelegate.geometry != geometry || oldDelegate.animation != animation;
  }
}
