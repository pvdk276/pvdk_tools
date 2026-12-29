import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_all_linux/webview_all_linux.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:window_manager/window_manager.dart';

import '../core/passcode.dart';
import '../widgets/over_page.dart';
import 'desktop_web.dart';

/// Linux: trang web chạy bằng WebKitGTK (cùng nhân với Safari), nối vào webview_flutter qua webview_all_linux.
/// Chưa có cửa sổ riêng tư, chặn quảng cáo và space.
class LinuxWeb extends WebViewPlatform {
  /// WebKitGTK chỉ ghi cookie xuống đĩa với kho có tên; kho mặc định mất đăng nhập mỗi lần tắt app.
  static const _profile = 'main';

  /// Gọi một lần lúc mở app, trước khi tạo trang đầu tiên.
  static Future<void> init() async {
    WebViewPlatform.instance = LinuxWeb();
    await windowManager.ensureInitialized();
    await windowManager.setTitle('KP Browser');
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setMinimumSize(const Size(420, 560));
    try {
      await LinuxWebViewController.ensureEnvironment(
        userDataPath: '${(await getApplicationSupportDirectory()).path}/webview',
        cachePath: '${(await getApplicationCacheDirectory()).path}/webview',
      );
    } catch (e) {
      debugPrint('LinuxWeb: $e');
    }
  }

  static Future<void> clearData() async {
    final c = LinuxWebController();
    try {
      await c.c.prepareSession();
      await c.c.createSessionDataManager().clearAllWebsiteData();
    } finally {
      await c.close();
    }
  }

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      LinuxWebController();

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) =>
      DesktopNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _Widget(params);
}

class LinuxWebController extends DesktopWebController {
  LinuxWebController()
    : super(LinuxWebViewController(const LinuxWebViewControllerCreationParams(profileName: LinuxWeb._profile)));
}

class _Widget extends PlatformWebViewWidget {
  _Widget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => _Page(params.controller as LinuxWebController, key: params.key);
}

/// Trang web là lớp GTK nằm trên Flutter. Có hộp thoại, menu hay màn khóa thì cất trang đi và thay bằng ảnh chụp của
/// nó; có thông báo nhỏ thì cắt bớt mép trang ở chỗ đó.
class _Page extends StatefulWidget {
  const _Page(this.controller, {super.key});

  final LinuxWebController controller;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  static final _changes = Listenable.merge([pageCovered, pageOverlays, Passcode.instance]);

  bool _covered = false;
  bool _hidden = false;
  MemoryImage? _shot;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_update);
  }

  @override
  void dispose() {
    _changes.removeListener(_update);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  void _update() {
    if (!mounted) return;
    final locked = Passcode.instance.locked;
    final covered = locked || pageCovered.value || !(ModalRoute.isCurrentOf(context) ?? true);
    if (covered != _covered) {
      _covered = covered;
      if (covered && !locked) unawaited(_hide());
      if (!covered) _hidden = false;
    }
    // Màn khóa: cất ngay, không giữ ảnh.
    if (locked) _hidden = true;
    if (locked || !covered) _shot = null;
    setState(() {});
  }

  Future<void> _hide() async {
    MemoryImage? shot;
    try {
      // Trang đang chờ trả lời hộp thoại của chính nó thì không chụp được: không đợi lâu.
      final Uint8List? png = await widget.controller.c.takeScreenshot().timeout(const Duration(milliseconds: 250));
      if (png != null && mounted && _covered) {
        shot = MemoryImage(png);
        await precacheImage(shot, context);
      }
    } catch (_) {
      // Không có ảnh thì để nền trống.
    }
    if (!mounted || !_covered || _hidden) return;
    setState(() {
      _hidden = true;
      _shot = shot;
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (_shot case final shot?) Image(image: shot, fit: BoxFit.fill, gaplessPlayback: true),
      Offstage(
        offstage: _hidden,
        child: ClipRect(
          clipper: _Clipper(pageOverlays.value.values.toList(), () => context.findRenderObject() as RenderBox?),
          child: LinuxWebViewWidget(LinuxWebViewWidgetCreationParams(controller: widget.controller.c)).build(context),
        ),
      ),
    ],
  );
}

/// Cắt mép trên / dưới của trang để lộ các thông báo nổi. Trang giữ nguyên kích thước nên không bị dàn lại.
class _Clipper extends CustomClipper<Rect> {
  _Clipper(this.overlays, this.box);

  final List<Rect> overlays;
  final RenderBox? Function() box;

  @override
  Rect getClip(Size size) {
    final page = Offset.zero & size;
    final b = box();
    if (overlays.isEmpty || b == null || !b.attached || !b.hasSize) return page;
    final origin = b.localToGlobal(Offset.zero);
    var top = 0.0, bottom = size.height;
    for (final o in overlays) {
      final r = o.shift(-origin);
      if (!r.overlaps(page)) continue;
      r.center.dy < size.height / 2 ? top = r.bottom > top ? r.bottom : top : bottom = r.top < bottom ? r.top : bottom;
    }
    return top < bottom ? Rect.fromLTRB(0, top, size.width, bottom) : page;
  }

  @override
  bool shouldReclip(_Clipper old) => true;
}
