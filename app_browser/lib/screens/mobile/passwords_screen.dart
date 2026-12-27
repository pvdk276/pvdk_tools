import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../browser/passwords.dart';
import '../../browser/private_mode.dart';
import '../../browser/spaces.dart';
import '../../browser/web_tab.dart';
import '../../core/account.dart';
import '../../core/api.dart';
import '../../core/passcode.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import '../../widgets/passcode.dart';
import '../../widgets/password_dialogs.dart';

/// Mở danh sách mật khẩu; đã đặt mã khóa app thì phải nhập mã trước.
Future<void> openPasswords(BuildContext context) async {
  if (Passcode.instance.enabled && !await verifyPasscode(context)) return;
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PasswordsScreen()));
}

/// Nút "Mật khẩu" trong menu: chọn tài khoản để điền vào trang đang xem, hoặc mở danh sách.
Future<void> pickPassword(BuildContext context, WebTab tab) async {
  final store = Passwords.instance;
  final found = tab.home
      ? const <SavedPassword>[]
      : [
          ...store.forPage(tab.url, tab.space),
          // Mật khẩu của space Chung không tự điền ở đây nhưng chọn được.
          if (tab.space.isNotEmpty) ...store.forPage(tab.url, ''),
        ];
  if (found.isEmpty) {
    if (tab.private) return toast('Chưa lưu mật khẩu nào cho trang này');
    return openPasswords(context);
  }
  final picked = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    routeSettings: tab.private ? const RouteSettings(name: PrivateMode.route) : null,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Điền vào ${hostOf(tab.url)}', style: Theme.of(c).textTheme.titleMedium),
          ),
          for (final p in found)
            ListTile(
              leading: const Icon(Icons.key_rounded),
              title: Text(p.username.isEmpty ? '(không có tên đăng nhập)' : p.username),
              subtitle: Text(
                ['••••••••', if (p.space != tab.space) 'Space Chung', if (p.folder.isNotEmpty) p.folder].join('  ·  '),
              ),
              onTap: () => Navigator.pop(c, p),
            ),
          if (!tab.private)
            ListTile(
              leading: const Icon(Icons.list_rounded),
              title: const Text('Quản lý mật khẩu'),
              onTap: () => Navigator.pop(c, true),
            ),
        ],
      ),
    ),
  );
  if (picked is SavedPassword) return tab.passwords.fill(picked);
  if (picked == true && context.mounted) await openPasswords(context);
}

class PasswordsScreen extends StatefulWidget {
  const PasswordsScreen({super.key});

  @override
  State<PasswordsScreen> createState() => _PasswordsScreenState();
}

class _PasswordsScreenState extends State<PasswordsScreen> {
  final _store = Passwords.instance;

