import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../browser/bookmarks.dart';
import '../../browser/browsing_data.dart';
import '../../chat/chat_view.dart';
import '../../core/account.dart';
import '../../core/passcode.dart';
import '../../core/urls.dart';
import '../../core/files.dart';
import '../../remote/tv_controller.dart';
import '../../share/share_service.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';
import '../../widgets/home_backdrop.dart';
import '../../widgets/passcode.dart';
import 'tv_osd.dart';
import 'tv_pair_screen.dart';
import 'tv_received.dart';

/// Giao diện TV: khi xem web chỉ có trang web và con trỏ, không thanh công cụ.
class TvShell extends StatefulWidget {
  const TvShell({super.key});

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> with SingleTickerProviderStateMixin {
  final _tv = TvController.instance;
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _tv.active.addListener(_toggle);
  }

  @override
  void dispose() {
    _tv.active.removeListener(_toggle);
    _ticker.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_tv.active.value == _ticker.isActive) return;
    if (_tv.active.value) {
      _last = Duration.zero;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _tv.tick(dt.clamp(0, .05));
  }

  @override
  Widget build(BuildContext context) {
    _tv
      ..screen = MediaQuery.sizeOf(context)
      ..pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final content = ListenableBuilder(
      listenable: Listenable.merge([_tv, Account.instance]),
      builder: (context, _) {
        final tab = _tv.tab;
        // Link mở từ app khác vẫn xem được khi chưa đăng nhập.
        if (tab.home) {
          return Account.instance.needsLogin ? const TvPairScreen() : const _TvHome();
        }
        return Scaffold(
          backgroundColor: Colors.black,
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (tab.error == null)
                ExcludeFocus(
                  child: WebViewWidget.fromPlatformCreationParams(
                    key: ValueKey(_tv.media.direct),
                    params: AndroidWebViewWidgetCreationParams(
                      controller: tab.controller.platform,
                      displayWithHybridComposition: _tv.media.direct,
                    ),
                  ),
                )
              else
                _TvError(tab.url),
              // Đè lên trang web, không thay thế: gỡ WebView ra sẽ làm video dừng.
              if (tab.fullscreen != null) ColoredBox(color: Colors.black, child: tab.fullscreen),
              if (tab.loading && tab.fullscreen == null)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: LinearProgressIndicator(
                    value: tab.progress == 0 ? null : tab.progress / 100,
                    minHeight: 3,
                    backgroundColor: Colors.transparent,
                  ),
                ),
              // IgnorePointer: lệnh chạm đi xuyên qua con trỏ vào trang web.
              const Positioned.fill(child: IgnorePointer(child: _Cursor())),
              const Positioned(left: 64, right: 64, bottom: 40, child: IgnorePointer(child: TvOsd())),
            ],
          ),
        );
      },
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        content,
        const Positioned(right: 32, bottom: 24, child: IgnorePointer(child: _TvTransfer())),
      ],
    );
  }
}

/// Tiến độ nhận tệp ở góc màn hình TV.
class _TvTransfer extends StatelessWidget {
  const _TvTransfer();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ShareService.instance,
    builder: (context, _) {
      final t = ShareService.instance.transfers.where((t) => t.running).firstOrNull;
      if (t == null) return const SizedBox.shrink();
      return Material(
        type: MaterialType.transparency,
        child: Glass(
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đang nhận ${t.files.length == 1 ? t.files.first.name : '${t.files.length} tệp'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text('${formatSize(t.transferred)} / ${formatSize(t.total)}  ·  ${t.peer.name}', maxLines: 1),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: t.state == TransferState.active ? t.progress : null,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Cursor extends StatelessWidget {
  const _Cursor();

  @override
  Widget build(BuildContext context) {
    final tv = TvController.instance;
    return RepaintBoundary(
      child: ListenableBuilder(
        listenable: Listenable.merge([tv.cursor, tv.cursorVisible]),
        builder: (context, _) => AnimatedOpacity(
          opacity: tv.cursorVisible.value ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          child: CustomPaint(painter: _CursorPainter(tv.cursor.value)),
        ),
      ),
    );
  }
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.at);

  final Offset at;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Offset(at.dx * size.width, at.dy * size.height);
    final arrow = Path()
      ..moveTo(p.dx, p.dy)
      ..relativeLineTo(0, 23)
      ..relativeLineTo(6, -5.5)
      ..relativeLineTo(10, -1)
      ..close();
    canvas
      ..drawShadow(arrow, Colors.black, 4, true)
      ..drawPath(arrow, Paint()..color = Colors.white)
      ..drawPath(
        arrow,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFF1C1C1E),
      );
  }

  @override
  bool shouldRepaint(_CursorPainter old) => old.at != at;
}

class _TvError extends StatelessWidget {
  const _TvError(this.url);

  final String url;

  @override
  Widget build(BuildContext context) => Ambient(
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 64),
          const SizedBox(height: 16),
          Text('Không mở được ${hostOf(url)}', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          const Text('Bấm Back để quay lại, hoặc tải lại từ điện thoại.'),
        ],
      ),
    ),
  );
}

/// Trang bắt đầu trên TV: giờ, trang yêu thích, và hai nút nhỏ (khóa, tài khoản).
class _TvHome extends StatelessWidget {
  const _TvHome();

