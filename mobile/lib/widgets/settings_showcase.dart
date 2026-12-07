import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'charts.dart';

class _Collage extends StatelessWidget {
  const _Collage({required this.columns, this.left = const [], this.right = const [], this.offset = Offset.zero});

  final List<Widget> columns;
  final List<Widget> left;
  final List<Widget> right;
  static const height = 380.0;
  static const wideFrom = 620.0;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ShowcaseFrame(
      height: height,
      child: ExcludeSemantics(
      child: IgnorePointer(
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= wideFrom;
          final cols = wide ? [...left, ...columns, ...right] : columns;
          return SizedBox(
            height: height,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: ColoredBox(
                color: gc.bgRaised,
                child: OverflowBox(
                  maxWidth: wide ? 3000 : 1000,
                  maxHeight: 1000,
                  child: Transform.translate(
                    offset: offset,
                    child: Transform.rotate(
                      angle: -0.16,
                      child: Transform.scale(
                        scale: 0.66,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: wide ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < cols.length; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              cols[i],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
      ),
    );
  }
}

Widget _wideStat(AppColors gc, IconData icon, String value, String label, Color tone, {double h = 96}) => _Tile(
      w: 330,
      h: h,
      child: Row(children: [
        Icon(icon, size: 28, color: tone),
        const SizedBox(width: 14),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _big(gc, value, size: 26),
            if (label.isNotEmpty) ...[const SizedBox(height: 4), _kicker(gc, label)],
          ]),
        ),
      ]),
    );

Widget _bars(AppColors gc, List<double> values, {int hi = -1, double h = 120}) => _Tile(
      w: 330,
      h: h,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final (i, v) in values.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 6 + (h - 38) * v,
              decoration: BoxDecoration(
                color: v == 0 ? gc.bgRaised : (i == hi ? gc.accent : gc.text.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ],
      ]),
    );

Widget _chips(AppColors gc, List<String> labels, {int on = 0, double h = 96}) => _Tile(
      w: 330,
      h: h,
      child: Center(
        child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          for (final (i, l) in labels.indexed)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(color: i == on ? gc.text : gc.bgRaised, borderRadius: BorderRadius.circular(100)),
              child: Text(l, style: AppTheme.f(13, weight: FontWeight.w800, color: i == on ? gc.bg : gc.textSecondary)),
            ),
        ]),
      ),
    );

Widget _toggleTile(AppColors gc, IconData icon, bool on, {double h = 96}) => _Tile(
      w: 150,
      h: h,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 24, color: on ? gc.text : gc.textTertiary),
        const Spacer(),
        Container(
          width: 52,
          height: 30,
          padding: const EdgeInsets.all(4),
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(color: on ? gc.sage : gc.bgRaised, borderRadius: BorderRadius.circular(100)),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(color: on ? Colors.white : gc.textTertiary, shape: BoxShape.circle),
          ),
        ),
      ]),
    );

Widget _gauge(AppColors gc, double value, String center, Color tone, {double h = 170}) => _Tile(
      w: 150,
      h: h,
      child: Center(
        child: _Ring(value: value, color: tone, size: 108, child: _big(gc, center, size: 24)),
      ),
    );

class ShowcaseFrame extends StatelessWidget {
  const ShowcaseFrame({super.key, required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: SizedBox(height: height, child: child));
}

Widget _lift(Widget child, {double radius = 24}) => DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 6))],
      ),
      child: child,
    );

Widget _stack(double top, List<Widget> items) => Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          items[i],
        ],
      ]),
    );

class _Tile extends StatelessWidget {
  const _Tile({required this.w, required this.h, required this.child, this.pad = 16});

  final double w;
  final double h;
  final Widget child;
  final double pad;

  @override
  Widget build(BuildContext context) => _lift(Container(
        width: w,
        height: h,
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(color: context.gc.bgRaised2, borderRadius: BorderRadius.circular(24)),
        child: MediaQuery.withNoTextScaling(child: child),
      ));
}

Widget _kicker(AppColors gc, String text) => Text(text.toUpperCase(),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: AppTheme.f(10.5, weight: FontWeight.w700, color: gc.textTertiary, letterSpacing: 1.3));

Widget _big(AppColors gc, String text, {double size = 30, Color? color}) =>
    Text(text, maxLines: 1, style: AppTheme.f(size, weight: FontWeight.w800, color: color ?? gc.text, height: 1.05));