  /// Chỉ xem và sửa mật khẩu của space đang mở.
  final _space = Spaces.instance.current;
  String _query = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_store.sync());
  }

  /// Chạy một việc cần mạng, báo lỗi nếu có.
  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      toast(done);
    } on ApiException catch (e) {
      toast(e.message);
    } catch (e) {
      debugPrint('Passwords: ${e.runtimeType}');
      toast('Không thực hiện được, thử lại sau');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enable() async {
    final bool exists;
    setState(() => _busy = true);
    try {
      exists = await _store.checkRemote();
    } on ApiException catch (e) {
      return toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    final pass = await _askPassphrase(context, create: !exists);
    if (pass == null) return;
    if (pass.isEmpty) return _forget();
    await _run(() => _store.startSync(pass), 'Đã bật đồng bộ mật khẩu');
  }

  Future<void> _forget() async {
    final ok = await confirmDialog(
      'Đặt lại đồng bộ?',
      'Không thể mở mật khẩu trên tài khoản nếu thiếu mật khẩu đồng bộ. Đặt lại sẽ xóa chúng khỏi tài khoản; '
          'mật khẩu đang lưu trên các máy vẫn còn.\n\n'
          'Nếu còn máy khác đang đồng bộ, hãy dùng máy đó để đổi mật khẩu đồng bộ thay vì đặt lại.',
      ok: 'Đặt lại',
      danger: true,
    );
    if (ok) await _run(_store.deleteRemote, 'Đã đặt lại, hãy bật đồng bộ với mật khẩu mới');
  }

  Future<void> _change() async {
    final pass = await _askPassphrase(context, create: true);
    if (pass != null) await _run(() => _store.changePassphrase(pass), 'Đã đổi mật khẩu đồng bộ');
  }

  Future<void> _deleteRemote() async {
    final ok = await confirmDialog(
      'Xóa khỏi tài khoản?',
      'Mọi máy sẽ ngừng đồng bộ mật khẩu. Mật khẩu đang lưu trên từng máy vẫn còn.',
      ok: 'Xóa',
      danger: true,
    );
    if (ok) await _run(_store.deleteRemote, 'Đã xóa mật khẩu khỏi tài khoản');
  }

  Widget _syncTile() {
    final cs = Theme.of(context).colorScheme;
    final error = _store.syncError;
    if (!Account.instance.loggedIn) {
      return const ListTile(
        leading: Icon(Icons.sync_disabled_rounded),
        title: Text('Chưa đồng bộ'),
        subtitle: Text('Đăng nhập trong Cài đặt để dùng chung mật khẩu giữa các máy'),
      );
    }
    if (!_store.syncing) {
      return ListTile(
        leading: const Icon(Icons.sync_rounded),
        title: const Text('Bật đồng bộ'),
        subtitle: Text(
          error ??
              (_store.remoteExists == true
                  ? 'Tài khoản đã có mật khẩu từ máy khác, nhập mật khẩu đồng bộ để dùng'
                  : 'Dùng chung mật khẩu giữa các máy của bạn'),
          style: error == null ? null : TextStyle(color: cs.error),
        ),
        trailing: _busy
            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
            : const Icon(Icons.chevron_right_rounded),
        onTap: _busy ? null : _enable,
      );
    }
    return ListTile(
      leading: const Icon(Icons.cloud_done_rounded),
      title: const Text('Đang đồng bộ'),
      subtitle: Text(
        error ?? (_store.unsent ? 'Còn thay đổi chưa gửi' : 'Mã hóa đầu cuối, máy chủ không đọc được'),
        style: error == null ? null : TextStyle(color: cs.error),
      ),
      trailing: PopupMenuButton<Future<void> Function()>(
        enabled: !_busy,
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(value: _store.sync, child: const Text('Đồng bộ ngay')),
          PopupMenuItem(value: _change, child: const Text('Đổi mật khẩu đồng bộ')),
          PopupMenuItem(
            value: () => _run(_store.stopSync, 'Đã ngừng đồng bộ trên máy này'),
            child: const Text('Ngừng trên máy này'),
          ),
          PopupMenuItem(value: _deleteRemote, child: const Text('Xóa khỏi tài khoản')),
        ],
      ),
    );
  }

  Widget _row(SavedPassword p) => ListTile(
    key: ValueKey('${p.site} ${p.username}'),
    leading: SiteIcon(p.site, size: 34),
    title: Text(hostOf(p.site), maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: p.username.isEmpty ? null : Text(p.username, maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => _edit(context, p),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_store, Account.instance]),
    builder: (context, _) {
      final cs = Theme.of(context).colorScheme;
      final q = _query.toLowerCase();
      final own = _store.items.where((p) => p.space == _space.id).toList();
      final items = own.where((p) => p.site.contains(q) || p.username.toLowerCase().contains(q)).toList()
        ..sort((a, b) {
          final c = hostOf(a.site).compareTo(hostOf(b.site));
          return c != 0 ? c : a.username.compareTo(b.username);
        });
      return PageScaffold(
        title: _space.isGeneral ? 'Mật khẩu' : 'Mật khẩu · ${_space.name}',
        actions: [
          if (!_store.broken)
            IconButton(
              tooltip: 'Thêm mật khẩu',
              icon: const Icon(Icons.add_rounded),
              onPressed: () => _edit(context, null),
            ),
        ],
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_store.broken)
              Section(
                footer: 'Thường do kho khóa của máy bị đặt lại. Nếu đã đồng bộ, hãy bật lại đồng bộ để lấy về.',
                children: [
                  ListTile(
                    leading: Icon(Icons.warning_rounded, color: cs.error),
                    title: const Text('Không đọc được mật khẩu trên máy này'),
                    trailing: TextButton(
                      onPressed: () async {
                        if (await confirmDialog(
                          'Xóa mật khẩu trên máy này?',
                          'Mật khẩu chưa đồng bộ sẽ mất hẳn.',
                          ok: 'Xóa',
                          danger: true,
                        )) {
                          await _store.wipe();
                          unawaited(_store.sync());
                        }
                      },
                      child: const Text('Xóa'),
                    ),
                  ),
                ],
              ),
            Section(title: 'Đồng bộ', children: [_syncTile()]),
            Section(
              title: 'Tùy chọn',
              footer: Passcode.instance.enabled
                  ? null
                  : 'Nên bật "Khóa bằng mã" trong Cài đặt: khi đó phải nhập mã mới xem được danh sách này.',
              children: [
                SwitchListTile(
                  title: const Text('Tự động điền'),
                  value: _store.autofill,
                  onChanged: _store.setAutofill,
                ),
                SwitchListTile(
                  title: const Text('Hỏi lưu khi đăng nhập'),
                  value: _store.offerSave,
                  onChanged: _store.setOfferSave,
                ),
              ],
            ),
            if (own.length > 5)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: const InputDecoration(
                    hintText: 'Tìm trang hoặc tên đăng nhập',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
              ),
            if (items.isNotEmpty)
              Section(
                title: 'Đã lưu (${items.length})',
                children: [
                  for (final p in items)
                    if (p.folder.isEmpty) _row(p),
                  for (final f in {for (final p in items) p.folder}.where((f) => f.isNotEmpty).toList()..sort())
                    ExpansionTile(
                      // Đang tìm thì mở sẵn để thấy kết quả bên trong.
                      key: ValueKey((f, q.isNotEmpty)),
                      initiallyExpanded: q.isNotEmpty,
                      leading: const SizedBox.square(dimension: 34, child: Icon(Icons.folder_rounded)),
                      title: Text(f, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${items.where((p) => p.folder == f).length} mật khẩu'),
                      children: [
                        for (final p in items)
                          if (p.folder == f) _row(p),
                      ],
                    ),
                ],
              )
            else if (!_store.broken)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _query.isEmpty
                      ? 'Chưa có mật khẩu nào. App sẽ hỏi lưu sau khi bạn đăng nhập một trang web.'
                      : 'Không tìm thấy',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ),
          ],
        ),
      );
    },
  );
}

