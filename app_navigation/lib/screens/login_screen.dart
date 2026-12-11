import 'package:flutter/material.dart';

import '../core/auth.dart';

/// Đăng nhập / đăng ký để lưu yêu thích + ghi chú lên máy chủ. Có thể bỏ qua (dữ liệu chỉ lưu trên máy).
///
/// [canSkip] = true khi mở app lần đầu; mở từ menu thì chỉ cần đóng lại.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.canSkip = true});

  final bool canSkip;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_register) {
        await Auth.instance.register(_name.text.trim(), _email.text.trim(), _password.text);
      } else {
        await Auth.instance.login(_email.text.trim(), _password.text);
      }
      if (mounted && Navigator.canPop(context)) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: widget.canSkip ? null : AppBar(backgroundColor: cs.surfaceContainerLow),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        // Icon kiểu Apple: bo góc lớn, chuyển sắc, bóng màu mềm.
                        child: Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            gradient: LinearGradient(
                              colors: [Color.lerp(cs.primary, Colors.white, .15)!, Color.lerp(cs.primary, const Color(0xFF0B1220), .45)!],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: .35), blurRadius: 30, offset: const Offset(0, 12))],
                          ),
                          child: const Icon(Icons.navigation_rounded, size: 46, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text('Dẫn Đường', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
                      const SizedBox(height: 6),
                      Text(
                        _register
                            ? 'Tạo tài khoản để lưu yêu thích và ghi chú đoạn đường lên máy chủ'
                            : 'Đăng nhập để giữ yêu thích và ghi chú khi đổi máy',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 15),
                      ),
                      const SizedBox(height: 28),
                      if (_register)
                        TextFormField(
                          controller: _name,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.name],
                          decoration: const InputDecoration(labelText: 'Họ tên', prefixIcon: Icon(Icons.person_rounded)),
                          validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                        ),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.alternate_email_rounded)),
                        validator: (v) => (v ?? '').contains('@') ? null : 'Email không hợp lệ',
                      ),
                      TextFormField(
                        controller: _password,
                        obscureText: _hide,
                        autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Mật khẩu',
                          prefixIcon: const Icon(Icons.lock_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(_hide ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                            onPressed: () => setState(() => _hide = !_hide),
                          ),
                        ),
                        validator: (v) => (v ?? '').length < 8 ? 'Tối thiểu 8 ký tự' : null,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(_error!, style: TextStyle(color: cs.error)),
                        ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                        child: _busy
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(_register ? 'Đăng ký' : 'Đăng nhập'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => setState(() => _register = !_register),
                        child: Text(_register ? 'Đã có tài khoản? Đăng nhập' : 'Chưa có tài khoản? Đăng ký'),
                      ),
                      if (widget.canSkip) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _busy ? null : Auth.instance.skip,
                          style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
                          child: const Text('Dùng ngay, không đăng nhập (chỉ lưu trên máy)'),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        'Tài khoản dùng chung với Family Finance.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
