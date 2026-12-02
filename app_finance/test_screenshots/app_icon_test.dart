// Vẽ icon app và xuất PNG 1024px.
// Chạy: flutter test test_screenshots/app_icon_test.dart --update-goldens
//       dart run flutter_launcher_icons
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _teal = Color(0xFF0D9488);
const _navy = Color(0xFF1E3A8A);
const _gold = Color(0xFFFBBF24);

/// Nền gradient.
class _Background extends StatelessWidget {
  const _Background();

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_teal, _navy]),
    ),
  );
}

/// Ngôi nhà trắng + đồng xu ₫. `scale` thu nhỏ cho vùng an toàn của adaptive icon.
class _Mark extends StatelessWidget {
  const _Mark({this.scale = 1});

  final double scale;

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      width: 640 * scale,
      height: 640 * scale,
      child: CustomPaint(painter: _HousePainter()),
    ),
  );
}

class _HousePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final white = Paint()..color = Colors.white;

    // Mái nhà bo tròn
    final roof = Path()
      ..moveTo(w * .06, h * .47)
      ..lineTo(w * .5, h * .08)
      ..lineTo(w * .94, h * .47);
    canvas.drawPath(
      roof,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // Ống khói
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * .68, h * .12, w * .1, h * .2), Radius.circular(w * .03)),
      white,
    );
    // Thân nhà
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(w * .17, h * .42, w * .66, h * .5),
        bottomLeft: Radius.circular(w * .09),
        bottomRight: Radius.circular(w * .09),
      ),
      white,
    );

    // Đồng xu vàng
    final c = Offset(w * .5, h * .655);
    final r = w * .19;
    canvas.drawCircle(c, r, Paint()..color = _gold);
    canvas.drawCircle(
      c,
      r * .8,
      Paint()
        ..color = const Color(0xFFF59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * .016,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '₫',
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: r * 1.25,
          fontWeight: FontWeight.w900,
          color: _navy,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2 + r * .04));

    // Lấp lánh nhỏ
    final spark = Paint()..color = _gold;
    _star(canvas, Offset(w * .86, h * .2), w * .045, spark);
  }

  void _star(Canvas canvas, Offset c, double r, Paint p) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4 - math.pi / 2;
      final rr = i.isEven ? r : r * .35;
      final pt = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(path..close(), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Future<void> _loadRoboto() async {
  final home = Platform.environment['HOME'];
  final dir = [
    '$home/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts',
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  ].firstWhere((d) => Directory(d).existsSync());
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.view(File('$dir/Roboto-Black.ttf').readAsBytesSync().buffer)));
  await loader.load();
}

void main() {
  setUpAll(_loadRoboto);

  Future<void> render(WidgetTester tester, Widget child, String file) async {
    tester.view.physicalSize = const Size(1024, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        child: Directionality(textDirection: TextDirection.ltr, child: child),
      ),
    );
    await expectLater(find.byType(RepaintBoundary).first, matchesGoldenFile('../assets/icon/$file'));
  }

  testWidgets('icon đầy đủ (iOS, web, desktop, Android cũ)', (t) async {
    await render(t, const Stack(fit: StackFit.expand, children: [_Background(), _Mark()]), 'app_icon.png');
  });

  testWidgets('adaptive icon Android: nền', (t) async {
    await render(t, const _Background(), 'app_icon_background.png');
  });

  testWidgets('adaptive icon Android: tiền cảnh (vùng an toàn 66%)', (t) async {
    await render(t, const _Mark(scale: .62), 'app_icon_foreground.png');
  });
}
