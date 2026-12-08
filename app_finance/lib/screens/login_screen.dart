import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late final TextEditingController _server;
  bool _register = false;
  bool _busy = false;
  bool _showServer = false;

  @override
  void initState() {
    super.initState();
    _server = TextEditingController(text: context.read<AppState>().api.baseUrl);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    setState(() => _busy = true);
    try {
      await s.setBaseUrl(_server.text);
      if (_register) {
        await s.register(_name.text.trim(), _email.text.trim(), _password.text);
      } else {
        await s.login(_email.text.trim(), _password.text);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      // Icon ứng dụng kiểu Apple: bo góc lớn, chuyển sắc, bóng màu mềm.
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          gradient: LinearGradient(
                            colors: [
                              Color.lerp(cs.primary, Colors.white, .15)!,
                              Color.lerp(cs.primary, const Color(0xFF0B1220), .45)!,
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: cs.primary.withValues(alpha: .35),
                              blurRadius: 30,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.account_balance_wallet_rounded, size: 50, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Family Finance',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _register ? 'Tạo tài khoản mới' : 'Quản lý tài chính gia đình',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16),
                    ),
                    const SizedBox(height: 32),
                    if (_register)
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(labelText: 'Họ tên', prefixIcon: Icon(Icons.person_rounded)),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                      ),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.alternate_email_rounded),
                      ),
                      validator: (v) => (v ?? '').contains('@') ? null : 'Email không hợp lệ',
                    ),
                    TextFormField(
                      controller: _password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Mật khẩu', prefixIcon: Icon(Icons.lock_rounded)),
                      validator: (v) => (v ?? '').length < 8 ? 'Tối thiểu 8 ký tự' : null,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    if (_showServer)
                      TextFormField(
                        controller: _server,
                        decoration: const InputDecoration(
                          labelText: 'Địa chỉ API',
                          prefixIcon: Icon(Icons.dns_rounded),
                        ),
                      ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      child: Padding(
                        padding: EdgeInsets.zero,
                        child: _busy
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : Text(_register ? 'Đăng ký' : 'Đăng nhập'),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _register = !_register),
                      child: Text(_register ? 'Đã có tài khoản? Đăng nhập' : 'Chưa có tài khoản? Đăng ký'),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => _showServer = !_showServer),
                      style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
                      icon: const Icon(Icons.dns_rounded, size: 16),
                      label: const Text('Cấu hình máy chủ'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
