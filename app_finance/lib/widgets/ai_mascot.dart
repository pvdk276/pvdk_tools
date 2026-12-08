import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Linh vật trợ lý AI: bé robot tròn có mắt chớp, má hồng, ngôi sao trên đỉnh đầu, nhún nhẹ.
/// [busy]: đang suy nghĩ → mắt híp lại cười, ngôi sao xoay.
class AiMascot extends StatefulWidget {
  const AiMascot({super.key, this.size = 56, this.busy = false, this.animate = true});

  final double size;
  final bool busy;

  /// false: hình tĩnh (VD avatar nhỏ trong danh sách).
  final bool animate;

  @override
  State<AiMascot> createState() => _AiMascotState();
}

class _AiMascotState extends State<AiMascot> with SingleTickerProviderStateMixin {
  /// Một chu kỳ 4 giây: chớp mắt ở đầu chu kỳ, nhún lên xuống theo hình sin.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(AiMascot old) {
    super.didUpdateWidget(old);
    if (widget.animate && !_c.isAnimating) _c.repeat();
    if (!widget.animate && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _MascotPainter(
            t: _c.value,
            busy: widget.busy,
            body: cs.primary,
            body2: cs.tertiary,
            face: Color.alphaBlend(cs.primary.withValues(alpha: .06), Colors.white),
            eye: Color.alphaBlend(cs.primary.withValues(alpha: .35), const Color(0xFF1F2937)),
          ),
        ),
      ),
    );
  }
}

class _MascotPainter extends CustomPainter {
  _MascotPainter({
    required this.t,
    required this.busy,
    required this.body,
    required this.body2,
    required this.face,
    required this.eye,
  });

  final double t;
  final bool busy;
  final Color body;
  final Color body2;
  final Color face;
  final Color eye;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    // Nhún nhẹ (±2% kích thước).
    final bob = math.sin(t * 2 * math.pi) * s * .02;
    canvas.translate(0, bob);

    // Thân tròn gradient + vệt bóng.
    final center = Offset(s / 2, s / 2);
    final r = s / 2;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [body, body2],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(s * .3, s * .2), width: s * .28, height: s * .13),
      Paint()..color = Colors.white.withValues(alpha: .28),
    );

    // Mặt sáng bo tròn.
    final faceRect = RRect.fromRectAndRadius(Rect.fromLTRB(s * .17, s * .3, s * .83, s * .8), Radius.circular(s * .22));
    canvas.drawRRect(faceRect, Paint()..color = face);

    // Má hồng.
    final blush = Paint()..color = const Color(0xFFFF8FA3).withValues(alpha: .55);
    canvas.drawOval(Rect.fromCenter(center: Offset(s * .29, s * .62), width: s * .12, height: s * .07), blush);
    canvas.drawOval(Rect.fromCenter(center: Offset(s * .71, s * .62), width: s * .12, height: s * .07), blush);

    // Mắt: chớp ở đầu chu kỳ; đang bận → mắt cười ^ ^.
    final eyePaint = Paint()..color = eye;
    final left = Offset(s * .38, s * .5);
    final right = Offset(s * .62, s * .5);
    if (busy) {
      final arc = Paint()
        ..color = eye
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .04
        ..strokeCap = StrokeCap.round;
      for (final c in [left, right]) {
        canvas.drawArc(
          Rect.fromCenter(center: c + Offset(0, s * .03), width: s * .12, height: s * .1),
          math.pi,
          math.pi,
          false,
          arc,
        );
      }
    } else {
      final blink = t < .03 ? (1 - math.sin(t / .03 * math.pi)).clamp(.1, 1.0) : 1.0;
      for (final c in [left, right]) {
        canvas.drawOval(Rect.fromCenter(center: c, width: s * .1, height: s * .14 * blink), eyePaint);
        if (blink > .6) {
          // Đốm sáng trong mắt.
          canvas.drawCircle(c + Offset(s * .018, -s * .025), s * .018, Paint()..color = Colors.white);
        }
      }
    }

    // Miệng cười.
    canvas.drawArc(
      Rect.fromCenter(center: Offset(s * .5, s * .63), width: s * .14, height: s * .1),
      .15 * math.pi,
      .7 * math.pi,
      false,
      Paint()
        ..color = eye
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .035
        ..strokeCap = StrokeCap.round,
    );

    // Ngôi sao trên đỉnh đầu (xoay nhanh khi đang bận).
    final starCenter = Offset(s * .5, s * .15);
    canvas.save();
    canvas.translate(starCenter.dx, starCenter.dy);
    canvas.rotate(t * 2 * math.pi * (busy ? 4 : .25));
    canvas.drawPath(_star(s * .09), Paint()..color = const Color(0xFFFFD54F));
    canvas.restore();
  }

  /// Ngôi sao 4 cánh lấp lánh.
  Path _star(double r) {
    final p = Path();
    const n = 4;
    for (var i = 0; i < n * 2; i++) {
      final rad = i.isEven ? r : r * .38;
      final a = i * math.pi / n - math.pi / 2;
      final pt = Offset(math.cos(a) * rad, math.sin(a) * rad);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  bool shouldRepaint(_MascotPainter old) =>
      old.t != t || old.busy != busy || old.body != body || old.body2 != body2 || old.face != face || old.eye != eye;
}
