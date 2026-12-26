import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/files.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import '../remote/tv_controller.dart';
import '../share/share_service.dart';
import '../widgets/common.dart';
import 'chat_map.dart';
import 'chat_media.dart';
import 'chat_models.dart';
import 'chat_service.dart';

/// Liên kết đầy đủ, hoặc gõ tắt: www.… / tên miền có đuôi phổ biến (bỏ qua địa chỉ email, tên tệp).
final _url = RegExp(
  r'https?://[^\s<>"]+'
  r'|(?<![\w@.\-/])(?:www\.(?:[a-z0-9-]+\.)+[a-z]{2,}|(?:[a-z0-9-]+\.)+(?:com|net|org|edu|gov|info|vn|io|app|dev|me|tv|co|ai|be|gl|ly|shop|store|online|site|xyz))'
  r'(?!\.?[\w@-])(?::\d+)?(?:[/?#][^\s<>"]*)?',
  caseSensitive: false,
);

String _address(String text) => text.toLowerCase().startsWith(RegExp('https?://')) ? text : 'https://$text';

/// Khung tin nhắn của một cuộc trò chuyện + ô soạn tin.
class ChatView extends StatefulWidget {
  const ChatView(this.thread, {super.key, required this.onOpenUrl});

  final String thread;
  final void Function(String url) onOpenUrl;

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _chat = ChatService.instance;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _chat.visible.add(widget.thread);
    _chat.addListener(_seen);
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) unawaited(_chat.older(widget.thread));
    });
    unawaited(_chat.open(widget.thread));
    _seen();
  }

  @override
  void dispose() {
    _chat.visible.remove(widget.thread);
    _chat.removeListener(_seen);
    _scroll.dispose();
    super.dispose();
  }

  /// Đánh dấu đã đọc khi khung này thật sự đang ở trước mặt người dùng.
  void _seen() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || Passcode.instance.locked) return;
    final life = WidgetsBinding.instance.lifecycleState;
    if ((life == null || life == AppLifecycleState.resumed) && (ModalRoute.of(context)?.isCurrent ?? true)) {
      _chat.markRead(widget.thread);
    }
  });

  static String _day(DateTime d) {
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    return switch (days) {
      0 => 'Hôm nay',
      1 => 'Hôm qua',
      _ => '${d.day}/${d.month}/${d.year}',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _chat,
    builder: (context, _) {
      final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12);
      final log = _chat.log(widget.thread);
      final group = widget.thread.startsWith('f');
      final out = _chat.outbox.where((o) => o.thread == widget.thread).toList().reversed.toList();
      final items = log.items;
      final empty = items.isEmpty && out.isEmpty;
      return Column(
        children: [
          Expanded(
            child: empty
                ? Center(
                    child: !log.loaded && log.error == null
                        ? const CircularProgressIndicator()
                        : Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              log.error ?? 'Chưa có tin nhắn.\nTin tự xóa sau 6 tháng.',
                              textAlign: TextAlign.center,
                              style: muted.copyWith(fontSize: 14),
                            ),
                          ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    itemCount: out.length + items.length,
                    itemBuilder: (context, i) {
                      if (i < out.length) return _OutgoingBubble(out[i], key: ValueKey(out[i].clientId));
                      final at = items.length - 1 - (i - out.length);
                      final m = items[at];
                      final before = at > 0 ? items[at - 1] : null;
                      final newDay = before == null || _day(before.at) != _day(m.at);
                      return Column(
                        key: ValueKey(m.id),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (newDay)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(_day(m.at), textAlign: TextAlign.center, style: muted),
                            ),
                          if (group && !m.mine && (newDay || before.userId != m.userId))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                              child: Text(m.userName, style: muted),
                            ),
                          _Bubble(m, onOpenUrl: widget.onOpenUrl),
                        ],
                      );
                    },
                  ),
          ),
          Native.isTv ? _TvComposer(widget.thread) : _Composer(widget.thread),
        ],
      );
    },
  );
}

class _Shell extends StatelessWidget {
  const _Shell({required this.mine, required this.child, this.bare = false});

  final bool mine;
  final bool bare;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: bare
            ? null
            : mine
            ? cs.primary
            : (dark ? const Color(0xFF3A3A3C) : Colors.white).withValues(alpha: .92),
      ),
      padding: bare ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: mine && !bare ? Colors.white : cs.onSurface, fontSize: 15.5, height: 1.3),
        child: child,
      ),
    );
  }
}

