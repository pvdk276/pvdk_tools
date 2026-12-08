import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'style_mark.dart';

/// Nền thẻ "Còn lại" ở Tổng quan (và ô xem trước trong Cài đặt):
///  - 'gradient': chuyển màu đậm từ màu chủ đạo (mặc định);
///  - tên hoa văn (stripes, dots… — markPatterns): hoa văn trắng mờ trên nền chuyển màu;
///  - 'image': ảnh người dùng chọn + lớp phủ tối pha màu chủ đạo để chữ trắng luôn rõ.
class HeroBackground extends StatelessWidget {
  const HeroBackground({
    super.key,
    required this.style,
    required this.color,
    this.image,
    this.overlay = .5,
    this.patternUnit = 16,
    this.alignment = Alignment.center,
    this.zoom = 1,
  });

  final String style;
  final Color color;
  final Uint8List? image;

  /// Độ đậm lớp phủ trên ảnh (0.2–0.85).
  final double overlay;
  final double patternUnit;

  /// Ảnh: điểm neo (vùng ảnh hiển thị) và mức phóng to quanh điểm đó — chỉnh ở Cài đặt › Giao diện.
  final Alignment alignment;
  final double zoom;

  /// Nền chuyển màu đậm (pha tối từ màu chủ đạo) để chữ trắng rõ ở mọi màu / chế độ.
  static LinearGradient gradientOf(Color c) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color.lerp(c, Colors.white, .08)!,
      Color.lerp(c, const Color(0xFF0B1220), .45)!,
      Color.lerp(c, const Color(0xFF0B1220), .72)!,
    ],
  );

  bool get _hasImage => style == 'image' && image != null;

  @override
  Widget build(BuildContext context) {
    if (_hasImage) {
      final dark = Color.lerp(color, Colors.black, .7)!;
      return Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: Transform.scale(
              scale: zoom,
              alignment: alignment,
              child: Image.memory(image!, fit: BoxFit.cover, alignment: alignment, gaplessPlayback: true),
            ),
          ),
          // Lớp phủ: tối hơn ở góc trên trái (nơi có chữ "Còn lại" + số tiền lớn) và đáy (các viên số liệu).
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  dark.withValues(alpha: (overlay + .15).clamp(0, .95)),
                  dark.withValues(alpha: overlay * .75),
                  Colors.black.withValues(alpha: (overlay + .05).clamp(0, .95)),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final pattern = markPatterns.containsKey(style) && style != 'none' ? style : null;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: gradientOf(color)),
      child: pattern == null
          ? const SizedBox.expand()
          : CustomPaint(
              painter: PatternPainter(pattern, Colors.white.withValues(alpha: .1), unit: patternUnit),
              child: const SizedBox.expand(),
            ),
    );
  }
}
