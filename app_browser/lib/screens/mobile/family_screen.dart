import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/family.dart';
import '../../remote/remote_client.dart';
import '../../widgets/common.dart';

/// Gia đình: thêm / xóa người được điều khiển các TV đã chia sẻ.
class FamilyScreen extends StatefulWidget {
  const FamilyScreen({super.key});

  @override
  State<FamilyScreen> createState() => _FamilyScreenState();
}

class _FamilyScreenState extends State<FamilyScreen> {
  List<Family>? _families;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run(Family.all));
  }

  Future<bool> _run(Future<List<Family>> Function() action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final next = await action();
      if (mounted) {
        setState(() {
          _families = next;
          _error = null;
        });
      }
      return true;
    } catch (e) {
      if (_families != null) toast('$e');
      if (mounted) setState(() => _error = '$e');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final name = (await promptDialog('Tên gia đình'))?.trim();
    if (name == null || name.isEmpty) return;
    await _run(() => Family.create(name));
  }

  Future<void> _add(Family f) async {
    final email = (await promptDialog('Email người cần thêm'))?.trim();
    if (email == null || email.isEmpty) return;
    if (await _run(() => f.add(email))) toast('Đã thêm vào ${f.name}');
  }

  Future<void> _remove(Family f, FamilyMember m) async {
    final self = m.id == f.me;
    if (!await confirmDialog(
      self ? 'Rời ${f.name}?' : 'Xóa ${m.name}?',
      self
          ? 'Bạn sẽ không điều khiển được TV của gia đình và không mở được gia đình này trong Family Finance.'
          : 'Người này sẽ không điều khiển được TV của gia đình và không mở được gia đình này trong Family Finance.',
      ok: self ? 'Rời' : 'Xóa',
      danger: true,
    )) {
      return;
    }
    // TV đang nối đổi khóa ngay; TV khác tự đổi trong vòng 5 phút.
    if (await _run(() => f.remove(m))) RemoteClient.instance.send('settings');
  }

  @override
  Widget build(BuildContext context) {
    final families = _families;
    return PageScaffold(
      title: 'Gia đình',
      body: RefreshIndicator(
        onRefresh: () => _run(Family.all),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (families == null)
              Padding(
                padding: const EdgeInsets.all(40),
                child: Center(
                  child: _error == null
                      ? const CircularProgressIndicator()
                      : Text(_error!, textAlign: TextAlign.center),
                ),
              )
            else ...[
              for (final f in families)
                Section(
                  title: f.name,
                  children: [
                    for (final m in f.members)
                      ListTile(
                        leading: const Icon(Icons.person_rounded),
                        title: Text(m.id == f.me ? '${m.name} (bạn)' : m.name),
                        subtitle: Text('${m.roleName} · ${m.email}'),
                        trailing: m.role == 'owner' || !(f.canManage || m.id == f.me)
                            ? null
                            : IconButton(
                                tooltip: m.id == f.me ? 'Rời gia đình' : 'Xóa khỏi gia đình',
                                icon: Icon(m.id == f.me ? Icons.logout_rounded : Icons.person_remove_rounded),
                                onPressed: _busy ? null : () => _remove(f, m),
                              ),
                      ),
                    if (f.canManage)
                      ListTile(
                        leading: const Icon(Icons.person_add_rounded),
                        title: const Text('Thêm thành viên'),
                        enabled: !_busy,
                        onTap: () => _add(f),
                      ),
                  ],
                ),
              Section(
                footer:
                    'Gia đình dùng chung với Family Finance. Người thêm từ đây chỉ thấy dữ liệu tài chính của chính họ. '
                    'Để cả nhà điều khiển được TV, mở TV của tôi và chọn chia sẻ cho gia đình.',
                children: [
                  ListTile(
                    leading: const Icon(Icons.group_add_rounded),
                    title: const Text('Tạo gia đình'),
                    enabled: !_busy,
                    onTap: _create,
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
