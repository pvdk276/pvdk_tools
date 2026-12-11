import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/road_tracker.dart';
import '../main.dart';

/// Thanh thông tin đường luôn hiển thị ở đáy màn hình: tên đường, tốc độ hiện tại,
/// biển tốc độ tối đa / tối thiểu và biển dừng đỗ (chỉ khi có dữ liệu).
class RoadInfoBar extends StatelessWidget {
  const RoadInfoBar({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: RoadTracker.instance,
      builder: (context, _) {
        final t = RoadTracker.instance;
        final info = t.info;
        final speed = t.speedKmh;
        final street = info?.street ?? (t.position == null ? 'Đang chờ vị trí…' : 'Đường chưa có tên');
        final note = switch (info?.source) {
          'unavailable' => 'Không lấy được dữ liệu đường lúc này',
          null => 'Đang lấy thông tin đường…',
          _ when info!.maxSpeed == null && info.minSpeed == null && info.stopping == null => 'Chưa có dữ liệu biển báo cho đoạn này',
          _ => 'Theo OpenStreetMap — luôn tuân theo biển báo thực tế',
        };
        return Material(
          color: cs.surfaceContainerLowest,
          elevation: 8,
          shadowColor: Colors.black26,
          child: SafeArea(
            top: false,
            child: InkWell(
              onTap: _explain,
              child: LayoutBuilder(
                builder: (context, box) {
                  // Chia đôi màn hình: cửa sổ hẹp / thấp → biển nhỏ hơn, bỏ dòng ghi chú.
                  final width = box.maxWidth;
                  final compact = width < 360 || MediaQuery.sizeOf(context).height < 420;
                  final signSize = compact ? 36.0 : TrafficSign.defaultSize;
                  final signs = <Widget>[
                    if (info?.maxSpeed != null) TrafficSign.maxSpeed(info!.maxSpeed!, size: signSize),
                    if (info?.minSpeed != null) TrafficSign.minSpeed(info!.minSpeed!, size: signSize),
                    if (info?.stopping != null) TrafficSign.stopping(info!.stopping!, size: signSize),
                  ];
                  final title = Text(
                    [street, if (info?.ref != null && info!.ref != street) info.ref].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: compact ? 15 : 17, fontWeight: FontWeight.w700),
                  );
                  final text = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      title,
                      if (!compact) ...[
                        const SizedBox(height: 2),
                        Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                      ],
                    ],
                  );
                  final speedBox = _SpeedNow(speed: speed, exceeding: t.exceeding, compact: compact);
                  final hPad = compact ? 10.0 : 16.0;
                  final gap = compact ? 6.0 : 8.0;

                  // Phần cố định: lề + ô tốc độ + các biển. Tên đường còn < 110dp thì đưa biển xuống dòng dưới.
                  final fixed = hPad + 12 + (compact ? 42 : 52) + 12 + signs.length * (signSize + gap);
                  final stacked = signs.isNotEmpty && width - fixed < 110;

                  return Padding(
                    padding: EdgeInsets.fromLTRB(hPad, compact ? 6 : 10, 12, compact ? 6 : 10),
                    child: stacked
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [speedBox, const SizedBox(width: 10), Expanded(child: text)]),
                              const SizedBox(height: 6),
                              Wrap(spacing: gap, runSpacing: gap, children: signs),
                            ],
                          )
                        : Row(
                            children: [
                              speedBox,
                              const SizedBox(width: 12),
                              Expanded(child: text),
                              for (final sign in signs) ...[SizedBox(width: gap), sign],
                            ],
                          ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  static void _explain() {
    final context = NavigationApp.navigatorKey.currentContext;
    if (context == null) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Thông tin đoạn đường', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              for (final (sign, text) in [
                (TrafficSign.maxSpeed(50), 'Tốc độ tối đa cho phép (P.127)'),
                (TrafficSign.minSpeed(30), 'Tốc độ tối thiểu (R.306)'),
                (TrafficSign.stopping('no_stopping'), 'Cấm dừng và đỗ xe (P.130)'),
                (TrafficSign.stopping('no_parking'), 'Cấm đỗ xe (P.131a)'),
                (TrafficSign.stopping('allowed'), 'Được đỗ xe bên phải đường (I.408)'),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [sign, const SizedBox(width: 14), Expanded(child: Text(text))]),
                ),
              const SizedBox(height: 12),
              const Text(
                'Dữ liệu lấy từ bản đồ cộng đồng OpenStreetMap, nhiều đoạn đường ở Việt Nam chưa có. '
                'Biển chỉ hiện khi có dữ liệu; không hiện biển KHÔNG có nghĩa là không có quy định. '
                'Luôn tuân theo biển báo thực tế trên đường.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedNow extends StatelessWidget {
  const _SpeedNow({required this.speed, required this.exceeding, this.compact = false});

  final double? speed;
  final bool exceeding;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = exceeding ? const Color(0xFFFF3B30) : cs.onSurface;
    return SizedBox(
      width: compact ? 42 : 52,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            speed == null ? '–' : speed!.round().toString(),
            style: TextStyle(fontSize: compact ? 20 : 24, height: 1.1, fontWeight: FontWeight.w800, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          Text('km/h', style: TextStyle(fontSize: 11, color: exceeding ? color : cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Biển báo giao thông Việt Nam vẽ bằng CustomPainter (không cần ảnh).
class TrafficSign extends StatelessWidget {
  const TrafficSign._(this._kind, {this.value, required this.label, this.size = defaultSize});

  factory TrafficSign.maxSpeed(int v, {double size = defaultSize}) =>
      TrafficSign._(_Kind.maxSpeed, value: v, label: 'Tốc độ tối đa $v km/h', size: size);

  factory TrafficSign.minSpeed(int v, {double size = defaultSize}) =>
      TrafficSign._(_Kind.minSpeed, value: v, label: 'Tốc độ tối thiểu $v km/h', size: size);

  factory TrafficSign.stopping(String s, {double size = defaultSize}) => switch (s) {
    'no_stopping' => TrafficSign._(_Kind.noStopping, label: 'Cấm dừng và đỗ xe', size: size),
    'no_parking' => TrafficSign._(_Kind.noParking, label: 'Cấm đỗ xe', size: size),
    _ => TrafficSign._(_Kind.parking, label: 'Được đỗ xe', size: size),
  };

  final _Kind _kind;
  final int? value;
  final String label;

  static const defaultSize = 46.0;

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    // Không dùng Tooltip: thanh thông tin đường nằm ngoài Navigator nên không có Overlay.
    child: CustomPaint(size: Size.square(size), painter: _SignPainter(_kind, value)),
  );
}

enum _Kind { maxSpeed, minSpeed, noStopping, noParking, parking }

class _SignPainter extends CustomPainter {
  _SignPainter(this.kind, this.value);

  final _Kind kind;
  final int? value;

  static const _red = Color(0xFFD7141A);
  static const _blue = Color(0xFF0055A4);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final fill = Paint()..style = PaintingStyle.fill;

    if (kind == _Kind.parking) {
      final rect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width * .14));
      canvas.drawRRect(rect, fill..color = _blue);
      canvas.drawRRect(rect.deflate(size.width * .05), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * .035
        ..color = Colors.white);
      _text(canvas, c, 'P', size.width * .62, Colors.white);
      return;
    }

    // Viền trắng mảnh ngoài cùng để nổi trên nền tối.
    canvas.drawCircle(c, r, fill..color = Colors.white);
    switch (kind) {
      case _Kind.maxSpeed:
        canvas.drawCircle(c, r * .96, fill..color = _red);
        canvas.drawCircle(c, r * .74, fill..color = Colors.white);
        _text(canvas, c, '$value', r * (value! >= 100 ? .78 : .95), Colors.black);
      case _Kind.minSpeed:
        canvas.drawCircle(c, r * .96, fill..color = _blue);
        _text(canvas, c, '$value', r * (value! >= 100 ? .8 : 1.0), Colors.white);
      case _Kind.noStopping:
      case _Kind.noParking:
        canvas.drawCircle(c, r * .96, fill..color = _red);
        canvas.drawCircle(c, r * .74, fill..color = _blue);
        final bar = Paint()
          ..color = _red
          ..strokeWidth = r * .2
          ..strokeCap = StrokeCap.butt;
        final d = r * .74 * math.cos(math.pi / 4);
        canvas.save();
        canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r * .74)));
        canvas.drawLine(c.translate(-d, -d), c.translate(d, d), bar);
        if (kind == _Kind.noStopping) canvas.drawLine(c.translate(d, -d), c.translate(-d, d), bar);
        canvas.restore();
      case _Kind.parking:
        break;
    }
  }

  void _text(Canvas canvas, Offset center, String s, double fontSize, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w800, height: 1, letterSpacing: -.5),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.kind != kind || old.value != value;
}
