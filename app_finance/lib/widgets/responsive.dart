import 'package:flutter/material.dart';

/// Mốc chiều rộng cho màn hình lớn (iPad, tablet, desktop).
class Breakpoints {
  /// Từ mốc này: dùng thanh điều hướng dọc (NavigationRail) thay cho thanh dưới.
  static const rail = 600.0;

  /// Từ mốc này: thanh điều hướng dọc mở rộng, hiện cả nhãn bên cạnh icon.
  static const extendedRail = 1200.0;

  /// Độ rộng tối đa của nội dung trang: dòng chữ, danh sách, form không bị kéo giãn trên iPad ngang.
  static const content = 800.0;

  static bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= rail;
}

/// Căn giữa nội dung và giới hạn độ rộng; màn hình hẹp (điện thoại) giữ nguyên.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = Breakpoints.content});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth <= maxWidth) return child;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: maxWidth, height: c.hasBoundedHeight ? c.maxHeight : null, child: child),
        );
      },
    );
  }
}
