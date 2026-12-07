import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../state/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'svg_icon.dart';
import 'ui_kit.dart';

class SheetPage extends StatefulWidget {
  const SheetPage({
    super.key,
    required this.title,
    required this.onBack,
    this.children = const [],
    this.slivers,
    this.eyebrow,
    this.actions = const [],
  });

  final String title;
  final String? eyebrow;
  final List<Widget> actions;
  final VoidCallback onBack;
  final List<Widget> children;
  final List<Widget>? slivers;

  @override
  State<SheetPage> createState() => _SheetPageState();
}

class _SheetPageState extends State<SheetPage> {
  final _scroll = ScrollController();

  static const _side = 20.0;
  static const _corner = 32.0;
  static const _backTop = 8.0;
  static const _backSize = 48.0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double get _y => _scroll.hasClients ? _scroll.offset : 0.0;

  TextStyle _titleStyle(AppColors gc, double size) =>
      AppTheme.f(size, weight: FontWeight.w800, color: gc.text, letterSpacing: -size * 0.03, height: 1.05);

  (double, double) _fitTitle(
    AppColors gc,
    double maxWidth, {
    required TextDirection direction,
    required TextScaler textScaler,
    Locale? locale,
  }) {
    final words = widget.title.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    TextPainter lay(double size) => TextPainter(
          text: TextSpan(text: widget.title, style: _titleStyle(gc, size)),
          textDirection: direction,
          textScaler: textScaler,
          locale: locale,
          maxLines: 2,
        )..layout(maxWidth: maxWidth);
    var size = 40.0;
    while (size > 26) {
      final style = _titleStyle(gc, size);
      var widest = 0.0;
      for (final w in words) {
        final wp = TextPainter(
          text: TextSpan(text: w, style: style),
          textDirection: direction,
          textScaler: textScaler,
          locale: locale,
        )..layout();
        widest = math.max(widest, wp.width);
        wp.dispose();
      }
      final all = lay(size);
      final fits = widest <= maxWidth && !all.didExceedMaxLines;
      final h = all.height;
      all.dispose();
      if (fits) return (size, h);
      size -= 2;
    }
    final fallback = lay(size);
    final h = fallback.height;
    fallback.dispose();
    return (size, h);
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final pad = MediaQuery.paddingOf(context);
    final direction = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);
    final sheet = appSettings.dark ? Color.lerp(gc.bg, gc.bgRaised, 0.42)! : gc.bgRaised2;
    final eyebrow = widget.eyebrow;

    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(builder: (context, box) {
      final (size, titleH) = _fitTitle(
        gc,
        math.max(120.0, box.maxWidth - _side * 2),
        direction: direction,
        textScaler: textScaler,
        locale: locale,
      );
      final eyebrowH = eyebrow == null ? 0.0 : textScaler.scale(14) + 10.0;
      final bar = pad.top + _backTop + _backSize + 8;
      final titleTop = bar + (eyebrow == null ? 16 : 12);
      final header = titleTop + eyebrowH + titleH + 28;
      final dockFrom = math.max(1.0, header - bar);
      final trailingReserve = widget.actions.isEmpty ? _side : _side + widget.actions.length * 48.0 + 8;

      return Stack(
        children: [
          PositionedDirectional(
            start: _side,
            end: _side,
            top: titleTop,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _scroll,
                builder: (context, child) {
                  final p = (_y / header).clamp(0.0, 1.0);
                  Widget layer = child!;
                  if (p > 0.01 && appSettings.blurOn) {
                    layer = ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(sigmaX: 4 * p, sigmaY: 4 * p),
                      child: layer,
                    );
                  }
                  return Transform.translate(
                    offset: Offset(0, -_y * 0.45),
                    child: Opacity(opacity: (1 - p * 1.4).clamp(0.0, 1.0), child: layer),
                  );
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (eyebrow != null) ...[
                      Text(eyebrow.toUpperCase(),
                          style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textSecondary, letterSpacing: 1.4)),
                      const SizedBox(height: 10),
                    ],
                    Text(widget.title, maxLines: 2, style: _titleStyle(gc, size)),
                  ],
                ),
              ),
            ),
          ),
          if (widget.slivers case final slivers?)
            CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: header)),
                AnimatedBuilder(
                  animation: _scroll,
                  builder: (context, child) {
                    final d = ((_y - dockFrom) / 18).clamp(0.0, 1.0);
                    return DecoratedSliver(
                      decoration: BoxDecoration(
                        color: sheet,
                        borderRadius: BorderRadius.vertical(top: Radius.circular(_corner * (1 - d))),
                        border: Border.all(color: gc.text.withValues(alpha: 0.06 * (1 - d))),
                      ),
                      sliver: SliverMainAxisGroup(slivers: [
                        SliverToBoxAdapter(
                          child: Opacity(
                            opacity: 1 - d,
                            child: SheetHandle(
                              color: gc.text.withValues(alpha: 0.14),
                              margin: const EdgeInsets.only(top: 10),
                            ),
                          ),
                        ),
                        child!,
                      ]),
                    );
                  },
                  child: SliverMainAxisGroup(slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(_side, 20, _side, pad.bottom + 40),
                      sliver: SliverMainAxisGroup(slivers: slivers),
                    ),
                    const SliverFillRemaining(hasScrollBody: false, child: SizedBox.shrink()),
                  ]),
                ),
              ],
            )
          else
          SingleChildScrollView(
            controller: _scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: header),
                AnimatedBuilder(
                  animation: _scroll,
                  builder: (context, child) {
                    final d = ((_y - dockFrom) / 18).clamp(0.0, 1.0);
                    final r = Radius.circular(_corner * (1 - d));
                    return ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight - bar),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: sheet,
                          borderRadius: BorderRadius.vertical(top: r),
                          border: Border.all(color: gc.text.withValues(alpha: 0.06 * (1 - d))),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Opacity(
                              opacity: 1 - d,
                              child: SheetHandle(
                                color: gc.text.withValues(alpha: 0.14),
                                margin: const EdgeInsets.only(top: 10),
                              ),
                            ),
                            child!,
                          ],
                        ),
                      ),
                    );
                  },
                  child: RepaintBoundary(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(_side, 20, _side, pad.bottom + 40),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.children),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: bar + 6,
            child: AnimatedBuilder(
              animation: _scroll,
              builder: (context, _) {
                final d = ((_y - dockFrom + 6) / 24).clamp(0.0, 1.0);
                return Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: d,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0, bar / (bar + 6), 1],
                                colors: [sheet, sheet, sheet.withValues(alpha: 0)],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: _side - 5,
                      top: pad.top + _backTop,
                      child: RoundBtn(icon: Ic.chevronLeft, onTap: widget.onBack),
                    ),
                    PositionedDirectional(
                      start: _side + _backSize + 8,
                      end: trailingReserve,
                      top: pad.top + _backTop,
                      height: _backSize,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: d,
                          child: Transform.translate(
                            offset: Offset(0, 8 * (1 - d)),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text, letterSpacing: -0.3)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (widget.actions.isNotEmpty)
                      PositionedDirectional(
                        end: _side - 5,
                        top: pad.top + _backTop,
                        height: _backSize,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            for (var i = 0; i < widget.actions.length; i++) ...[
                              if (i > 0) const SizedBox(width: 2),
                              widget.actions[i],
                            ],
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }),
    );
  }
}
