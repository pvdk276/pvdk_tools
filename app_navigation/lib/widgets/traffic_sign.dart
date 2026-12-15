import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';

/// Biển báo giao thông Việt Nam vẽ bằng CustomPainter (không cần ảnh).
class TrafficSign extends StatelessWidget {
  const TrafficSign._(this._kind, {this.text, required this.label, this.size = defaultSize});

  factory TrafficSign.maxSpeed(int v, {double size = defaultSize}) =>
      TrafficSign._(_Kind.maxSpeed, text: '$v', label: 'Tốc độ tối đa $v km/h', size: size);

  factory TrafficSign.minSpeed(int v, {double size = defaultSize}) =>
      TrafficSign._(_Kind.minSpeed, text: '$v', label: 'Tốc độ tối thiểu $v km/h', size: size);

  factory TrafficSign.stopping(String s, {double size = defaultSize}) => switch (s) {
    'no_stopping' => TrafficSign._(_Kind.noStopping, label: 'Cấm dừng và đỗ xe', size: size),
    'no_parking' => TrafficSign._(_Kind.noParking, label: 'Cấm đỗ xe', size: size),
    _ => TrafficSign._(_Kind.parking, label: 'Được đỗ xe', size: size),
  };

  /// Biển khác từ máy chủ (RoadSign.code); null nếu app chưa biết vẽ loại này.
  static TrafficSign? fromRoadSign(RoadSign s, {double size = defaultSize}) {
    final compact = (s.value ?? '').replaceAll(' ', '');
    final kind = switch (s.code) {
      'no_overtaking' => _Kind.noOvertaking,
      'no_left_turn' => _Kind.noLeftTurn,
      'no_right_turn' => _Kind.noRightTurn,
      'no_u_turn' => _Kind.noUTurn,
      'one_way' => _Kind.oneWay,
      'no_motor_vehicles' => _Kind.noMotorVehicles,
      'no_cars' => _Kind.noCars,
      'no_trucks' => _Kind.noTrucks,
      'no_motorcycles' => _Kind.noMotorcycles,
      'max_weight' => _Kind.maxWeight,
      'max_height' => _Kind.maxHeight,
      'max_width' => _Kind.maxWidth,
      'toll' => _Kind.toll,
      'speed_camera' => _Kind.speedCamera,
      'lanes' => _Kind.lanes,
      'reserved_lane' => _Kind.reservedLane,
      'reserved_lane_end' => _Kind.reservedLaneEnd,
      _ => null,
    };
    if (kind == null) return null;
    if (kind == _Kind.reservedLane || kind == _Kind.reservedLaneEnd) {
      return TrafficSign._(kind, text: s.value ?? 'bus', label: s.label, size: size);
    }
    if (kind == _Kind.lanes) return TrafficSign._(kind, text: s.value ?? _sampleLanes, label: s.label, size: size);
    return TrafficSign._(kind, text: compact.isEmpty ? null : compact, label: s.label, size: size);
  }

  /// Mẫu biển chia làn khi không có dữ liệu làn (chú giải, Cài đặt).
  static const _sampleLanes = 'L|S|S,R';

  final _Kind _kind;
  final String? text;
  final String label;
  final double size;

  static const defaultSize = 46.0;

  /// Chiều rộng thật: biển chia làn rộng theo số làn, biển khác vuông.
  double get width => _kind == _Kind.lanes ? size * math.max(1.0, .12 + _LaneSpec.parse(text!).length * .5) : size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    // Không dùng Tooltip: thanh thông tin đường nằm ngoài Navigator nên không có Overlay.
    child: CustomPaint(size: Size(width, size), painter: _SignPainter(_kind, text)),
  );
}

/// Biển bị vô hiệu (biển OSM bị biển của bạn thay / ẩn): xám, mờ.
class DisabledSign extends StatelessWidget {
  const DisabledSign({super.key, required this.child});

  final Widget child;

  static const _greyscale = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: .45,
    child: ColorFiltered(colorFilter: _greyscale, child: child),
  );
}

enum _Kind {
  maxSpeed,
  minSpeed,
  noStopping,
  noParking,
  parking,
  noOvertaking,
  noLeftTurn,
  noRightTurn,
  noUTurn,
  oneWay,
  noMotorVehicles,
  noCars,
  noTrucks,
  noMotorcycles,
  maxWeight,
  maxHeight,
  maxWidth,
  toll,
  speedCamera,
  lanes,
  reservedLane,
  reservedLaneEnd,
}

