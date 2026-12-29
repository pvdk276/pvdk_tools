import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/urls.dart';
import 'over_page.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

void toast(String message) => messengerKey.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: OverPage(margin: 18, child: Text(message)),
      duration: const Duration(seconds: 3),
    ),
  );

/// Hộp thoại đang mở (TV: phím remote phải về giao diện Flutter, lệnh OK / Back từ điện thoại chọn nút).
final dialogOpen = ValueNotifier(false);

Future<bool> confirmDialog(String title, String message, {String ok = 'Đồng ý', bool danger = false}) async {
  final context = navigatorKey.currentContext;
  if (context == null || dialogOpen.value) return false;
  dialogOpen.value = true;
  try {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            autofocus: true,
            style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error) : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(ok),
          ),
        ],
      ),
    );
    return r == true;
  } finally {
    dialogOpen.value = false;
  }
}

/// Hỏi một dòng chữ. Trả null nếu hủy.
Future<String?> promptDialog(String title, {String initial = ''}) async {
  final context = navigatorKey.currentContext;
  if (context == null || dialogOpen.value) return null;
  dialogOpen.value = true;
  var value = initial;
  try {
    return await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          onChanged: (v) => value = v,
          onFieldSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, value), child: const Text('Xong')),
        ],
      ),
    );
  } finally {
    dialogOpen.value = false;
  }
}

/// Nền chuyển màu nhẹ để các lớp kính phía trên có thứ khúc xạ.
class Ambient extends StatelessWidget {
  const Ambient({super.key, required this.child, this.tint});

  /// Màu của space đang mở; null = màu mặc định của app.
  final Color? tint;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget blob(Alignment at, Color c, double r) => DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: at,
          radius: r,
          colors: [
            c.withValues(alpha: dark ? .42 : .34),
            c.withValues(alpha: 0),
          ],
        ),
      ),
    );
    // Màu của space cùng hai màu lân cận.
    Color near(double turn) {
      final hsl = HSLColor.fromColor(tint!);
      return hsl.withHue((hsl.hue + turn) % 360).toColor();
    }

    final (a, b, c) = tint == null
        ? (const Color(0xFF2AA8FF), const Color(0xFF7A5CFF), const Color(0xFF17C6B1))
        : (tint!, near(35), near(-35));
    return ColoredBox(
      color: dark ? const Color(0xFF05070F) : AppColors.groupedLight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                blob(const Alignment(-1.1, -.9), a, 1.1),
                blob(const Alignment(1.2, -.3), b, 1),
                blob(const Alignment(-.3, 1.2), c, 1),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Khung lớn ở cột trái trang bắt đầu.
class PanelFrame extends StatelessWidget {
  const PanelFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      // Không dùng lớp kính mờ: khung lớn, GPU của nhiều TV box yếu.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        color: dark ? const Color(0x80101014) : const Color(0xA6FFFFFF),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? .14 : .8)),
      ),
      // Bo góc bằng ClipRRect: bản Linux chỉ cắt được trang web theo kiểu này.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(27),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// Ô vuông bo góc với chữ cái đầu của trang; màu cố định theo tên miền (không tải favicon từ bên thứ ba).
class SiteIcon extends StatelessWidget {
  const SiteIcon(this.url, {super.key, this.size = 56});

  final String url;
  final double size;

  static const _colors = [
    Color(0xFF0A84FF),
    Color(0xFFFF453A),
    Color(0xFF30B45A),
    Color(0xFFFF9F0A), //
    Color(0xFF8E5CF7), Color(0xFFFF375F), Color(0xFF12A5B8), Color(0xFF5E6AD2),
  ];

  @override
  Widget build(BuildContext context) {
    final host = hostOf(url);
    final c = _colors[host.codeUnits.fold(0, (a, b) => (a * 31 + b) & 0xFFFFFF) % _colors.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .27),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(c, Colors.white, .22)!, c],
        ),
      ),
      child: Text(
        host.isEmpty ? '?' : host.characters.first.toUpperCase(),
        style: TextStyle(color: Colors.white, fontSize: size * .46, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Nhóm dòng kiểu Cài đặt iOS: tiêu đề nằm ngoài thẻ.
class Section extends StatelessWidget {
  const Section({super.key, this.title, this.footer, required this.children});

  final String? title;
  final String? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final small = TextStyle(color: cs.onSurfaceVariant, fontSize: 13);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(title!, style: small),
            ),
          Card(
            child: Column(
              children: [
                for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(indent: 56), c],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(footer!, style: small),
            ),
        ],
      ),
    );
  }
}

/// Trang phụ có nền ambient và thanh tiêu đề trong suốt.
class PageScaffold extends StatelessWidget {
  const PageScaffold({super.key, required this.title, required this.body, this.actions});

  final String title;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Ambient(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: Text(title), actions: actions),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: body),
        ),
      ),
    ),
  );
}
