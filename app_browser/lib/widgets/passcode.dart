import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../browser/browsing_data.dart';
import '../browser/private_mode.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import 'common.dart';
import 'glass.dart';

/// Che toàn bộ app khi đang khóa; tự khóa khi rời app quá thời gian đặt trong Cài đặt.
class AppLock extends StatefulWidget {
  const AppLock({super.key, required this.child});

  final Widget child;

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  DateTime? _left;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final p = Passcode.instance;
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _left ??= DateTime.now();
        // Khóa luôn để ảnh xem trước trong trình chuyển app cũng bị che.
        if (p.lockAfter == 0 && !p.pausing) p.lock();
        // Chế độ riêng tư luôn khóa ngay khi rời app, không theo thời gian chờ ở trên.
        if (!Native.isTv && !p.pausing) PrivateMode.instance.lock();
      case AppLifecycleState.resumed:
        final at = _left;
        _left = null;
        final limit = p.pausing ? math.max(p.lockAfter, 120) : p.lockAfter;
        if (at != null && DateTime.now().difference(at).inSeconds >= limit) {
          p.lock();
        }
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Passcode.instance,
    builder: (context, child) {
      final locked = Passcode.instance.locked;
      return Stack(
        children: [
          ExcludeSemantics(
            excluding: locked,
            child: ExcludeFocus(
              excluding: locked,
              child: IgnorePointer(ignoring: locked, child: child),
            ),
          ),
          if (locked) const Positioned.fill(child: _LockScreen()),
        ],
      );
    },
    child: widget.child,
  );
}

class _LockScreen extends StatefulWidget {
  const _LockScreen();

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  bool _forgot = false;

  @override
  Widget build(BuildContext context) {
    // Nằm trên Navigator nên không dùng showDialog; hỏi lại ngay trong màn khóa.
    return Ambient(
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: _forgot
                  ? ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.lock_reset_rounded, size: 56),
                          const SizedBox(height: 16),
                          Text('Quên mã khóa?', style: Theme.of(context).textTheme.titleLarge),
                          const SizedBox(height: 8),
                          const Text(
                            'Mã sẽ được gỡ, đồng thời máy này đăng xuất và xóa lịch sử, tab, cookie của các trang web, '
                            'mật khẩu đã lưu và các tệp riêng tư. '
                            'Trang yêu thích và mật khẩu đã đồng bộ vẫn còn trong tài khoản.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                          FilledButton(
                            autofocus: true,
                            onPressed: () => setState(() => _forgot = false),
                            child: const Text('Quay lại'),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                            onPressed: resetApp,
                            child: const Text('Đăng xuất và xóa dữ liệu'),
                          ),
                        ],
                      ),
                    )
                  : PasscodePad(
                      title: 'Nhập mã để mở khóa',
                      subtitle: Native.isTv ? 'Dùng remote hoặc nhập trên điện thoại đang điều khiển TV' : null,
                      onSubmit: Passcode.instance.unlock,
                      footer: TextButton(
                        onPressed: () => setState(() => _forgot = true),
                        child: const Text('Quên mã?'),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bàn phím số. [onSubmit] trả thông báo lỗi, hoặc null nếu đúng.
class PasscodePad extends StatefulWidget {
  const PasscodePad({super.key, required this.title, required this.onSubmit, this.subtitle, this.footer});

  final String title;
  final String? subtitle;
  final Widget? footer;
  final Future<String?> Function(String code) onSubmit;

  @override
  State<PasscodePad> createState() => _PasscodePadState();
}

class _PasscodePadState extends State<PasscodePad> with SingleTickerProviderStateMixin {
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  String _code = '';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  Future<void> _press(String d) async {
    if (_busy || _code.length >= Passcode.length) return;
    HapticFeedback.selectionClick();
    setState(() {
      _code += d;
      _error = null;
    });
    if (_code.length < Passcode.length) return;
    _busy = true;
    String? error;
    try {
      error = await widget.onSubmit(_code);
    } catch (e) {
      error = '$e';
    }
    _busy = false;
    if (!mounted) return;
    if (error != null) {
      HapticFeedback.heavyImpact();
      unawaited(_shake.forward(from: 0));
    }
    setState(() {
      _error = error;
      _code = '';
    });
  }

  void _delete() {
    if (_code.isEmpty || _busy) return;
    setState(() => _code = _code.substring(0, _code.length - 1));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _delete();
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (ch == null || !RegExp(r'^\d$').hasMatch(ch)) {
      return KeyEventResult.ignored;
    }
    _press(ch);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    // Màn hình TV thấp (540 dp): thu nhỏ phím.
    final size = MediaQuery.sizeOf(context).height < 640 ? 54.0 : 74.0;
    Widget digit(String d) => _PadKey(
      size: size,
      autofocus: Native.isTv && d == '5',
      onTap: () => _press(d),
      child: Text(d, style: tt.headlineSmall),
    );
    final header = [
      Text(widget.title, style: tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 6),
      Text(
        _error ?? widget.subtitle ?? '',
        style: TextStyle(color: _error != null ? cs.error : cs.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 18),
      AnimatedBuilder(
        animation: _shake,
        builder: (context, child) => Transform.translate(
          offset: Offset(math.sin(_shake.value * math.pi * 6) * 12 * (1 - _shake.value), 0),
          child: child,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < Passcode.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                margin: const EdgeInsets.symmetric(horizontal: 10),
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _code.length ? cs.primary : Colors.transparent,
                  border: Border.all(color: _error != null ? cs.error : cs.outline, width: 1.6),
                ),
              ),
          ],
        ),
      ),
    ];
    final footer = [
      if (widget.footer != null) ...[const SizedBox(height: 10), widget.footer!],
    ];
    final keys = [
      for (final row in const ['123', '456', '789'])
        Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row.characters) digit(d)]),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: size + 16),
          digit('0'),
          _PadKey(size: size, onTap: _delete, child: const Icon(Icons.backspace_outlined)),
        ],
      ),
    ];
    return Focus(
      autofocus: !Native.isTv,
      onKeyEvent: _onKey,
      // Điện thoại xoay ngang không đủ cao cho cả tiêu đề và 4 hàng phím: xếp cạnh nhau.
      child: MediaQuery.sizeOf(context).height < 480
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [...header, ...footer]),
                ),
                const SizedBox(width: 48),
                Column(mainAxisSize: MainAxisSize.min, children: keys),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [...header, const SizedBox(height: 22), ...keys, ...footer],
            ),
    );
  }
}