/// Một làn của biển chia làn: hướng (L, SL, S, SR, R, U), tốc độ tối đa, loại xe dành riêng (c, m, t, b).
/// Cùng định dạng value với RoadInfoService::lanes: "L|S@80|S,R@60:m".
class _LaneSpec {
  const _LaneSpec(this.turns, this.speed, this.vehicles);

  final List<String> turns;
  final int? speed;
  final String vehicles;

  static List<_LaneSpec> parse(String v) => [
    for (final lane in v.split('|'))
      if (RegExp(r'^([A-Z,]*)(?:@(\d+))?(?::([a-z]+))?$').firstMatch(lane.trim()) case final m?)
        _LaneSpec(
          [
            for (final t in (m[1] ?? '').split(','))
              if (t.isNotEmpty) t,
          ],
          int.tryParse(m[2] ?? ''),
          m[3] ?? '',
        ),
  ];
}

class _SignPainter extends CustomPainter {
  _SignPainter(this.kind, this.text);

  final _Kind kind;
  final String? text;

  static const _red = Color(0xFFD7141A);
  static const _blue = Color(0xFF0055A4);
  static const _yellow = Color(0xFFFFCC00);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final fill = Paint()..style = PaintingStyle.fill;

    switch (kind) {
      // Biển chỉ dẫn hình vuông xanh.
      case _Kind.parking || _Kind.oneWay || _Kind.toll:
        final rect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width * .14));
        canvas.drawRRect(rect, fill..color = _blue);
        canvas.drawRRect(
          rect.deflate(size.width * .05),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.width * .035
            ..color = Colors.white,
        );
        switch (kind) {
          case _Kind.parking:
            _text(canvas, c, 'P', size.width * .62, Colors.white);
          case _Kind.oneWay:
            _icon(canvas, c, Icons.arrow_upward_rounded, size.width * .72, Colors.white);
          default:
            _text(canvas, c.translate(0, -r * .2), 'THU', size.width * .24, Colors.white);
            _text(canvas, c.translate(0, r * .24), 'PHÍ', size.width * .24, Colors.white);
        }
        return;

      // Biển cảnh báo tam giác vàng viền đỏ.
      case _Kind.speedCamera:
        final h = size.height;
        final tri = Path()
          ..moveTo(c.dx, h * .04)
          ..lineTo(size.width * .98, h * .92)
          ..lineTo(size.width * .02, h * .92)
          ..close();
        canvas.drawPath(tri, fill..color = _red);
        final inner = Path()
          ..moveTo(c.dx, h * .2)
          ..lineTo(size.width * .84, h * .83)
          ..lineTo(size.width * .16, h * .83)
          ..close();
        canvas.drawPath(inner, fill..color = _yellow);
        _icon(canvas, Offset(c.dx, h * .62), Icons.photo_camera_rounded, size.width * .34, Colors.black);
        return;

      case _Kind.lanes:
        _lanes(canvas, size);
        return;

      // R.412a–h làn dành riêng / R.412i–p hết làn dành riêng: nền xanh, hình xe trắng (hết làn: gạch chéo đỏ),
      // mũi tên chỉ xuống làn ở dưới.
      case _Kind.reservedLane || _Kind.reservedLaneEnd:
        final rect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.width * .14));
        canvas.drawRRect(rect, fill..color = _blue);
        canvas.drawRRect(
          rect.deflate(size.width * .05),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.width * .035
            ..color = Colors.white,
        );
        final icons = switch (text) {
          'coach' => [Icons.airport_shuttle_rounded],
          'car' => [Icons.directions_car_filled_rounded],
          'truck' => [Icons.local_shipping_rounded],
          'motorcycle' => [Icons.two_wheeler_rounded],
          'motorcar' => [Icons.time_to_leave_rounded],
          'motorcycle_bicycle' => [Icons.two_wheeler_rounded, Icons.pedal_bike_rounded],
          'bicycle' => [Icons.pedal_bike_rounded],
          _ => [Icons.directions_bus_filled_rounded],
        };
        final iconSize = size.width * (icons.length > 1 ? .4 : .56);
        for (final (i, icon) in icons.indexed) {
          _icon(canvas, Offset(c.dx + (i - (icons.length - 1) / 2) * iconSize, size.height * .4), icon, iconSize, Colors.white);
        }
        // Mũi tên trắng chỉ xuống làn.
        final a = size.width * .09;
        final tipY = size.height * .86;
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, tipY)
            ..lineTo(c.dx - a, tipY - a)
            ..lineTo(c.dx + a, tipY - a)
            ..close(),
          fill..color = Colors.white,
        );
        canvas.drawLine(
          Offset(c.dx, size.height * .7),
          Offset(c.dx, tipY - a),
          Paint()
            ..color = Colors.white
            ..strokeWidth = size.width * .05,
        );
        if (kind == _Kind.reservedLaneEnd) {
          canvas.drawLine(
            Offset(size.width * .86, size.height * .14),
            Offset(size.width * .14, size.height * .86),
            Paint()
              ..color = _red
              ..strokeWidth = size.width * .1
              ..strokeCap = StrokeCap.round,
          );
        }
        return;

      default:
        break;
    }

    // Biển tròn: viền trắng mảnh ngoài cùng để nổi trên nền tối.
    canvas.drawCircle(c, r, fill..color = Colors.white);
    switch (kind) {
      case _Kind.maxSpeed:
        _prohibition(canvas, c, r);
        _text(canvas, c, text!, r * (text!.length >= 3 ? .78 : .95), Colors.black);
      case _Kind.minSpeed:
        canvas.drawCircle(c, r * .96, fill..color = _blue);
        _text(canvas, c, text!, r * (text!.length >= 3 ? .8 : 1.0), Colors.white);
      case _Kind.noStopping || _Kind.noParking:
        canvas.drawCircle(c, r * .96, fill..color = _red);
        canvas.drawCircle(c, r * .74, fill..color = _blue);
        final bar = Paint()
          ..color = _red
          ..strokeWidth = r * .2;
        final d = r * .74 * math.cos(math.pi / 4);
        canvas.save();
        canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r * .74)));
        canvas.drawLine(c.translate(-d, -d), c.translate(d, d), bar);
        if (kind == _Kind.noStopping) canvas.drawLine(c.translate(d, -d), c.translate(-d, d), bar);
        canvas.restore();
      case _Kind.noOvertaking:
        // P.125: xe đỏ bên trái, xe đen bên phải.
        _prohibition(canvas, c, r);
        _icon(canvas, c.translate(-r * .3, 0), Icons.directions_car_filled_rounded, r * .78, _red);
        _icon(canvas, c.translate(r * .3, 0), Icons.directions_car_filled_rounded, r * .78, Colors.black);
      case _Kind.noLeftTurn || _Kind.noRightTurn || _Kind.noUTurn:
        // P.123a / P.123b / P.124a: mũi tên rẽ / quay đầu đen, gạch chéo đỏ.
        _prohibition(canvas, c, r);
        final arrow = switch (kind) {
          _Kind.noLeftTurn => Icons.turn_left_rounded,
          _Kind.noRightTurn => Icons.turn_right_rounded,
          _ => Icons.u_turn_left_rounded,
        };
        _icon(canvas, c, arrow, r * 1.15, Colors.black);
        final d = r * .76 * math.cos(math.pi / 4);
        canvas.drawLine(
          c.translate(-d, -d),
          c.translate(d, d),
          Paint()
            ..color = _red
            ..strokeWidth = r * .16,
        );
      case _Kind.noCars:
        _prohibition(canvas, c, r);
        _icon(canvas, c, Icons.directions_car_filled_rounded, r * 1.1, Colors.black);
      case _Kind.noTrucks:
        _prohibition(canvas, c, r);
        _icon(canvas, c, Icons.local_shipping_rounded, r * 1.05, Colors.black);
      case _Kind.noMotorcycles:
        _prohibition(canvas, c, r);
        _icon(canvas, c, Icons.two_wheeler_rounded, r * 1.1, Colors.black);
      case _Kind.noMotorVehicles:
        _prohibition(canvas, c, r);
        _icon(canvas, c.translate(0, -r * .26), Icons.directions_car_filled_rounded, r * .7, Colors.black);
        _icon(canvas, c.translate(0, r * .3), Icons.two_wheeler_rounded, r * .7, Colors.black);
      case _Kind.maxWeight:
        _prohibition(canvas, c, r);
        _text(canvas, c, text ?? '', r * (text != null && text!.length > 3 ? .5 : .62), Colors.black);
      case _Kind.maxHeight || _Kind.maxWidth:
        _prohibition(canvas, c, r);
        _text(canvas, c, text ?? '', r * (text != null && text!.length > 4 ? .42 : .5), Colors.black);
        // Hai tam giác chỉ chiều đo: trên/dưới (chiều cao) hoặc trái/phải (chiều rộng).
        final t = r * .16;
        final black = Paint()..color = Colors.black;
        for (final s in [-1.0, 1.0]) {
          final tip = kind == _Kind.maxHeight ? c.translate(0, s * r * .38) : c.translate(s * r * .52, 0);
          final p = kind == _Kind.maxHeight
              ? (Path()
                  ..moveTo(tip.dx, tip.dy)
                  ..lineTo(tip.dx - t, tip.dy + s * t * 1.1)
                  ..lineTo(tip.dx + t, tip.dy + s * t * 1.1)
                  ..close())
              : (Path()
                  ..moveTo(tip.dx, tip.dy)
                  ..lineTo(tip.dx + s * t * 1.1, tip.dy - t)
                  ..lineTo(tip.dx + s * t * 1.1, tip.dy + t)
                  ..close());
          canvas.drawPath(p, black);
        }
      default:
        break;
    }
  }

  /// Biển chia làn: nền xanh, vạch trắng đứt giữa các làn; mỗi làn có biển tốc độ (nếu có), mũi tên hướng đi
  /// (nhiều hướng thì chồng lên nhau như mũi tên trên mặt đường) và loại xe dành riêng.
  void _lanes(Canvas canvas, Size size) {
    final lanes = _LaneSpec.parse(text ?? '');
    if (lanes.isEmpty) return;
    final h = size.height;
    final rect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h * .12));
    canvas.drawRRect(rect, Paint()..color = _blue);
    canvas.drawRRect(
      rect.deflate(h * .045),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = h * .03
        ..color = Colors.white,
    );
    final pad = h * .06;
    final laneW = (size.width - pad * 2) / lanes.length;
    final hasSpeed = lanes.any((l) => l.speed != null);
    final hasVehicle = lanes.any((l) => l.vehicles.isNotEmpty);
    final top = hasSpeed ? h * .38 : h * .1;
    final bottom = hasVehicle ? h * .7 : h * .92;
    final arrowSize = math.min(laneW * 1.05, bottom - top);
    final dash = Paint()
      ..color = Colors.white
      ..strokeWidth = h * .025;
    for (var i = 1; i < lanes.length; i++) {
      final x = pad + laneW * i;
      for (var y = h * .12; y < h * .88; y += h * .12) {
        canvas.drawLine(Offset(x, y), Offset(x, y + h * .06), dash);
      }
    }
    for (final (i, l) in lanes.indexed) {
      final cx = pad + laneW * (i + 0.5);
      if (l.speed case final v?) {
        final r = math.min(laneW * .36, h * .15);
        final c = Offset(cx, h * .2);
        canvas.drawCircle(c, r, Paint()..color = _red);
        canvas.drawCircle(c, r * .78, Paint()..color = Colors.white);
        _text(canvas, c, '$v', r * ('$v'.length >= 3 ? .8 : 1.0), Colors.black);
      }
      final mid = Offset(cx, (top + bottom) / 2);
      for (final t in l.turns) {
        final icon = switch (t) {
          'L' => Icons.turn_left_rounded,
          'SL' => Icons.turn_slight_left_rounded,
          'SR' => Icons.turn_slight_right_rounded,
          'R' => Icons.turn_right_rounded,
          'U' => Icons.u_turn_left_rounded,
          _ => Icons.straight_rounded,
        };
        _icon(canvas, mid, icon, arrowSize, Colors.white);
      }
      if (l.vehicles.isNotEmpty) {
        final icons = [
          for (final v in l.vehicles.split(''))
            switch (v) {
              'm' => Icons.two_wheeler_rounded,
              't' => Icons.local_shipping_rounded,
              'b' => Icons.directions_bus_filled_rounded,
              _ => Icons.directions_car_filled_rounded,
            },
        ];
        final s = math.min(laneW * .8 / icons.length, h * .2);
        for (final (j, icon) in icons.indexed) {
          _icon(canvas, Offset(cx + (j - (icons.length - 1) / 2) * s, h * .81), icon, s, Colors.white);
        }
      }
    }
  }

  /// Biển cấm: viền đỏ, nền trắng.
  void _prohibition(Canvas canvas, Offset c, double r) {
    final fill = Paint();
    canvas.drawCircle(c, r * .96, fill..color = _red);
    canvas.drawCircle(c, r * .76, fill..color = Colors.white);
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

  void _icon(Canvas canvas, Offset center, IconData icon, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: size, color: color, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.kind != kind || old.text != text;
}
