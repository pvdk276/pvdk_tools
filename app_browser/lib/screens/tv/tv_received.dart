import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../browser/private_mode.dart' show PrivateFile;
import '../../chat/chat_media.dart';
import '../../core/files.dart';
import '../../core/native.dart';
import '../../core/passcode.dart';
import '../../remote/tv_controller.dart';
import '../../share/received_files.dart';
import '../../widgets/common.dart';

bool _viewable(PrivateFile f) => f.isImage || f.isVideo || f.isAudio;

/// TV vừa nhận xong tệp: đang ở trang bắt đầu thì mở xem luôn, đang xem web thì hỏi, đang xem phim thì chỉ báo.
Future<void> showReceived(List<String> paths) async {
  await ReceivedFiles.instance.refresh();
  final files = [for (final p in paths) PrivateFile(File(p))];
  final label = files.length == 1 ? files.first.name : '${files.length} tệp';
  final tv = TvController.instance;
  if (tv.cinema || dialogOpen.value || Passcode.instance.locked) {
    return toast('Đã nhận $label. Xem lại ở trang bắt đầu → Tệp đã nhận');
  }
  final view = files.where(_viewable).toList();
  if (!tv.tab.home || view.isEmpty) {
    final ok = await confirmDialog(
      'Đã nhận $label',
      'Tệp nằm ở trang bắt đầu → Tệp đã nhận.',
      ok: view.isEmpty ? 'Mở' : 'Xem',
    );
    if (!ok) return;
  }
  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  if (view.isNotEmpty) return openChatPage(context, _Gallery(view, 0));
  if (files.length == 1) return _openOther(files.first);
  // Hộp thoại chỉ đóng, tab web vẫn đang mở: danh sách nằm ở trang bắt đầu.
  await tv.tab.goHome();
  if (context.mounted) await openReceivedList(context);
}

Future<void> _openOther(PrivateFile f) async {
  if (!await Native.openPrivateFile(f.file.path)) toast('TV chưa có ứng dụng mở được ${f.name}');
}

Future<void> openReceivedList(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _ReceivedScreen()));

class _ReceivedScreen extends StatefulWidget {
  const _ReceivedScreen();

  @override
  State<_ReceivedScreen> createState() => _ReceivedScreenState();
}

class _ReceivedScreenState extends State<_ReceivedScreen> {
  final _files = ReceivedFiles.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_files.refresh());
  }

  Future<void> _open(PrivateFile f) async {
    if (!_viewable(f)) return _openOther(f);
    final view = _files.items.where(_viewable).toList();
    await openChatPage(context, _Gallery(view, view.indexOf(f)));
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: 'Tệp đã nhận',
    body: ListenableBuilder(
      listenable: _files,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final focus = Colors.white.withValues(alpha: .24);
        if (_files.items.isEmpty) {
          return Center(
            child: Text(
              'Chưa có tệp nào. Trên điện thoại, mở menu ⋯ → Gửi tệp rồi chọn TV này.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final (i, f) in _files.items.indexed)
              Row(
                key: ValueKey(f.name),
                children: [
                  Expanded(
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        autofocus: i == 0,
                        focusColor: focus,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        leading: Icon(
                          f.isImage
                              ? Icons.image_rounded
                              : f.isVideo
                              ? Icons.movie_rounded
                              : f.isAudio
                              ? Icons.music_note_rounded
                              : Icons.insert_drive_file_rounded,
                        ),
                        title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(formatSize(f.stat.size)),
                        onTap: () => _open(f),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Xóa',
                    focusColor: focus,
                    icon: const Icon(Icons.delete_rounded),
                    onPressed: () async {
                      if (await confirmDialog('Xóa tệp?', f.name, ok: 'Xóa', danger: true)) await _files.delete(f);
                    },
                  ),
                ],
              ),
          ],
        );
      },
    ),
  );
}

/// Xem lần lượt ảnh và video bằng remote. Ảnh: trái / phải; video: trái / phải để tua, lên / xuống để sang tệp khác.
class _Gallery extends StatefulWidget {
  const _Gallery(this.files, this.start);

  final List<PrivateFile> files;
  final int start;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  late int _index = widget.start;

  /// Mỗi tệp một vùng focus riêng, để phím tới đúng trình phát vừa mở.
  FocusScopeNode _scope = FocusScopeNode();
  bool _caption = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _showCaption();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scope.dispose();
    super.dispose();
  }

  void _showCaption() {
    _caption = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 5), () => setState(() => _caption = false));
  }

  void _go(int by) {
    final next = _index + by;
    if (next < 0 || next >= widget.files.length) return;
    final old = _scope;
    setState(() {
      _index = next;
      _scope = FocusScopeNode();
      _showCaption();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scope.requestFocus();
      old.dispose();
    });
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final by = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (by == 0) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _go(by);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.files[_index];
    final many = widget.files.length > 1;
    final hint = !many
        ? ''
        : '  ·  ${_index + 1}/${widget.files.length}  ·  ${f.isImage ? '◀ ▶' : '▲ ▼'} để xem tệp khác';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        canRequestFocus: false,
        onKeyEvent: _key,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FocusScope(
              key: ValueKey(_index),
              node: _scope,
              autofocus: true,
              child: f.isImage ? _photo(context, f) : VideoView(() => VideoPlayerController.file(f.file)),
            ),
            if (_caption)
              Positioned(
                left: 40,
                right: 40,
                top: 28,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0xB31C1C1E), borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text(
                        '${f.name}$hint',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _photo(BuildContext context, PrivateFile f) {
    final px = (MediaQuery.sizeOf(context).longestSide * MediaQuery.devicePixelRatioOf(context)).round();
    return Focus(
      autofocus: true,
      child: Image(
        image: ResizeImage(FileImage(f.file), width: px, height: px, policy: ResizeImagePolicy.fit),
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Center(
          child: Text('TV không mở được định dạng ảnh này', style: TextStyle(color: Colors.white)),
        ),
      ),
    );
  }
}