class _Bubble extends StatefulWidget {
  const _Bubble(this.m, {required this.onOpenUrl});

  final ChatMessage m;
  final void Function(String url) onOpenUrl;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  bool _focused = false;
  final _links = <TapGestureRecognizer>[];

  ChatMessage get m => widget.m;

  @override
  void dispose() {
    _clearLinks();
    super.dispose();
  }

  void _clearLinks() {
    for (final r in _links) {
      r.dispose();
    }
    _links.clear();
  }

  static String _trim(String url) => url.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');

  Widget _text() {
    _clearLinks();
    final spans = <InlineSpan>[];
    var at = 0;
    for (final x in _url.allMatches(m.body)) {
      final url = _trim(x.group(0)!);
      final tap = TapGestureRecognizer()..onTap = () => widget.onOpenUrl(_address(url));
      _links.add(tap);
      spans
        ..add(TextSpan(text: m.body.substring(at, x.start)))
        ..add(
          TextSpan(
            text: url,
            recognizer: tap,
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
        );
      at = x.start + url.length;
    }
    spans.add(TextSpan(text: m.body.substring(at)));
    return Text.rich(TextSpan(children: spans));
  }

  void _activate() {
    if (m.location != null) {
      unawaited(openChatPage(context, LocationScreen(m)));
    } else if (m.file != null) {
      unawaited(openChatFile(context, m));
    } else {
      final url = _url.firstMatch(m.body)?.group(0);
      if (url != null) widget.onOpenUrl(_address(_trim(url)));
    }
  }

  Future<void> _menu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.body.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Sao chép'),
                onTap: () => Navigator.pop(c, 'copy'),
              ),
            if (m.file != null)
              ListTile(
                leading: const Icon(Icons.download_rounded),
                title: const Text('Tải về'),
                onTap: () => Navigator.pop(c, 'save'),
              ),
            if (m.mine)
              ListTile(
                leading: Icon(Icons.undo_rounded, color: Theme.of(c).colorScheme.error),
                title: const Text('Thu hồi'),
                subtitle: const Text('Xóa ở tất cả các máy'),
                onTap: () => Navigator.pop(c, 'remove'),
              ),
          ],
        ),
      ),
    );
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.body));
        toast('Đã sao chép');
      case 'save':
        await downloadChatFile(m);
      case 'remove':
        try {
          await ChatService.instance.remove(m);
        } on ApiException catch (e) {
          toast(e.message);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final media = m.file != null && m.file!.kind != 'file';
    final time = '${m.at.hour}:${m.at.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Align(
        alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
        child: LayoutBuilder(
          builder: (context, box) => ConstrainedBox(
            constraints: BoxConstraints(maxWidth: min(box.maxWidth * .8, 420)),
            child: Tooltip(
              message: time,
              triggerMode: TooltipTriggerMode.manual,
              child: Focus(
                // TV: đi từng tin bằng phím mũi tên, OK để mở ảnh / video / liên kết.
                canRequestFocus: Native.isTv,
                skipTraversal: !Native.isTv,
                onFocusChange: (f) {
                  // Điện thoại: nút "Dừng chia sẻ" bên trong nhận focus cũng gọi tới đây, không vẽ viền.
                  if (!Native.isTv) return;
                  setState(() => _focused = f);
                  if (f) {
                    unawaited(
                      Scrollable.ensureVisible(context, alignment: .5, duration: const Duration(milliseconds: 160)),
                    );
                  }
                },
                onKeyEvent: (_, e) {
                  if (e is! KeyDownEvent ||
                      (e.logicalKey != LogicalKeyboardKey.select && e.logicalKey != LogicalKeyboardKey.enter)) {
                    return KeyEventResult.ignored;
                  }
                  _activate();
                  return KeyEventResult.handled;
                },
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: _focused ? Border.all(color: Colors.white, width: 2) : null,
                  ),
                  child: GestureDetector(
                    onTap: m.file == null && m.location == null ? null : _activate,
                    onLongPress: Native.isTv ? null : _menu,
                    child: Column(
                      crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                      children: [
                        if (m.location != null) _Shell(mine: m.mine, bare: true, child: LocationCard(m)),
                        if (m.file != null) _Shell(mine: m.mine, bare: media, child: media ? _media(cs) : _file()),
                        if (m.body.isNotEmpty) _Shell(mine: m.mine, child: _text()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                          child: Text(time, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _media(ColorScheme cs) {
    final f = m.file!;
    final ratio = f.width != null && f.height != null ? (f.width! / f.height!).clamp(.6, 2.0) : 16 / 9;
    final video = f.kind == 'video';
    return SizedBox(
      width: ratio >= 1 ? 260 : 200,
      child: AspectRatio(
        aspectRatio: ratio.toDouble(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xFF2C2C2E)),
            if (f.thumb)
              Image.network(
                ChatService.thumbUrl(m),
                headers: ChatService.headers,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image_rounded, color: Colors.white54),
              )
            else if (!video)
              const Icon(Icons.image_rounded, size: 44, color: Colors.white54),
            if (video) ...[
              const Center(child: Icon(Icons.play_circle_fill_rounded, size: 54, color: Colors.white)),
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: Text(
                  '${f.name} · ${formatSize(f.size)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _file() =>
      _FileRow(icon: Icons.insert_drive_file_rounded, name: m.file!.name, detail: formatSize(m.file!.size));
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.icon, required this.name, required this.detail});

  final IconData icon;
  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 30, color: DefaultTextStyle.of(context).style.color),
      const SizedBox(width: 10),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(detail, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    ],
  );
}

class _OutgoingBubble extends StatelessWidget {
  const _OutgoingBubble(this.o, {super.key});

  final Outgoing o;

  @override
  Widget build(BuildContext context) {
    final chat = ChatService.instance;
    final failed = o.error != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (failed) ...[
            IconButton(tooltip: 'Bỏ', icon: const Icon(Icons.close_rounded), onPressed: () => chat.cancel(o)),
            IconButton(tooltip: 'Gửi lại', icon: const Icon(Icons.refresh_rounded), onPressed: () => chat.retry(o)),
          ] else if (o.path != null)
            IconButton(tooltip: 'Hủy gửi', icon: const Icon(Icons.close_rounded), onPressed: () => chat.cancel(o)),
          Flexible(
            child: Opacity(
              opacity: .75,
              child: _Shell(
                mine: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (o.path != null)
                      _FileRow(
                        icon: Icons.upload_file_rounded,
                        name: o.name,
                        detail: '${formatSize(o.sent)} / ${formatSize(o.size)}',
                      )
                    else
                      Text(o.body),
                    if (o.path != null && !failed) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: o.sent / max(1, o.size),
                        color: Colors.white,
                        backgroundColor: Colors.white30,
                      ),
                    ],
                    if (failed) Text('Chưa gửi được: ${o.error}', style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer(this.thread);

  final String thread;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    ChatService.instance.sendText(widget.thread, _text.text);
    _text.clear();
  }

  Future<List<SharedFile>> _media() async {
    if (Platform.isAndroid) return pickFiles(mimeTypes: const ['image/*', 'video/*']);
    Passcode.instance.pausing = true;
    try {
      final picked = await ImagePicker().pickMultipleMedia(requestFullMetadata: false);
      return [for (final f in picked) SharedFile(f.name, await f.length(), path: f.path)];
    } finally {
      Passcode.instance.pausing = false;
    }
  }

  bool _locating = false;

  Future<void> _sendLocation(int? minutes) async {
    if (_locating) return;
    _locating = true;
    toast('Đang lấy vị trí…');
    // Hộp hỏi quyền của hệ thống che app: không coi là rời app.
    Passcode.instance.pausing = true;
    try {
      await ChatService.instance.sendLocation(widget.thread, liveMinutes: minutes);
      toast(minutes == null ? 'Đã gửi vị trí' : 'Đang chia sẻ vị trí trong $minutes phút');
    } on ApiException catch (e) {
      toast(e.message);
    } catch (_) {
      toast('Không lấy được vị trí');
    } finally {
      Passcode.instance.pausing = false;
      _locating = false;
    }
  }

  Future<void> _attach() async {
    FocusScope.of(context).unfocus();
    final kind = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: const Text('Hình ảnh, video'),
                onTap: () => Navigator.pop(c, 'media'),
              ),
              ListTile(
                leading: const Icon(Icons.attach_file_rounded),
                title: const Text('Tệp'),
                subtitle: const Text('Tối đa 200 MB mỗi tệp'),
                onTap: () => Navigator.pop(c, 'file'),
              ),
              const Divider(indent: 56),
              ListTile(
                leading: const Icon(Icons.location_on_rounded),
                title: const Text('Vị trí hiện tại'),
                onTap: () => Navigator.pop(c, 'here'),
              ),
              for (final n in const [15, 60])
                ListTile(
                  leading: const Icon(Icons.share_location_rounded),
                  title: Text('Vị trí trực tiếp trong $n phút'),
                  onTap: () => Navigator.pop(c, 'live$n'),
                ),
            ],
          ),
        ),
      ),
    );
    if (kind == null) return;
    if (kind == 'here' || kind.startsWith('live')) return _sendLocation(int.tryParse(kind.substring(4)));
    try {
      final files = kind == 'media' ? await _media() : await pickFiles();
      final skipped = ChatService.instance.sendFiles(widget.thread, files);
      if (skipped.isNotEmpty) toast('Không gửi được (rỗng hoặc quá 200 MB): ${skipped.join(', ')}');
    } catch (_) {
      toast('Không mở được tệp đã chọn');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            tooltip: 'Gửi ảnh, video, tệp, vị trí',
            icon: Icon(Icons.add_circle_rounded, size: 30, color: cs.primary),
            onPressed: _attach,
          ),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Nhắn tin',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Gửi',
            icon: Icon(Icons.arrow_circle_up_rounded, size: 34, color: cs.primary),
            onPressed: _send,
          ),
        ],
      ),
    );
  }
}

