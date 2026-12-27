import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/native.dart';

/// Kính lỏng (Liquid Glass) kiểu Apple: làm mờ + tăng bão hòa nội dung phía sau,
/// phủ lớp màu trong suốt, viền sáng mảnh phản chiếu ánh sáng và bóng đổ mềm.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(28)),
    this.shape = BoxShape.rectangle,
    this.tint,
    this.blur = 22,
    this.opacity,
    this.padding,
    this.shadow = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final BoxShape shape;

  /// Màu nhuộm kính (vd màu nhấn cho nút chính). Mặc định: trắng / xám đậm theo chế độ.
  final Color? tint;
  final double blur;

  /// Độ đậm của lớp màu (0..1). Mặc định theo chế độ sáng / tối.
  final double? opacity;
  final EdgeInsetsGeometry? padding;
  final bool shadow;

  /// Ma trận tăng bão hòa 1.6 lần: màu phía sau kính trông "sống" hơn như kính của Apple.
  static const _saturate = <double>[
    1.4524, -0.4288, -0.0236, 0, 0, //
    -0.1276, 1.1712, -0.0436, 0, 0, //
    -0.1276, -0.4288, 1.5564, 0, 0, //
    0, 0, 0, 1, 0,
  ];

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final circle = shape == BoxShape.circle;
    final base = tint ?? (dark ? const Color(0xFF2C2C2E) : Colors.white);
    final a = opacity ?? (tint != null ? .82 : (dark ? (Native.isTv ? .74 : .62) : .66));
    final decoration = BoxDecoration(
      shape: shape,
      borderRadius: circle ? null : borderRadius,
      // Ánh sáng chiếu từ trên xuống: phía trên sáng hơn.
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          base.withValues(alpha: (a + .1).clamp(0, 1)),
          base.withValues(alpha: a - .06),
        ],
      ),
      border: Border.all(
        color: tint != null
            ? Colors.white.withValues(alpha: .28)
            : (dark ? Colors.white.withValues(alpha: .14) : Colors.white.withValues(alpha: .8)),
        width: dark ? .6 : 1,
      ),
    );
    final body = DecoratedBox(
      decoration: decoration,
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    // TV: GPU yếu, làm mờ nền nhiều ô cùng lúc gây giật; thay bằng lớp màu trong đậm hơn.
    Widget glass = Native.isTv
        ? body
        : BackdropFilter(
            // iOS, macOS: trang web là platform view, chỉ làm mờ được bằng blur thuần (filter ghép bị bỏ qua).
            filter: Platform.isIOS || Platform.isMacOS
                ? ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur)
                : ui.ImageFilter.compose(
                    outer: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                    inner: const ui.ColorFilter.matrix(_saturate),
                  ),
            child: body,
          );
    glass = circle ? ClipOval(child: glass) : ClipRRect(borderRadius: borderRadius, child: glass);
    if (!shadow) return glass;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: shape,
        borderRadius: circle ? null : borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .45 : .12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .2 : .04),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: glass,
    );
  }
}

/// Nút tròn bằng kính (vd nút + trên thanh tab).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 56,
    this.tint,
    this.tooltip,
    this.iconColor,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final Color? tint;
  final String? tooltip;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget b = Glass(
      shape: BoxShape.circle,
      tint: tint,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: size * .5, color: iconColor ?? (tint != null ? Colors.white : cs.primary)),
          ),
        ),
      ),
    );
    if (tooltip != null) b = Tooltip(message: tooltip, child: b);
    return Semantics(button: true, label: tooltip, child: b);
  }
}
