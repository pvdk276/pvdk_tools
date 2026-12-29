import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

/// Linux: trang web là một lớp GTK nằm trên toàn bộ giao diện Flutter, thứ gì của app nổi trên trang đều bị nó che.
/// Các biến dưới đây cho linux_web.dart biết phải nhường chỗ ở đâu; nền tảng khác không dùng.

/// Đang có lớp phủ kín trang mà không phải là một route (gợi ý địa chỉ).
final pageCovered = ValueNotifier(false);

/// Vùng trên màn hình của các thông báo nhỏ đang nổi trên trang.
final pageOverlays = ValueNotifier<Map<Object, Rect>>(const {});

/// Bọc thông báo nhỏ nổi trên trang web (toast, tin nhắn mới). [margin]: phần viền nằm ngoài [child].
class OverPage extends StatefulWidget {
  const OverPage({super.key, this.margin = 0, required this.child});

  final double margin;
  final Widget child;

  @override
  State<OverPage> createState() => _OverPageState();
}

class _OverPageState extends State<OverPage> {
  final _id = Object();
  Timer? _settled;

  @override
  void initState() {
    super.initState();
    if (!Platform.isLinux) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    // Đo lại khi hiệu ứng hiện ra đã xong.
    _settled = Timer(const Duration(milliseconds: 320), _report);
  }

  void _report() {
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final rect = (box.localToGlobal(Offset.zero) & box.size).inflate(widget.margin);
    pageOverlays.value = {...pageOverlays.value, _id: rect};
  }

  @override
  void dispose() {
    _settled?.cancel();
    if (Platform.isLinux) {
      // Không báo ngay: đang gỡ giao diện.
      scheduleMicrotask(() => pageOverlays.value = {...pageOverlays.value}..remove(_id));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