/// TV: nút mở hộp nhập chữ, vì ô nhập đặt sẵn trên màn hình sẽ giữ phím mũi tên của remote.
class _TvComposer extends StatelessWidget {
  const _TvComposer(this.thread);

  final String thread;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton.tonalIcon(
        icon: const Icon(Icons.edit_rounded, size: 18),
        label: const Text('Nhắn tin'),
        onPressed: () async {
          // Đang nối điện thoại thì bàn phím TV bị tắt: bật tạm để gõ bằng remote.
          final phone = TvController.instance.phoneConnected;
          if (phone) await Native.suppressIme(false);
          final text = await promptDialog('Nhắn cả nhà');
          if (phone) await Native.suppressIme(TvController.instance.phoneConnected);
          if (text != null) ChatService.instance.sendText(thread, text);
        },
      ),
    ),
  );
}

/// Cột chat ở trang bắt đầu của TV / màn hình lớn.
class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.onOpenUrl, this.onSetup});

  final void Function(String url) onOpenUrl;

  /// Mở màn Gia đình (điện thoại / máy tính bảng).
  final VoidCallback? onSetup;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      clipBehavior: Clip.antiAlias,
      // Không dùng lớp kính mờ: khung lớn, GPU của nhiều TV box yếu.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        color: dark ? const Color(0x80101014) : const Color(0xA6FFFFFF),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? .14 : .8)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: Listenable.merge([ChatService.instance, Account.instance]),
          builder: (context, _) {
            final chat = ChatService.instance;
            final t = chat.thread(_picked ?? '') ?? chat.threads.firstOrNull;
            if (t == null) return _empty(cs);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (chat.threads.length == 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                    child: Text(
                      t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  )
                else
                  SizedBox(
                    height: 58,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                      children: [
                        for (final x in chat.threads)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              showCheckmark: false,
                              label: Text(x.unread > 0 && !Native.isTv ? '${x.name} (${x.unread})' : x.name),
                              selected: x.key == t.key,
                              onSelected: (_) => setState(() => _picked = x.key),
                            ),
                          ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                Expanded(
                  child: ChatView(t.key, key: ValueKey(t.key), onOpenUrl: widget.onOpenUrl),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _empty(ColorScheme cs) {
    final chat = ChatService.instance;
    final loggedIn = Account.instance.loggedIn;
    final waiting = loggedIn && !chat.loaded && chat.error == null;
    return Center(
      child: waiting
          ? const CircularProgressIndicator()
          : Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.forum_rounded, size: 48, color: cs.onSurfaceVariant),
                  const SizedBox(height: 12),
                  Text(
                    !loggedIn
                        ? 'Đăng nhập để nhắn tin với gia đình'
                        : !chat.loaded
                        ? chat.error!
                        : 'Tạo gia đình trong Cài đặt trên điện thoại để nhắn tin với nhau',
                    textAlign: TextAlign.center,
                  ),
                  if (loggedIn && chat.loaded && widget.onSetup != null) ...[
                    const SizedBox(height: 16),
                    FilledButton(onPressed: widget.onSetup, child: const Text('Mở Gia đình')),
                  ],
                ],
              ),
            ),
    );
  }
}
