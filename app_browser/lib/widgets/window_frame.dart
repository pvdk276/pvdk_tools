import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../browser/mac_web.dart';
import '../core/native.dart';

/// Máy tính: cửa sổ không có thanh tiêu đề, nội dung app chạy lên tận mép trên. Chiều cao này khớp với hàng nút của
/// macOS (WindowChrome.swift).
const windowBarHeight = 40.0;

/// Cửa sổ đang toàn màn hình: không còn nút cửa sổ.
final windowFullscreen = ValueNotifier(false);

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

/// Bọc cả app trên máy tính: chừa hàng trên cùng cho mọi màn hình, kéo hàng đó để dời cửa sổ, nút cửa sổ của Windows.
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
            if (Platform.isWindows) ...[
              const Positioned(right: 0, top: 0, height: windowBarHeight, child: _Buttons()),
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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget button(IconData icon, String label, VoidCallback onTap, {bool close = false}) => Semantics(
      button: true,
      label: label,
      child: InkWell(
        canRequestFocus: false,
        hoverColor: close ? const Color(0xFFC42B1C) : cs.onSurface.withValues(alpha: .1),
        onTap: onTap,
        child: SizedBox(
          width: _button,
          height: windowBarHeight,
          child: Icon(icon, size: 16, color: cs.onSurface),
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