class _PadKey extends StatelessWidget {
  const _PadKey({required this.child, required this.onTap, required this.size, this.autofocus = false});

  final Widget child;
  final VoidCallback onTap;
  final double size;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    child: Glass(
      shape: BoxShape.circle,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          autofocus: autofocus,
          customBorder: const CircleBorder(),
          focusColor: Theme.of(context).colorScheme.primary.withValues(alpha: .55),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(child: child),
          ),
        ),
      ),
    ),
  );
}

/// Đặt mã mới: nhập hai lần cho khớp. [onDone] nhận mã đã xác nhận, trả lỗi hoặc null.
class NewPasscodePad extends StatefulWidget {
  const NewPasscodePad({super.key, required this.onDone});

  final Future<String?> Function(String code) onDone;

  @override
  State<NewPasscodePad> createState() => _NewPasscodePadState();
}

class _NewPasscodePadState extends State<NewPasscodePad> {
  String? _first;

  @override
  Widget build(BuildContext context) => PasscodePad(
    title: _first == null ? 'Đặt mã khóa mới' : 'Nhập lại mã mới',
    subtitle: _first == null ? 'Gồm ${Passcode.length} số' : null,
    onSubmit: (code) async {
      if (_first == null) {
        final weak = Passcode.weakness(code);
        if (weak == null) setState(() => _first = code);
        return weak;
      }
      if (code != _first) {
        setState(() => _first = null);
        return 'Hai lần nhập không khớp, hãy đặt lại';
      }
      return widget.onDone(code);
    },
  );
}

/// Mở trang chứa bàn phím mã; [pad] tự đóng trang bằng Navigator.pop(context, true) khi xong.
Future<bool> openPad(BuildContext context, String title, Widget Function(BuildContext) pad) async =>
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (c) => PageScaffold(
          title: title,
          body: Center(child: SingleChildScrollView(child: pad(c))),
        ),
      ),
    ) ==
    true;

/// Đặt mã khóa cho chính máy này.
Future<bool> setupPasscode(BuildContext context) => openPad(
  context,
  'Khóa ứng dụng',
  (c) => NewPasscodePad(
    onDone: (code) async {
      await Passcode.instance.set(code);
      if (c.mounted) Navigator.pop(c, true);
      return null;
    },
  ),
);

/// Hỏi mã hiện tại của máy này.
Future<bool> verifyPasscode(BuildContext context) => openPad(
  context,
  'Khóa ứng dụng',
  (c) => PasscodePad(
    title: 'Nhập mã hiện tại',
    onSubmit: (code) async {
      final error = await Passcode.instance.check(code);
      if (error == null && c.mounted) Navigator.pop(c, true);
      return error;
    },
  ),
);
