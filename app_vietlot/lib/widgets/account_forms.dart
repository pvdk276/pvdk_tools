import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/lunar.dart';
import '../state/account_state.dart';
import 'common.dart';

InputDecoration _field(String label, IconData icon) => InputDecoration(
  labelText: label,
  prefixIcon: Icon(icon),
  filled: true,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
);

void _showError(BuildContext context, Object e) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text('$e')));

/// Đăng nhập / đăng ký bằng tài khoản dùng chung của các tool (backend_tools /auth).
class LoginCard extends StatefulWidget {
  const LoginCard({super.key});

  @override
  State<LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<LoginCard> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late final TextEditingController _server = TextEditingController(text: AppScope.read(context).account.api.baseUrl);
  bool _register = false;
  bool _busy = false;
  bool _showServer = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final acc = AppScope.read(context).account;
    setState(() => _busy = true);
    try {
      await acc.setBaseUrl(_server.text);
      if (_register) {
        await acc.register(_name.text.trim(), _email.text.trim(), _password.text);
      } else {
        await acc.login(_email.text.trim(), _password.text);
      }
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _register ? 'Tạo tài khoản' : 'Đăng nhập',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Để xem bói theo ngày sinh và để AI lập lịch mua vé. Dùng chung tài khoản với các app khác.',
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            if (_register) ...[
              TextFormField(
                controller: _name,
                decoration: _field('Họ tên', Icons.person_rounded),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
              ),
              const SizedBox(height: 10),
            ],
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: _field('Email', Icons.alternate_email_rounded),
              validator: (v) => (v ?? '').contains('@') ? null : 'Email không hợp lệ',
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: _field('Mật khẩu', Icons.lock_rounded),
              validator: (v) => (v ?? '').length < 8 ? 'Tối thiểu 8 ký tự' : null,
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_showServer) ...[
              const SizedBox(height: 10),
              TextFormField(controller: _server, decoration: _field('Địa chỉ API', Icons.dns_rounded)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(_register ? 'Đăng ký' : 'Đăng nhập'),
            ),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => setState(() => _register = !_register),
                    child: Text(_register ? 'Đã có tài khoản' : 'Tạo tài khoản'),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
                  onPressed: () => setState(() => _showServer = !_showServer),
                  icon: const Icon(Icons.dns_rounded, size: 16),
                  label: const Text('Máy chủ'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Nhập ngày sinh, giờ sinh (không bắt buộc), giới tính.
class ProfileForm extends StatefulWidget {
  const ProfileForm({super.key, this.initial, this.onSaved});
  final FortuneProfile? initial;
  final VoidCallback? onSaved;

  @override
  State<ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<ProfileForm> {
  DateTime? birth;
  TimeOfDay? time;
  String gender = 'male';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    if (p != null) {
      birth = p.birthDate;
      gender = p.gender;
      final t = p.birthTime;
      if (t != null && t.length >= 5) {
        time = TimeOfDay(hour: int.parse(t.substring(0, 2)), minute: int.parse(t.substring(3, 5)));
      }
    }
  }

  Future<void> _save() async {
    if (birth == null) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).account.saveProfile(
        birthDate: birth!,
        birthTime: time == null ? null : '${two(time!.hour)}:${two(time!.minute)}',
        gender: gender,
      );
      widget.onSaved?.call();
    } catch (e) {
      if (mounted) _showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final b = birth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cake_rounded),
          title: Text(b == null ? 'Chọn ngày sinh (dương lịch)' : fmtDate(b)),
          subtitle: b == null
              ? null
              : Text(
                  'Tuổi ${yearCanChi(b.year)} · mệnh ${napAm(b.year)} · âm lịch ${toLunar(b).short}/${toLunar(b).year}',
                ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: b ?? DateTime(1990, 1, 1),
              firstDate: DateTime(1920),
              lastDate: DateTime.now(),
              initialEntryMode: DatePickerEntryMode.input,
            );
            if (d != null) setState(() => birth = d);
          },
        ),
        if (b != null && toLunar(b).year != b.year)
          Padding(
            padding: const EdgeInsets.only(left: 56, bottom: 4),
            child: Text(
              'Sinh trước Tết âm lịch: tuổi âm là ${yearCanChi(toLunar(b).year)}.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.access_time_rounded),
          title: Text(time == null ? 'Giờ sinh (không bắt buộc)' : '${two(time!.hour)}:${two(time!.minute)}'),
          subtitle: time == null ? null : Text('Giờ ${hourChi(time!.hour)}'),
          trailing: time == null
              ? const Icon(Icons.chevron_right_rounded)
              : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => time = null)),
          onTap: () async {
            final t = await showTimePicker(context: context, initialTime: time ?? const TimeOfDay(hour: 12, minute: 0));
            if (t != null) setState(() => time = t);
          },
        ),
        const SizedBox(height: 6),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'male', label: Text('Nam'), icon: Icon(Icons.male_rounded)),
            ButtonSegment(value: 'female', label: Text('Nữ'), icon: Icon(Icons.female_rounded)),
            ButtonSegment(value: 'other', label: Text('Khác')),
          ],
          selected: {gender},
          onSelectionChanged: (v) => setState(() => gender = v.first),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: b == null || _busy ? null : _save,
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Lưu hồ sơ'),
        ),
      ],
    );
  }
}

/// Bảng sửa hồ sơ.
void showProfileSheet(BuildContext context, FortuneProfile? initial) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Hồ sơ tử vi', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 8),
            ProfileForm(initial: initial, onSaved: () => Navigator.pop(ctx)),
          ],
        ),
      ),
    ),
  );
}
