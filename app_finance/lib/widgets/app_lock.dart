import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'ai_mascot.dart';
import 'common.dart';

/// Khóa ứng dụng bằng mã số: che toàn bộ app khi mở lại hoặc khi chạy nền quá thời gian đặt trong Cài đặt.
class AppLock extends StatefulWidget {
  const AppLock({super.key, required this.child});

  final Widget child;

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  DateTime? _backgroundAt;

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
    final s = context.read<AppState>();
    switch (state) {
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        _backgroundAt ??= DateTime.now();
        // "Ngay lập tức": khóa luôn để ảnh xem trước trong trình chuyển app cũng bị che.
        if (s.lockAfter == 0) s.lock();
      case AppLifecycleState.resumed:
        final at = _backgroundAt;
        _backgroundAt = null;
        if (at != null && DateTime.now().difference(at).inSeconds >= s.lockAfter) s.lock();
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = context.select<AppState, bool>((s) => s.locked && s.loggedIn);
    return Stack(
      children: [
        // Đang khóa: không cho chạm / đọc màn hình bên dưới.
        ExcludeSemantics(
          excluding: locked,
          child: IgnorePointer(ignoring: locked, child: widget.child),
        ),
        if (locked) const Positioned.fill(child: LockScreen()),
      ],
    );
  }
}

/// Màn hình khóa: nhập mã để mở; sai nhiều lần phải chờ; quên mã → đăng xuất.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  static const _freeTries = 5;
  DateTime? _waitUntil;
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  int get _waitLeft => _waitUntil == null ? 0 : _waitUntil!.difference(DateTime.now()).inSeconds + 1;

  Future<String?> _submit(String code) async {
    final s = context.read<AppState>();
    if (s.unlock(code)) return null;
    final failed = s.passcodeFailed + 1;
    await s.setPasscodeFailed(failed);
    if (failed >= _freeTries) {
      // Sai từ lần thứ 5: chờ 30 giây, mỗi lần sai thêm chờ lâu hơn.
      _waitUntil = DateTime.now().add(Duration(seconds: 30 * (failed - _freeTries + 1)));
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return t.cancel();
        if (_waitLeft <= 0) {
          t.cancel();
          _waitUntil = null;
        }
        setState(() {});
      });
      return 'Sai mã $failed lần';
    }
    return 'Sai mã, còn ${_freeTries - failed} lần thử';
  }

  Future<void> _forgot() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AppDialog(
        wide: false,
        icon: const Icon(Icons.lock_reset_rounded),
        title: const Text('Quên mã khóa?'),
        content: const Text(
          'Bạn sẽ được đăng xuất. Đăng nhập lại bằng email và mật khẩu, rồi đặt mã khóa mới trong mục Khác. '
          'Dữ liệu vẫn an toàn trên máy chủ.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Đăng xuất')),
        ],
      ),
    );
    if (ok == true && mounted) await context.read<AppState>().logout();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = context.select<AppState, String?>((s) => s.user?['name'] as String?);
    final wait = _waitLeft;
    return Material(
      color: cs.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: PasscodePad(
              header: const AiMascot(size: 72),
              title: name == null ? 'Nhập mã để mở khóa' : 'Chào $name 👋',
              subtitle: wait > 0 ? 'Thử lại sau $wait giây' : 'Nhập mã ${AppState.passcodeLength} số để mở khóa',
              enabled: wait <= 0,
              onSubmit: _submit,
              footer: TextButton(onPressed: _forgot, child: const Text('Quên mã?')),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bàn phím số + các chấm mã. [onSubmit] trả thông báo lỗi (sai) hoặc null (đúng).
class PasscodePad extends StatefulWidget {
  const PasscodePad({
    super.key,
    required this.title,
    required this.onSubmit,
    this.subtitle,
    this.header,
    this.footer,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final Widget? header;
  final Widget? footer;
  final bool enabled;
  final Future<String?> Function(String code) onSubmit;

  @override
  State<PasscodePad> createState() => _PasscodePadState();
}

class _PasscodePadState extends State<PasscodePad> with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  final _focus = FocusNode();
  String _code = '';
  String? _error;
  bool _checking = false;

  @override
  void dispose() {
    _shake.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(PasscodePad old) {
    super.didUpdateWidget(old);
    // Đổi bước (VD "Nhập mã mới" → "Nhập lại") → xóa ô.
    if (old.title != widget.title) {
      _code = '';
      _error = null;
    }
  }

  Future<void> _press(String d) async {
    if (!widget.enabled || _checking || _code.length >= AppState.passcodeLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _code += d;
      _error = null;
    });
    if (_code.length < AppState.passcodeLength) return;
    _checking = true;
    // Cho chấm cuối kịp hiện.
    await Future.delayed(const Duration(milliseconds: 120));
    final err = await widget.onSubmit(_code);
    _checking = false;
    if (!mounted) return;
    if (err != null) {
      HapticFeedback.heavyImpact();
      _shake.forward(from: 0);
      setState(() {
        _error = err;
        _code = '';
      });
    }
  }

  void _delete() {
    if (_code.isEmpty || _checking) return;
    HapticFeedback.selectionClick();
    setState(() => _code = _code.substring(0, _code.length - 1));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _delete();
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (ch != null && RegExp(r'^\d$').hasMatch(ch)) {
      _press(ch);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    Widget key(String d) => _Key(
      onTap: widget.enabled ? () => _press(d) : null,
      child: Text(d, style: tt.headlineSmall),
    );

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.header != null) ...[widget.header!, const SizedBox(height: 16)],
            Text(widget.title, style: tt.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              _error ?? widget.subtitle ?? '',
              style: TextStyle(color: _error != null ? cs.error : cs.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            AnimatedBuilder(
              animation: _shake,
              builder: (context, child) => Transform.translate(
                offset: Offset(math.sin(_shake.value * math.pi * 6) * 12 * (1 - _shake.value), 0),
                child: child,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < AppState.passcodeLength; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < _code.length ? (_error != null ? cs.error : cs.primary) : Colors.transparent,
                        border: Border.all(color: _error != null ? cs.error : cs.outline, width: 2),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [for (final d in row) key(d)]),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                const SizedBox(width: 72, height: 72),
                key('0'),
                _Key(onTap: _code.isEmpty ? null : _delete, filled: false, child: const Icon(Icons.backspace_outlined)),
              ],
            ),
            if (widget.footer != null) ...[const SizedBox(height: 12), widget.footer!],
          ],
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.child, this.onTap, this.filled = true});

  final Widget child;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: filled ? cs.surfaceContainerHigh : Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 72, height: 72, child: Center(child: child)),
        ),
      ),
    );
  }
}

