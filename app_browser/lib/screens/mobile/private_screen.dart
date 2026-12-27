import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../browser/bookmarks.dart';
import '../../browser/private_mode.dart';
import '../../browser/tabs.dart';
import '../../browser/web_tab.dart';
import '../../chat/chat_media.dart';
import '../../core/files.dart';
import '../../core/native.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/passcode.dart';

const _bg = Color(0xFF15131F);

/// Vùng riêng tư: nền tối, chặn chụp màn hình và ảnh xem trước, hỏi mã khóa trước khi hiện nội dung.
class PrivateGate extends StatefulWidget {
  const PrivateGate({super.key, required this.onLeave, required this.builder});

  final VoidCallback onLeave;
  final WidgetBuilder builder;

  @override
  State<PrivateGate> createState() => _PrivateGateState();
}

class _PrivateGateState extends State<PrivateGate> {
  @override
  void initState() {
    super.initState();
    PrivateMode.instance.enter();
  }

  @override
  void dispose() {
    PrivateMode.instance.leave();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Theme(
      data: buildTheme(Brightness.dark),
      child: ListenableBuilder(
        listenable: PrivateMode.instance,
        builder: (context, _) {
          if (!PrivateMode.instance.locked) return Builder(builder: widget.builder);
          return Scaffold(
            backgroundColor: _bg,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: PasscodePad(
                    title: 'Chế độ riêng tư',
                    subtitle: 'Nhập mã khóa để tiếp tục',
                    onSubmit: PrivateMode.instance.unlock,
                    footer: TextButton(
                      onPressed: widget.onLeave,
                      child: Text(Native.privateWindow ? 'Đóng cửa sổ' : 'Quay lại'),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// Trang bắt đầu của tab riêng tư.
class PrivateHome extends StatelessWidget {
  const PrivateHome(this.tab, {super.key});

  final WebTab tab;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ColoredBox(
      color: _bg,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(32, 32, 32, 120),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  Icon(Icons.visibility_off_rounded, size: 60, color: cs.onSurface),
                  const SizedBox(height: 18),
                  Text('Chế độ riêng tư', style: tt.headlineSmall),
                  const SizedBox(height: 12),
                  Text(
                    'Không lưu lịch sử. Cookie và đăng nhập tách khỏi tab thường, được xóa khi đóng hết '
                    '${Native.isDesktop ? 'cửa sổ' : 'tab'} riêng tư.\n\n'
                    'Tệp tải về chỉ nằm trong app, ở mục Tệp riêng tư.\n\n'
                    'Trang web và nhà mạng vẫn có thể biết bạn truy cập.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant, height: 1.4),
                  ),
                  ListenableBuilder(
                    listenable: Bookmarks.private,
                    builder: (context, _) => Padding(
                      padding: const EdgeInsets.only(top: 28),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 14,
                        children: [
                          for (final b in Bookmarks.private.items)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => tab.load(b.url),
                              child: SizedBox(
                                width: 80,
                                child: Column(
                                  children: [
                                    SiteIcon(b.url, size: 56),
                                    const SizedBox(height: 7),
                                    Text(
                                      b.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: cs.onSurface),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mở tab riêng tư mới; trên máy tính thì mở cửa sổ riêng tư.
Future<void> openPrivateTab() async {
  if (!await Native.privateSupported()) {
    toast(
      Platform.isWindows
          ? 'Hãy cập nhật Microsoft Edge WebView2 Runtime để dùng chế độ riêng tư'
          : 'Hãy cập nhật "Android System WebView" trên CH Play để dùng chế độ riêng tư',
    );
    return;
  }
  if (!Native.isDesktop || Native.privateWindow) return Tabs.instance.open(private: true);
  try {
    await Native.openPrivateWindow();
  } catch (e) {
    debugPrint('PrivateWindow: $e');
    toast('Không mở được cửa sổ riêng tư');
  }
}

/// Tệp đã tải trong chế độ riêng tư.
class PrivateFilesScreen extends StatefulWidget {
  const PrivateFilesScreen({super.key});

  @override
  State<PrivateFilesScreen> createState() => _PrivateFilesScreenState();
}

class _PrivateFilesScreenState extends State<PrivateFilesScreen> {
  final _files = PrivateFiles.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_files.refresh());
  }

  Future<void> _open(PrivateFile f) async {
    if (f.isImage || (f.isVideo && !Platform.isWindows)) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: PrivateMode.route),
          builder: (_) => _Preview(f),
        ),
      );
    } else if (Native.isDesktop) {
      await openReceived(f.file.path);
    } else if (await confirmDialog('Mở bằng ứng dụng khác?', 'Ứng dụng đó sẽ đọc được ${f.name}.', ok: 'Mở')) {
      if (!await Native.openPrivateFile(f.file.path)) toast('Không có ứng dụng nào mở được tệp này');
    }
  }

  Future<void> _action(PrivateFile f, String action) async {
    try {
      if (action == 'delete') {
        if (await confirmDialog('Xóa tệp?', f.name, ok: 'Xóa', danger: true)) await _files.delete(f);
      } else if (await confirmDialog(
        'Đưa ra Tải xuống?',
        '${f.name} sẽ không còn riêng tư, ứng dụng khác có thể thấy.',
        ok: 'Đưa ra',
      )) {
        await _files.moveOut(f);
        toast('Đã chuyển sang thư mục Tải xuống');
      }
    } catch (_) {
      toast('Không thực hiện được');
    }
  }

  @override
  Widget build(BuildContext context) => PrivateGate(
    onLeave: () => Navigator.pop(context),
    builder: (context) => PageScaffold(
      title: 'Tệp riêng tư',
      body: ListenableBuilder(
        listenable: _files,
        builder: (context, _) {
          final cs = Theme.of(context).colorScheme;
          if (_files.items.isEmpty && _files.active.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Tệp tải về trong chế độ riêng tư sẽ nằm ở đây.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
            );
          }
          return ListView(
            children: [
              for (final name in _files.active)
                ListTile(
                  leading: const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: const Text('Đang tải…'),
                ),
              for (final f in _files.items)
                ListTile(
                  key: ValueKey(f.name),
                  leading: Icon(
                    f.isImage
                        ? Icons.image_rounded
                        : f.isVideo
                        ? Icons.movie_rounded
                        : Icons.insert_drive_file_rounded,
                    color: cs.primary,
                  ),
                  title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(formatSize(f.stat.size)),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Tùy chọn',
                    routeSettings: const RouteSettings(name: PrivateMode.route),
                    onSelected: (a) => _action(f, a),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'out', child: Text('Đưa ra Tải xuống')),
                      PopupMenuItem(value: 'delete', child: Text('Xóa')),
                    ],
                  ),
                  onTap: () => _open(f),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _Preview extends StatelessWidget {
  const _Preview(this.f);

  final PrivateFile f;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    extendBodyBehindAppBar: true,
    appBar: AppBar(
      backgroundColor: Colors.black38,
      foregroundColor: Colors.white,
      title: Text(f.name, style: const TextStyle(color: Colors.white)),
    ),
    body: f.isVideo
        ? VideoView(() => VideoPlayerController.file(f.file))
        : InteractiveViewer(
            maxScale: 6,
            child: SizedBox.expand(
              child: Image.file(
                f.file,
                cacheWidth: (MediaQuery.sizeOf(context).longestSide * MediaQuery.devicePixelRatioOf(context)).round(),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Center(
                  child: Text('Không mở được ảnh', style: TextStyle(color: Colors.white)),
                ),
              ),
            ),
          ),
  );
}
