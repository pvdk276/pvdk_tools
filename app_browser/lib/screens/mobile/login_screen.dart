import 'package:flutter/material.dart';

import '../../core/account.dart';
import '../../core/api.dart';
import '../../core/config.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

/// Đăng nhập bằng tài khoản hệ thống. [first]: màn đầu tiên khi mở app, có thể bỏ qua.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.first = false});

  final bool first;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _server = TextEditingController(text: Api.instance.baseUrl);
  bool _register = false;
  bool _busy = false;
  bool _showServer = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _password, _server]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.instance.setBaseUrl(_server.text);
      if (_register) {
        await Account.instance.register(_name.text.trim(), _email.text.trim(), _password.text);
      } else {
        await Account.instance.login(_email.text.trim(), _password.text);
      }
      if (mounted && !widget.first) Navigator.pop(context, true);
    } catch (e) {
      toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    const gap = SizedBox(height: 12);
    return Ambient(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: widget.first ? null : AppBar(),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Form(
                  key: _form,
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.asset('assets/icon/app_icon.png', width: 92, height: 92),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(AppConfig.appName, textAlign: TextAlign.center, style: tt.headlineMedium),
                        const SizedBox(height: 4),
                        Text(
                          'Đăng nhập để điều khiển TV và đồng bộ trang yêu thích',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 28),
                        Glass(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_register) ...[
                                TextFormField(
                                  controller: _name,
                                  autofillHints: const [AutofillHints.name],
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(hintText: 'Họ tên'),
                                  validator: (v) => (v ?? '').trim().isEmpty ? 'Nhập họ tên' : null,
                                ),
                                gap,
                              ],
                              TextFormField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                textInputAction: TextInputAction.next,
                                autocorrect: false,
                                decoration: const InputDecoration(hintText: 'Email'),
                                validator: (v) => (v ?? '').contains('@') ? null : 'Email không hợp lệ',
                              ),
                              gap,
                              TextFormField(
                                controller: _password,
                                obscureText: true,
                                autofillHints: const [AutofillHints.password],
                                decoration: const InputDecoration(hintText: 'Mật khẩu'),
                                validator: (v) => (v ?? '').length < 8 ? 'Tối thiểu 8 ký tự' : null,
                                onFieldSubmitted: (_) => _submit(),
                              ),
                              if (_showServer) ...[
                                gap,
                                TextFormField(
                                  controller: _server,
                                  keyboardType: TextInputType.url,
                                  autocorrect: false,
                                  decoration: const InputDecoration(labelText: 'Địa chỉ máy chủ'),
                                ),
                              ],
                              const SizedBox(height: 18),
                              FilledButton(
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Text(_register ? 'Tạo tài khoản' : 'Đăng nhập'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () => setState(() => _register = !_register),
                          child: Text(_register ? 'Đã có tài khoản? Đăng nhập' : 'Chưa có tài khoản? Đăng ký'),
                        ),
                        if (widget.first)
                          TextButton(onPressed: Account.instance.skip, child: const Text('Dùng không cần đăng nhập')),
                        TextButton(
                          onPressed: () => setState(() => _showServer = !_showServer),
                          style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
                          child: const Text('Cấu hình máy chủ'),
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
}