Widget _iconTile(AppColors gc, IconData icon, String value, String label, Color tone, {double? h}) => _Tile(
      w: 150,
      h: h ?? (label.isEmpty ? 92 : 108),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 24, color: tone),
        const Spacer(),
        _big(gc, value, size: 24),
        if (label.isNotEmpty) ...[const SizedBox(height: 3), _kicker(gc, label)],
      ]),
    );

Widget _exerciseList(AppColors gc, int from, {List<String> sets = const ['4.6/5', '3.8/5', '4.2/5']}) {
  const picks = ['Oat Milk Barista', 'Greek Yogurt', 'Dark Chocolate 70%'];
  return _Tile(
    w: 330,
    h: 150,
    pad: 14,
    child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      for (final (i, label) in picks.indexed)
        Row(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: gc.bgRaised, shape: BoxShape.circle),
            child: Text('${i + 1}', style: AppTheme.f(12, weight: FontWeight.w800, color: gc.textSecondary)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.f(14, weight: FontWeight.w700, color: gc.text)),
          ),
          const SizedBox(width: 8),
          Text(sets[i % sets.length], style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textTertiary)),
        ]),
    ]),
  );
}

Widget _calendar(AppColors gc, int seed, String value, Color tone) => _Tile(
      w: 330,
      h: 150,
      pad: 14,
      child: Row(children: [
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (var r = 0; r < 5; r++)
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var c = 0; c < 7; c++)
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ((r * 7 + c) * seed + r) % 5 < 2 ? tone : gc.bgRaised,
                    ),
                  ),
              ]),
          ]),
        ),
        const SizedBox(width: 16),
        _big(gc, value, size: 30),
      ]),
    );

Widget _spark(AppColors gc, List<double> values, Color tone, String value, String label) => _Tile(
      w: 330,
      h: 124,
      pad: 0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(children: [
          Positioned.fill(
            top: 40,
            child: CustomPaint(
              painter: _Pulse(values, line: tone, grid: gc.text.withValues(alpha: 0.06), dotRing: gc.bgRaised2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(children: [
              Expanded(child: _kicker(gc, label)),
              _big(gc, value, size: 22),
            ]),
          ),
        ]),
      ),
    );

Widget _rings(AppColors gc, List<(double, Color, String)> rings) => _Tile(
      w: 330,
      h: 116,
      pad: 12,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
        for (final (v, c, label) in rings)
          SizedBox(
            width: 80,
            height: 80,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                    value: v, strokeWidth: 7, strokeCap: StrokeCap.round, color: c, backgroundColor: gc.bgRaised),
              ),
              Text(label, style: AppTheme.f(14, weight: FontWeight.w800, color: gc.text)),
            ]),
          ),
      ]),
    );

const _sample = 'Aa';

String _letter(int weekday) => t.weekdayShort(weekday).characters.first.toUpperCase();

class _Ring extends StatelessWidget {
  const _Ring({required this.value, required this.color, required this.child, this.size = 110});

  final double value;
  final Color color;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 9,
              strokeCap: StrokeCap.round,
              color: color,
              backgroundColor: context.gc.bgRaised,
            ),
          ),
          child,
        ]),
      );
}

class LookShowcase extends StatelessWidget {
  const LookShowcase({super.key});

  static final _levels = [
    for (var i = 0; i < 7 * 16; i++) const [0, 2, 0, 3, 1, 4, 0, 0, 2, 3, 0, 1, 4, 2][(i * 5 + i ~/ 7) % 14],
  ];