/// Đặt mã mới: nhập 2 lần cho khớp (đổi mã → nhập mã cũ trước). Trả true nếu đã lưu.
class PasscodeSetupScreen extends StatefulWidget {
  const PasscodeSetupScreen({super.key, this.change = false});

  final bool change;

  @override
  State<PasscodeSetupScreen> createState() => _PasscodeSetupScreenState();
}

class _PasscodeSetupScreenState extends State<PasscodeSetupScreen> {
  late String _step = widget.change ? 'old' : 'new';
  String? _first;

  Future<String?> _submit(String code) async {
    final s = context.read<AppState>();
    switch (_step) {
      case 'old':
        if (!s.checkPasscode(code)) return 'Mã hiện tại không đúng';
        setState(() => _step = 'new');
      case 'new':
        if (RegExp(r'^(\d)\1+$').hasMatch(code) || '0123456789'.contains(code) || '9876543210'.contains(code)) {
          return 'Mã quá dễ đoán, hãy chọn mã khác';
        }
        _first = code;
        setState(() => _step = 'confirm');
      case 'confirm':
        if (code != _first) {
          setState(() {
            _step = 'new';
            _first = null;
          });
          return 'Hai lần nhập không khớp, hãy đặt lại';
        }
        await s.setPasscode(code);
        if (mounted) Navigator.pop(context, true);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.change ? 'Đổi mã khóa' : 'Đặt mã khóa')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: PasscodePad(
            header: const Icon(Icons.lock_rounded, size: 48),
            title: switch (_step) {
              'old' => 'Nhập mã hiện tại',
              'new' => 'Nhập mã mới',
              _ => 'Nhập lại mã mới',
            },
            subtitle: _step == 'new'
                ? 'Gồm ${AppState.passcodeLength} số, dễ nhớ với bạn nhưng khó đoán với người khác'
                : null,
            onSubmit: _submit,
          ),
        ),
      ),
    );
  }
}

/// Hỏi mã hiện tại (VD trước khi tắt khóa). Trả true nếu đúng.
Future<bool> verifyPasscode(BuildContext context) async {
  final ok = await Navigator.push<bool>(
    context,
    MaterialPageRoute(
      builder: (c) => Scaffold(
        appBar: AppBar(title: const Text('Xác nhận mã khóa')),
        body: Center(
          child: SingleChildScrollView(
            child: PasscodePad(
              header: const Icon(Icons.lock_rounded, size: 48),
              title: 'Nhập mã hiện tại',
              onSubmit: (code) async {
                if (!c.read<AppState>().checkPasscode(code)) return 'Mã không đúng';
                Navigator.pop(c, true);
                return null;
              },
            ),
          ),
        ),
      ),
    ),
  );
  return ok == true;
}

/// Cài đặt khóa ứng dụng: bật/tắt, đổi mã, thời gian tự khóa.
class AppLockSettingsScreen extends StatelessWidget {
  const AppLockSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final on = s.passcodeOn;
    return Scaffold(
      appBar: AppBar(title: const Text('Khóa ứng dụng')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Khi bật, mỗi lần mở app cần nhập mã ${AppState.passcodeLength} số — người khác cầm máy của bạn sẽ không xem được số liệu tài chính.',
            ),
          ),
          SwitchListTile(
            secondary: Icon(on ? Icons.lock_rounded : Icons.lock_open_rounded),
            title: const Text('Khóa bằng mã'),
            value: on,
            onChanged: (v) async {
              if (v) {
                final ok = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const PasscodeSetupScreen()),
                );
                if (ok == true && context.mounted) showOk(context, 'Đã bật khóa ứng dụng');
              } else if (await verifyPasscode(context)) {
                await s.clearPasscode();
                if (context.mounted) showOk(context, 'Đã tắt khóa ứng dụng');
              }
            },
          ),
          if (on) ...[
            ListTile(
              leading: const Icon(Icons.password_rounded),
              title: const Text('Đổi mã'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final ok = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => const PasscodeSetupScreen(change: true)),
                );
                if (ok == true && context.mounted) showOk(context, 'Đã đổi mã khóa');
              },
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('Tự khóa khi rời app', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            RadioGroup<int>(
              groupValue: s.lockAfter,
              onChanged: (v) => v == null ? null : s.setLockAfter(v),
              child: Column(
                children: [
                  for (final e in AppState.lockAfterOptions.entries)
                    RadioListTile<int>(value: e.key, title: Text(e.value)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
