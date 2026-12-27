import 'package:flutter/material.dart';

import '../browser/passwords.dart';
import '../browser/spaces.dart';
import '../core/urls.dart';
import 'common.dart';

/// Ô nhập mật khẩu có nút hiện / ẩn.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Mật khẩu',
    this.helper,
    this.autofocus = false,
    this.validator,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? helper;
  final bool autofocus;
  final FormFieldValidator<String>? validator;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: _hidden,
    autofocus: widget.autofocus,
    enableSuggestions: false,
    autocorrect: false,
    validator: widget.validator,
    onFieldSubmitted: widget.onSubmitted == null ? null : (_) => widget.onSubmitted!(),
    decoration: InputDecoration(
      labelText: widget.label,
      helperText: widget.helper,
      helperMaxLines: 4,
      errorMaxLines: 3,
      suffixIcon: IconButton(
        tooltip: _hidden ? 'Hiện' : 'Ẩn',
        icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}

/// Hỏi lưu mật khẩu vừa đăng nhập. [old]: tài khoản này đã lưu với mật khẩu khác.
Future<void> askSavePassword({
  required String site,
  required String username,
  required String password,
  required String space,
  SavedPassword? old,
}) async {
  final context = navigatorKey.currentContext;
  if (context == null || dialogOpen.value) return;
  dialogOpen.value = true;
  final name = TextEditingController(text: username);
  final pass = TextEditingController(text: password);
  final String? action;
  try {
    action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(old == null ? 'Lưu mật khẩu?' : 'Cập nhật mật khẩu?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                space.isEmpty ? hostOf(site) : '${hostOf(site)}  ·  Space ${Spaces.instance.find(space)?.name ?? ''}',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Tên đăng nhập'),
              ),
              const SizedBox(height: 12),
              PasswordField(controller: pass),
            ],
          ),
        ),
        actions: [
          if (old == null)
            TextButton(onPressed: () => Navigator.pop(c, 'never'), child: const Text('Không hỏi trang này')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Để sau')),
          FilledButton(
            onPressed: () => pass.text.isEmpty ? null : Navigator.pop(c, 'save'),
            child: Text(old == null ? 'Lưu' : 'Cập nhật'),
          ),
        ],
      ),
    );
  } finally {
    dialogOpen.value = false;
  }
  if (action == 'never') return Passwords.instance.never(site, space);
  if (action == 'save') await savePassword(site, name.text, pass.text, space: space);
}

/// Lưu và báo kết quả. Trả false nếu không lưu được.
Future<bool> savePassword(
  String site,
  String username,
  String password, {
  required String space,
  SavedPassword? replaces,
}) async {
  final name = username.trim();
  if (name.length > Passwords.maxUsername || password.length > Passwords.maxPassword) {
    toast('Tên đăng nhập hoặc mật khẩu quá dài');
    return false;
  }
  try {
    await Passwords.instance.put(site, name, password, space: space, replaces: replaces);
    toast('Đã lưu mật khẩu');
    return true;
  } catch (e) {
    debugPrint('Passwords: ${e.runtimeType}');
    toast('Không lưu được: máy không cho dùng kho khóa bảo mật');
    return false;
  }
}