  static Widget _blob(Color c, double size) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: c, shape: BoxShape.circle));

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final now = DateTime.now();
    final first = DateTime(now.year, now.month, now.day - now.weekday + 1 - 7 * 15);
    Widget swatch(AppColors c) => Container(
          width: 34,
          height: 60,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: gc.border),
          ),
          child: Column(children: [
            Container(height: 14, decoration: BoxDecoration(color: c.bgRaised, borderRadius: BorderRadius.circular(4))),
            const Spacer(),
            Container(height: 8, decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(4))),
          ]),
        );
    final themes = _Tile(
      w: 150,
      h: 130,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          swatch(AppColors.dark),
          swatch(AppColors.amoled),
          swatch(AppColors.light),
        ]),
        const Spacer(),
        _kicker(gc, t.theme),
      ]),
    );
    final units = _Tile(
      w: 150,
      h: 110,
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(100)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: gc.text, borderRadius: BorderRadius.circular(100)),
              child: Text('kg', style: AppTheme.f(16, weight: FontWeight.w800, color: gc.bg)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('lb', style: AppTheme.f(16, weight: FontWeight.w700, color: gc.textSecondary)),
            ),
          ]),
        ),
      ),
    );
    final text = _Tile(
      w: 150,
      h: 130,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          for (final (size, tone) in [(17.0, gc.textTertiary), (26.0, gc.textSecondary), (37.0, gc.text)])
            Text(_sample, style: AppTheme.f(size, weight: FontWeight.w800, color: tone, height: 1)),
        ],
      ),
    );
    final heat = _lift(Container(
      width: 330,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(24)),
      child: Heatmap(levels: _levels, firstDay: first, labels: true),
    ));
    final languages = _Tile(
      w: 330,
      h: 104,
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final w in const ['Hola', 'Hello', 'Bonjour', 'Hallo', 'Ciao', 'Olá', 'Привет', '你好', 'مرحبا'])
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(100)),
            child: Text(w,
                style: AppTheme.f(13, weight: FontWeight.w700, color: w == 'Hola' ? gc.accent : gc.textSecondary)),
          ),
      ]),
    );
    final weekStart = _Tile(
      w: 330,
      h: 84,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (var d = 1; d <= 7; d++)
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: d == 1 ? gc.accent : gc.bgRaised),
            child: Text(_letter(d),
                style: AppTheme.f(12.5, weight: FontWeight.w800, color: d == 1 ? gc.onEmber : gc.textSecondary)),
          ),
      ]),
    );
    final dots = _Tile(
      w: 150,
      h: 150,
      pad: 0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: CustomPaint(painter: _Dots(gc.text.withValues(alpha: 0.18)), child: const SizedBox.expand()),
      ),
    );
    final blur = _Tile(
      w: 150,
      h: 130,
      pad: 0,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(children: [
          Positioned.fill(
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Stack(children: [
                Positioned(left: 20, top: 18, child: _blob(gc.accent, 70)),
                Positioned(right: 16, bottom: 10, child: _blob(gc.info, 60)),
              ]),
            ),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: Container(
              height: 26,
              decoration:
                  BoxDecoration(color: gc.text.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(100)),
            ),
          ),
        ]),
      ),
    );
    final motion = _toggleTile(gc, PhosphorIconsRegular.waveSine, true);
    return _Collage(
      offset: const Offset(22, -8),
      left: [
        _stack(0, [
          _iconTile(gc, PhosphorIconsRegular.globe, '17', '', gc.accent),
          _toggleTile(gc, PhosphorIconsRegular.sparkle, false),
          _iconTile(gc, PhosphorIconsRegular.ruler, 'cm', '', gc.sage),
          _gauge(gc, 0.3, '1,15×', gc.sage),
          _iconTile(gc, PhosphorIconsRegular.thermometer, '°C', '', gc.warn),
          _iconTile(gc, PhosphorIconsRegular.arrowsLeftRight, 'RTL', '', gc.textSecondary),
          _iconTile(gc, PhosphorIconsRegular.calendarBlank, _letter(1), '', gc.accent),
        ]),
        _stack(0, [
          _wideStat(gc, PhosphorIconsRegular.clock, '6:30 PM', '12 h', gc.textSecondary),
          _bars(gc, const [0.2, 0.9, 0.5, 0.7, 0.35, 0.6, 0.0], hi: 1),
          _chips(gc, const ['ES', 'EN', 'DE', 'FR', 'IT', 'PT', 'العربية'], on: 0),
          _calendar(gc, 5, '84', gc.accent),
          _rings(gc, [(0.33, gc.textSecondary, '1×'), (0.66, gc.accent, '1,15×'), (1.0, gc.text, '1,3×')]),
          _wideStat(gc, PhosphorIconsRegular.squaresFour, '3', '', gc.text),
          _chips(gc, const ['00:00', '06:00', '12:00', '18:00'], on: 3),
        ]),
      ],
      right: [
        _stack(0, [
          _wideStat(gc, PhosphorIconsRegular.paintBrush, 'D9A184', '', gc.accent),
          _bars(gc, const [0.7, 0.4, 0.0, 0.8, 1.0, 0.3, 0.55], hi: 4),
          _exerciseList(gc, 80),
          _chips(gc, const ['Auto', '1×', '2×', '3×'], on: 0),
          _spark(gc, const [40, 52, 48, 61, 58, 70, 66, 75], gc.sage, '60 fps', ''),
          _wideStat(gc, PhosphorIconsRegular.monitor, '1440 × 900', '', gc.textSecondary),
          _wideStat(gc, PhosphorIconsRegular.vibrate, '20 ms', '', gc.textSecondary),
        ]),
        _stack(0, [
          _toggleTile(gc, PhosphorIconsRegular.sunDim, false),
          _iconTile(gc, PhosphorIconsRegular.eye, '100 %', '', gc.textSecondary),
          _iconTile(gc, PhosphorIconsRegular.image, '9:16', '', gc.info),
          _iconTile(gc, PhosphorIconsRegular.palette, '4', '', gc.accent),
          _iconTile(gc, PhosphorIconsRegular.frameCorners, '16', '', gc.textSecondary),
          _iconTile(gc, PhosphorIconsRegular.monitor, '1440', '', gc.textSecondary),
          _toggleTile(gc, PhosphorIconsRegular.drop, true),
        ]),
      ],
      columns: [
        _stack(20, [themes, units, text, _iconTile(gc, PhosphorIconsRegular.translate, 'A文', '', gc.accent),
            _iconTile(gc, PhosphorIconsRegular.clock, '18:30', '24 h', gc.textSecondary),
            _toggleTile(gc, PhosphorIconsRegular.moon, true),
            _iconTile(gc, PhosphorIconsRegular.textAa, '1,3×', '', gc.textSecondary)]),
        _stack(0, [
          heat,
          languages,
          weekStart,
          _Tile(
            w: 330,
            h: 110,
            child: Row(children: [
              Icon(PhosphorIconsRegular.calendarDots, size: 26, color: gc.textSecondary),
              const SizedBox(width: 14),
              _big(gc, '12', size: 28),
              const SizedBox(width: 6),
              Expanded(child: _kicker(gc, t.heatRangeSetting)),
            ]),
          ),
          _Tile(
            w: 330,
            h: 120,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ColoredBox(
                    color: gc.bg,
                    child: CustomPaint(painter: _Dots(gc.text.withValues(alpha: 0.25)), child: const SizedBox.expand()),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(decoration: BoxDecoration(color: gc.bg, borderRadius: BorderRadius.circular(16))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [gc.accent.withValues(alpha: 0.7), gc.info.withValues(alpha: 0.5), gc.bg],
                    ),
                  ),
                  child: Icon(PhosphorIconsRegular.image, size: 22, color: Colors.white.withValues(alpha: 0.8)),
                ),
              ),
            ]),
          ),
          _wideStat(gc, PhosphorIconsRegular.batteryHigh, '98 %', '', gc.sage),
        ]),
        _stack(40, [dots, blur, motion, _iconTile(gc, PhosphorIconsRegular.sunHorizon, '7:30', t.lightTheme, gc.warn),
            _iconTile(gc, PhosphorIconsRegular.moon, '21:00', t.darkTheme, gc.textSecondary),
            _gauge(gc, 0.5, 'Aa', gc.accent)]),
      ],
    );
  }
}