  @override
  Widget build(BuildContext context) {
    final tv = TvController.instance;
    final loggedIn = Account.instance.loggedIn;
    final hint = !loggedIn
        ? 'Đăng nhập để điều khiển bằng điện thoại'
        : tv.phoneConnected
        ? 'Điện thoại đang điều khiển'
        : tv.linkError ?? 'Mở KP Browser trên điện thoại → Điều khiển TV';
    return HomeBackdrop(
      builder: (context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Padding(
          padding: const EdgeInsets.fromLTRB(48, 32, 48, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const _Clock(),
                  const Spacer(),
                  _TvButton(icon: Icons.folder_rounded, label: 'Tệp đã nhận', onTap: () => openReceivedList(context)),
                  const SizedBox(width: 12),
                  _TvButton(
                    icon: Icons.lock_rounded,
                    label: Passcode.instance.enabled ? 'Khóa' : 'Đặt mã khóa',
                    onTap: () => Passcode.instance.enabled ? Passcode.instance.lock() : setupPasscode(context),
                  ),
                  const SizedBox(width: 12),
                  _TvButton(
                    icon: loggedIn ? Icons.logout_rounded : Icons.login_rounded,
                    label: loggedIn ? 'Đăng xuất' : 'Đăng nhập',
                    onTap: () async {
                      if (!loggedIn) return Account.instance.unskip();
                      if (await confirmDialog(
                        'Đăng xuất khỏi TV?',
                        'Tài khoản ${Account.instance.email ?? ''}. Lịch sử và cookie của các trang web trên TV cũng bị xóa.',
                        ok: 'Đăng xuất',
                      )) {
                        await clearBrowsingData();
                        await signOut();
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Mỗi cột một nhóm: mũi tên lên / xuống đi trong cột, trái / phải mới sang cột kia.
                    Expanded(
                      flex: 9,
                      child: FocusTraversalGroup(child: ChatPanel(onOpenUrl: (url) => tv.tab.load(url))),
                    ),
                    const SizedBox(width: 24),
                    Expanded(flex: 11, child: FocusTraversalGroup(child: const _TvLinks())),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    tv.phoneConnected ? Icons.phonelink_rounded : Icons.phone_android_rounded,
                    size: 18,
                    color: tv.phoneConnected ? const Color(0xFF30D158) : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cột phải: trang yêu thích và lịch sử truy cập.
class _TvLinks extends StatelessWidget {
  const _TvLinks();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Bookmarks.instance, History.instance]),
    builder: (context, _) {
      final title = Theme.of(context).textTheme.titleLarge;
      final recent = History.instance.items.take(15).toList();
      return ListView(
        // Chừa lề để ô đang chọn phóng to không bị cắt.
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          Text('Yêu thích', style: title),
          const SizedBox(height: 14),
          GridView.extent(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            clipBehavior: Clip.none,
            padding: EdgeInsets.zero,
            maxCrossAxisExtent: 128,
            mainAxisExtent: 112,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            children: [
              for (final (i, b) in Bookmarks.instance.shown.indexed)
                _TvTile(b, key: ValueKey(b.url), autofocus: i == 0),
            ],
          ),
          const SizedBox(height: 22),
          Text('Lịch sử truy cập', style: title),
          const SizedBox(height: 8),
          if (recent.isEmpty)
            Text('Chưa có trang nào', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          for (final h in recent)
            Material(
              key: ValueKey('h${h.url}'),
              type: MaterialType.transparency,
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                focusColor: Colors.white.withValues(alpha: .24),
                leading: SiteIcon(h.url, size: 34),
                title: Text(h.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(hostOf(h.url), maxLines: 1, overflow: TextOverflow.ellipsis),
                onFocusChange: (f) {
                  if (f) unawaited(_show(h.url));
                },
                onTap: () => TvController.instance.tab.load(h.url),
              ),
            ),
        ],
      );
    },
  );

  static Future<void> _show(String url) async {
    final c = FocusManager.instance.primaryFocus?.context;
    if (c != null && c.mounted) {
      await Scrollable.ensureVisible(c, alignment: .5, duration: const Duration(milliseconds: 200));
    }
  }
}

class _TvTile extends StatefulWidget {
  const _TvTile(this.link, {super.key, this.autofocus = false});

  final PageLink link;
  final bool autofocus;

  @override
  State<_TvTile> createState() => _TvTileState();
}

class _TvTileState extends State<_TvTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: _focused ? 1.08 : 1,
    duration: const Duration(milliseconds: 160),
    curve: Curves.easeOut,
    // Không dùng BackdropFilter cho từng ô: GPU của nhiều TV box yếu.
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: _focused ? .34 : .14),
            Colors.white.withValues(alpha: _focused ? .2 : .06),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: _focused ? .9 : .16),
          width: _focused ? 2 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(26),
          focusColor: Colors.transparent,
          onFocusChange: (f) {
            setState(() => _focused = f);
            if (f) {
              unawaited(Scrollable.ensureVisible(context, alignment: .5, duration: const Duration(milliseconds: 200)));
            }
          },
          onTap: () => TvController.instance.tab.load(widget.link.url),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SiteIcon(widget.link.url, size: 48),
                const SizedBox(height: 8),
                Text(
                  widget.link.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _TvButton extends StatelessWidget {
  const _TvButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Glass(
    borderRadius: BorderRadius.circular(24),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        focusColor: Colors.white.withValues(alpha: .3),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(children: [Icon(icon, size: 18), const SizedBox(width: 8), Text(label)]),
        ),
      ),
    ),
  );
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _timer = Timer.periodic(const Duration(seconds: 5), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    const days = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${two(now.hour)}:${two(now.minute)}',
          style: const TextStyle(fontSize: 54, height: 1, fontWeight: FontWeight.w700, letterSpacing: -2),
        ),
        const SizedBox(height: 6),
        Text(
          '${days[now.weekday - 1]}, ${now.day} tháng ${now.month}',
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
