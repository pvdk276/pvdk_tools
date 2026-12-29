import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../browser/mac_web.dart';
import '../browser/tabs.dart';
import '../core/account.dart';
import '../core/home_background.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import '../screens/mobile/wide_bar.dart';

/// Máy tính: cửa sổ không có thanh tiêu đề, nội dung app chạy lên tận mép trên. Chiều cao này khớp với hàng nút của
/// macOS (WindowChrome.swift).
const windowBarHeight = 40.0;

/// Cửa sổ đang toàn màn hình: không còn nút cửa sổ.
final windowFullscreen = ValueNotifier(false);

/// Đếm số trang đang mở chồng lên nhau, để biết trình duyệt có đang ở trên cùng không.
class PageDepth extends NavigatorObserver {
  static final value = ValueNotifier(0);
  int _count = 0;

  void _add(Route<dynamic> route, int n) {
    if (route is! PageRoute) return;
    _count += n;
    // Có thể đang giữa lượt dựng giao diện: đợi xong mới báo.
    WidgetsBinding.instance.addPostFrameCallback((_) => value.value = _count);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _add(route, 1);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _add(route, -1);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _add(route, -1);
}

/// Chỗ chừa cho các nút cửa sổ ở hàng trên cùng.
EdgeInsets windowButtonInsets(bool fullscreen) => !Native.isDesktop || fullscreen
    ? EdgeInsets.zero
    : Platform.isMacOS
    ? const EdgeInsets.only(left: 78)
    : const EdgeInsets.only(right: _button * 3);

const _button = 46.0;

/// Phóng to hết cỡ / thu lại, như bấm đúp vào thanh tiêu đề.
Future<void> zoomWindow() async {
  if (Platform.isMacOS) return MacWeb.zoomWindow();
  await (await windowManager.isMaximized() ? windowManager.unmaximize() : windowManager.maximize());
}

/// Bọc cả app trên máy tính: chừa hàng trên cùng cho mọi màn hình, kéo hàng đó để dời cửa sổ, nút cửa sổ của Windows, Linux.
/// Trình duyệt ở màn hình lớn tự đặt dải tab vào hàng này (wide_bar.dart).
class WindowFrame extends StatelessWidget {
  const WindowFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: windowFullscreen,
    builder: (context, fullscreen, _) {
      final mq = MediaQuery.of(context);
      final page = MediaQuery(
        data: fullscreen
            ? mq
            : mq.copyWith(
                padding: mq.padding.copyWith(top: windowBarHeight),
                viewPadding: mq.viewPadding.copyWith(top: windowBarHeight),
              ),
        child: child,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          page,
          if (!fullscreen) ...[
            const Positioned(left: 0, right: 0, top: 0, height: windowBarHeight, child: _MoveArea()),
            if (!Platform.isMacOS) const Positioned(right: 0, top: 0, height: windowBarHeight, child: _Buttons()),
            if (Platform.isWindows)
              // Bỏ thanh tiêu đề thì Windows không còn mép trên để kéo giãn.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 4,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeUp,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (_) => windowManager.startResizing(ResizeEdge.top),
                  ),
                ),
              ),
          ],
        ],
      );
    },
  );
}

/// Kéo để dời cửa sổ. Trong suốt với thao tác bấm: nút và tab bên dưới vẫn nhận bình thường.
class _MoveArea extends StatelessWidget {
  const _MoveArea();

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    gestures: {
      _MoveRecognizer: GestureRecognizerFactoryWithHandlers<_MoveRecognizer>(
        _MoveRecognizer.new,
        (r) => r.onStart = (_) => Platform.isMacOS ? MacWeb.moveWindow() : windowManager.startDragging(),
      ),
    },
  );
}

/// Chỉ nhận chuột (cuộn hai ngón trên trackpad không phải là kéo), và phải kéo một đoạn rõ ràng: tay hơi rung lúc bấm
/// tab thì vẫn là bấm.
class _MoveRecognizer extends PanGestureRecognizer {
  _MoveRecognizer() : super(supportedDevices: const {PointerDeviceKind.mouse});

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      globalDistanceMoved.abs() > 6;
}

class _Buttons extends StatelessWidget {
  const _Buttons();

  /// Hàng trên cùng đang là ảnh nền của trang bắt đầu: nút phải màu trắng dù máy đang ở chế độ sáng.
  static bool _onImage(BuildContext context) {
    final tab = Tabs.instance.current;
    final covered = PageDepth.value.value > 1 || Passcode.instance.locked || Account.instance.needsLogin;
    if (tab.private || covered) return false;
    if (!isBigScreen(context) && !tab.home) return false;
    return HomeBackground.of(tab.space).image != null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Tabs.instance, PageDepth.value, Passcode.instance, Account.instance]),
    builder: (context, _) {
      final tab = Tabs.instance.current;
      return ListenableBuilder(
        listenable: Listenable.merge([tab, HomeBackground.of(tab.space)]),
        builder: (context, _) => _row(_onImage(context) ? Colors.white : Theme.of(context).colorScheme.onSurface),
      );
    },
  );

  Widget _row(Color color) {
    Widget button(IconData icon, String label, VoidCallback onTap, {bool close = false}) => Semantics(
      button: true,
      label: label,
      child: InkWell(
        canRequestFocus: false,
        hoverColor: close ? const Color(0xFFC42B1C) : color.withValues(alpha: .1),
        onTap: onTap,
        child: SizedBox(
          width: _button,
          height: windowBarHeight,
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      child: Row(
        children: [
          button(Icons.remove_rounded, 'Thu nhỏ', windowManager.minimize),
          button(Icons.crop_square_rounded, 'Phóng to', zoomWindow),
          button(Icons.close_rounded, 'Đóng', windowManager.close, close: true),
        ],
      ),
    );
  }
}