class _Dots extends CustomPainter {
  _Dots(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = 12.0; y < size.height; y += 18) {
      for (var x = 12.0; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), 1.8, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.color != color;
}

class _Pulse extends CustomPainter {
  _Pulse(this.values, {required this.line, required this.grid, required this.dotRing});

  final List<double> values;
  final Color line;
  final Color grid;
  final Color dotRing;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = values.reduce((a, b) => a < b ? a : b) - 2;
    final hi = values.reduce((a, b) => a > b ? a : b) + 2;
    const left = 16.0, right = 24.0, top = 8.0, bottom = 14.0;
    final w = size.width - left - right, h = size.height - top - bottom;
    Offset at(int i) => Offset(left + w * i / (values.length - 1), top + h * (1 - (values[i] - lo) / (hi - lo)));
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k < 3; k++) {
      final y = top + h * k / 2;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), gridPaint);
    }
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      final p = at(i - 1), q = at(i);
      final mx = (p.dx + q.dx) / 2;
      path.cubicTo(mx, p.dy, mx, q.dy, q.dx, q.dy);
    }
    final area = Path.from(path)
      ..lineTo(at(values.length - 1).dx, size.height)
      ..lineTo(at(0).dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [line.withValues(alpha: 0.32), line.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    final end = at(values.length - 1);
    canvas.drawCircle(end, 9, Paint()..color = line.withValues(alpha: 0.22));
    canvas.drawCircle(end, 5.5, Paint()..color = line);
    canvas.drawCircle(end, 2.5, Paint()..color = dotRing);
  }

  @override
  bool shouldRepaint(_Pulse old) => old.line != line || old.grid != grid;
}