void _edit(BuildContext context, SavedPassword? p) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _EditScreen(p)));

class _EditScreen extends StatefulWidget {
  const _EditScreen(this.item);

  final SavedPassword? item;

  @override
  State<_EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<_EditScreen> {
  final _form = GlobalKey<FormState>();
  late final _site = TextEditingController(text: widget.item?.site);
  late final _name = TextEditingController(text: widget.item?.username);
  late final _pass = TextEditingController(text: widget.item?.password);

  @override
  void dispose() {
    for (final c in [_site, _name, _pass]) {
      c.dispose();
    }
    super.dispose();
  }

  static String? _toSite(String input) {
    final s = input.trim();
    if (s.isEmpty || s.contains(' ')) return null;
    return Passwords.siteOf(s.contains('://') ? s : 'https://$s');
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (await savePassword(
          _toSite(_site.text)!,
          _name.text,
          _pass.text,
          space: widget.item?.space ?? Spaces.instance.current.id,
          replaces: widget.item,
        ) &&
        mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    toast(done);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return PageScaffold(
      title: item == null ? 'Thêm mật khẩu' : hostOf(item.site),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _site,
              autocorrect: false,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Trang web', hintText: 'vidu.com'),
              validator: (v) => _toSite(v ?? '') == null ? 'Nhập địa chỉ trang web' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Tên đăng nhập'),
            ),
            const SizedBox(height: 12),
            PasswordField(
              controller: _pass,
              validator: (v) => (v ?? '').isEmpty ? 'Nhập mật khẩu' : null,
              onSubmitted: _save,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _save, child: const Text('Lưu')),
            if (item != null) ...[
              const SizedBox(height: 24),
              Section(
                children: [
                  ListTile(
                    leading: const Icon(Icons.person_rounded),
                    title: const Text('Chép tên đăng nhập'),
                    onTap: () => _copy(item.username, 'Đã chép tên đăng nhập'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.copy_rounded),
                    title: const Text('Chép mật khẩu'),
                    onTap: () => _copy(item.password, 'Đã chép mật khẩu'),
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_rounded, color: Theme.of(context).colorScheme.error),
                    title: const Text('Xóa'),
                    onTap: () async {
                      final ok = await confirmDialog(
                        'Xóa mật khẩu?',
                        '${hostOf(item.site)}\n${item.username}',
                        ok: 'Xóa',
                        danger: true,
                      );
                      if (!ok) return;
                      await Passwords.instance.remove(item);
                      if (context.mounted) Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Hỏi mật khẩu đồng bộ. Trả null nếu hủy, chuỗi rỗng nếu chọn "Quên mật khẩu".
Future<String?> _askPassphrase(BuildContext context, {required bool create}) => showDialog<String>(
  context: context,
  builder: (_) => _PassphraseDialog(create: create),
);

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.create});

  final bool create;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _second = TextEditingController();

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _done() {
    if (_form.currentState!.validate()) Navigator.pop(context, _first.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.create ? 'Đặt mật khẩu đồng bộ' : 'Nhập mật khẩu đồng bộ'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.create
                  ? 'Dùng để mở mật khẩu của bạn trên máy khác, mỗi máy nhập một lần. Hãy chọn mật khẩu khác mật khẩu '
                        'đăng nhập và ghi nhớ: máy chủ không biết nên không lấy lại giúp được.'
                  : 'Mật khẩu bạn đã đặt khi bật đồng bộ ở máy đầu tiên.',
            ),
            const SizedBox(height: 16),
            PasswordField(
              controller: _first,
              label: 'Mật khẩu đồng bộ',
              autofocus: true,
              onSubmitted: widget.create ? null : _done,
              validator: (v) => widget.create && (v ?? '').length < Passwords.minPassphrase
                  ? 'Ít nhất ${Passwords.minPassphrase} ký tự'
                  : (v ?? '').isEmpty
                  ? 'Nhập mật khẩu đồng bộ'
                  : null,
            ),
            if (widget.create) ...[
              const SizedBox(height: 12),
              PasswordField(
                controller: _second,
                label: 'Nhập lại',
                onSubmitted: _done,
                validator: (v) => v != _first.text ? 'Hai lần nhập không khớp' : null,
              ),
            ] else
              TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Quên mật khẩu đồng bộ?')),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
      FilledButton(onPressed: _done, child: Text(widget.create ? 'Đặt' : 'Mở')),
    ],
  );
}
