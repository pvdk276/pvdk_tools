import 'package:flutter/material.dart';

/// Mốc chiều rộng cho màn hình lớn (iPad, tablet, desktop).
class Breakpoints {
  /// Từ mốc này: dùng thanh điều hướng dọc (NavigationRail) thay cho thanh dưới.
  static const rail = 600.0;

  /// Từ mốc này: thanh điều hướng dọc mở rộng, hiện cả nhãn bên cạnh icon.
  static const extendedRail = 1200.0;

  /// Độ rộng tối đa của nội dung trang: dòng chữ, danh sách, form không bị kéo giãn trên iPad ngang.
  static const content = 800.0;

  /// Từ mốc này (độ rộng vùng nội dung): chia trang thành 2 cột (iPad ngang, máy tính).
  static const split = 840.0;

  /// Độ rộng tối đa của trang khi chia 2 cột.
  static const splitContent = 1440.0;

  static bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= rail;
}

/// Trang 2 cột trên màn hình lớn; hẹp hơn [Breakpoints.split] thì dùng [narrow] (1 cột, như điện thoại).
/// Chỉ dựng nhánh đang dùng.
class SplitView extends StatelessWidget {
  const SplitView({
    super.key,
    required this.narrow,
    required this.start,
    required this.end,
    this.startFlex = 1,
    this.endFlex = 1,
    this.divider = false,
  });

  final WidgetBuilder narrow;
  final WidgetBuilder start;
  final WidgetBuilder end;
  final int startFlex;
  final int endFlex;

  /// Kẻ đường phân cách giữa 2 cột (danh sách – chi tiết).
  final bool divider;

  static bool isSplit(BoxConstraints c) => c.maxWidth >= Breakpoints.split;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (!isSplit(c)) return ContentWidth(child: narrow(context));
        return ContentWidth(
          maxWidth: Breakpoints.splitContent,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: startFlex, child: start(context)),
              if (divider) const VerticalDivider(width: 1),
              Expanded(flex: endFlex, child: end(context)),
            ],
          ),
        );
      },
    );
  }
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

/// Danh sách – chi tiết trên màn hình lớn: chọn mục ở cột 1 thì mở chi tiết ở cột 2 (không chuyển màn).
/// Mỗi nhóm ([group], vd tab) nhớ mục đang chọn riêng.
class DetailPane extends InheritedWidget {
  const DetailPane({
    super.key,
    required this.split,
    required this.selected,
    required this.onSelect,
    required this.onClear,
    required super.child,
  });

  /// Đang chia 2 cột (false: điện thoại → mở chi tiết bằng màn mới).
  final bool split;

  /// group → key mục đang chọn.
  final Map<String, String> selected;

  /// [ifEmpty]: chỉ chọn khi nhóm chưa có mục nào được chọn (chọn sẵn mục đầu tiên).
  final void Function(String group, String key, WidgetBuilder builder, {bool ifEmpty}) onSelect;
  final void Function(String group) onClear;

  static DetailPane? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<DetailPane>();

  /// Mục [key] của [group] đang mở ở cột chi tiết.
  static bool isSelected(BuildContext context, String group, String key) {
    final p = of(context);
    return p != null && p.split && p.selected[group] == key;
  }

  /// Mở chi tiết: cột 2 (màn hình lớn) hoặc màn mới (điện thoại).
  static void open(BuildContext context, String group, String key, WidgetBuilder builder) {
    final p = of(context);
    if (p != null && p.split) {
      p.onSelect(group, key, builder);
    } else {
      Navigator.push(context, MaterialPageRoute(builder: builder));
    }
  }

  /// Màn hình lớn: nhóm chưa chọn mục nào → mở sẵn mục đầu tiên.
  static void selectDefault(BuildContext context, String group, String key, WidgetBuilder builder) {
    final p = of(context);
    if (p == null || !p.split || p.selected[group] != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => p.onSelect(group, key, builder, ifEmpty: true));
  }

  /// Đóng chi tiết đang mở (vd sau khi xoá mục). Trả về false nếu không ở chế độ 2 cột.
  static bool close(BuildContext context, String group) {
    final p = of(context);
    if (p == null || !p.split) return false;
    p.onClear(group);
    return true;
  }

  @override
  bool updateShouldNotify(DetailPane old) => old.split != split || old.selected != selected;
}
