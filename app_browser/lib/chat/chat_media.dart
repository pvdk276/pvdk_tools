import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../core/api.dart';
import '../core/files.dart';
import '../core/native.dart';
import '../widgets/common.dart';
import 'chat_models.dart';
import 'chat_service.dart';

/// Mở ảnh / video toàn màn hình; tệp khác thì tải về rồi mở bằng app phù hợp.
Future<void> openChatFile(BuildContext context, ChatMessage m) async {
  // video_player không có bản Windows, Linux: tải về để xem bằng app của máy.
  if (m.file!.kind == 'file' || (m.file!.kind == 'video' && (Platform.isWindows || Platform.isLinux))) {
    if (await confirmDialog('Tải tệp?', '${m.file!.name} (${formatSize(m.file!.size)})', ok: 'Tải')) {
      await downloadChatFile(m);
    }
    return;
  }
  await openChatPage(context, _Viewer(m));
}

/// Mở trang phụ toàn màn hình từ khung chat.
Future<void> openChatPage(BuildContext context, Widget page) async {
  // TV: đánh dấu như hộp thoại để Back / OK từ điện thoại đóng được.
  if (Native.isTv) dialogOpen.value = true;
  try {
    await Navigator.push(context, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => page));
  } finally {
    if (Native.isTv) dialogOpen.value = false;
  }
}

Future<void> downloadChatFile(ChatMessage m) async {
  toast('Đang tải ${m.file!.name}…');
  try {
    final path = await ChatService.instance.download(m, (_) {});
    if (!await openReceived(path)) toast('Đã lưu ${m.file!.name}');
  } on ApiException catch (e) {
    toast(e.message);
  }
}

class _Viewer extends StatelessWidget {
  const _Viewer(this.m);

  final ChatMessage m;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    extendBodyBehindAppBar: true,
    appBar: Native.isTv
        ? null
        : AppBar(
            backgroundColor: Colors.black38,
            foregroundColor: Colors.white,
            title: Text(m.userName, style: const TextStyle(color: Colors.white)),
            actions: [
              IconButton(
                tooltip: 'Tải về',
                icon: const Icon(Icons.download_rounded),
                onPressed: () => downloadChatFile(m),
              ),
            ],
          ),
    body: m.file!.kind == 'image'
        ? _Photo(m)
        : VideoView(
            () => VideoPlayerController.networkUrl(Uri.parse(ChatService.fileUrl(m)), httpHeaders: ChatService.headers),
          ),
  );
}

class _Photo extends StatelessWidget {
  const _Photo(this.m);

  final ChatMessage m;

  @override
  Widget build(BuildContext context) {
    final px = MediaQuery.sizeOf(context).longestSide * MediaQuery.devicePixelRatioOf(context);
    // Điện thoại phóng to được nên giữ nét gấp đôi màn hình; TV chỉ cần vừa màn hình.
    final limit = (px * (Native.isTv ? 1 : 2)).round();
    return Focus(
      autofocus: true,
      child: InteractiveViewer(
        maxScale: 6,
        child: SizedBox.expand(
          child: Image(
            image: ResizeImage(
              NetworkImage(ChatService.fileUrl(m), headers: ChatService.headers),
              width: limit,
              height: limit,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.contain,
            loadingBuilder: (_, child, p) => p == null ? child : const Center(child: CircularProgressIndicator()),
            errorBuilder: (_, _, _) => const Center(
              child: Text('Không mở được ảnh', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Trình phát video toàn màn hình; tự hủy bộ phát do [create] tạo.
class VideoView extends StatefulWidget {
  const VideoView(this.create, {super.key});

  final VideoPlayerController Function() create;

  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  late final _c = widget.create();
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _c.initialize();
      if (!mounted) return;
      setState(() {});
      await _c.play();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_c.dispose());
    super.dispose();
  }

  void _toggle() => _c.value.isPlaying ? _c.pause() : _c.play();

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.mediaPlayPause) {
      _toggle();
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      _c.seekTo(_c.value.position + Duration(seconds: k == LogicalKeyboardKey.arrowLeft ? -10 : 10));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Center(
        child: Text('Không phát được video này.', style: TextStyle(color: Colors.white)),
      );
    }
    if (!_c.value.isInitialized) return const Center(child: CircularProgressIndicator());
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(aspectRatio: _c.value.aspectRatio, child: VideoPlayer(_c)),
            ValueListenableBuilder(
              valueListenable: _c,
              builder: (_, v, _) => v.isBuffering
                  ? const CircularProgressIndicator()
                  : v.isPlaying
                  ? const SizedBox.shrink()
                  : const Icon(Icons.play_circle_fill_rounded, size: 84, color: Colors.white70),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 32,
              child: VideoProgressIndicator(
                _c,
                allowScrubbing: true,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
