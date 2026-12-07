import 'package:flutter/material.dart';

const double kRecapAvatar = 150;

double recapAvatarY(Size size) => size.height * 0.4;

/// Expanding accent pulse rings rendered behind the pulled Passport avatar.
class StoryRings extends StatefulWidget {
  const StoryRings({super.key, required this.size, required this.color, this.ring = true});

  final double size;
  final Color color;
  final bool ring;

  @override
  State<StoryRings> createState() => _StoryRingsState();
}

class _StoryRingsState extends State<StoryRings> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1250))..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = widget.size + 200;
    return IgnorePointer(
      child: SizedBox(
        width: box,
        height: box,
        child: RepaintBoundary(
          child: CustomPaint(painter: _RingsPainter(_c, widget.size, widget.color, widget.ring)),
        ),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.a, this.size, this.color, this.ring) : super(repaint: a);

  final Animation<double> a;
  final double size;
  final Color color;
  final bool ring;

  @override
  void paint(Canvas canvas, Size box) {
    final c = box.center(Offset.zero);
    final base = size / 2 + 7;
    for (var i = 0; i < 2; i++) {
      final start = i * 0.24;
      final v = ((a.value - start) / (1 - start)).clamp(0.0, 1.0);
      if (v <= 0 || v >= 1) continue;
      final e = Curves.easeOutCubic.transform(v);
      canvas.drawCircle(
        c,
        base + 58 * e,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 * (1 - e) + 0.5
          ..color = color.withValues(alpha: (1 - v) * (i == 0 ? 0.4 : 0.22)),
      );
    }
    if (ring) {
      final show = Curves.easeOut.transform((a.value / 0.35).clamp(0.0, 1.0));
      canvas.drawCircle(
        c,
        base,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = color.withValues(alpha: 0.5 * show),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.size != size || old.color != color || old.ring != ring;
}
