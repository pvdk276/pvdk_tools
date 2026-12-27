import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Video toàn màn hình: ẩn thanh hệ thống khi vào, hiện lại khi thoát.
class FullscreenVideo extends StatefulWidget {
  const FullscreenVideo({super.key, required this.child});

  final Widget child;

  @override
  State<FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<FullscreenVideo> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(color: Colors.black, child: widget.child);
}
