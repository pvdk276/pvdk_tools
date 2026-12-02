import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/common.dart';

class FamilySelectScreen extends StatelessWidget {
  const FamilySelectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chọn gia đình'),
        actions: [IconButton(onPressed: s.logout, icon: const Icon(Icons.logout), tooltip: 'Đăng xuất')],
      ),
      body: AsyncView(
        watchMonth: false,
        load: () => s.api.get('finance/families'),
        builder: (context, data, reload) {
          final list = List<Map<String, dynamic>>.from((data as List).map((e) => Map<String, dynamic>.from(e)));
          return ListView(
            children: [
              if (list.isEmpty)
                const EmptyState('Bạn chưa thuộc gia đình nào. Hãy tạo mới.', icon: Icons.family_restroom),
              for (final f in list)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.home)),
                  title: Text(f['name']),
                  subtitle: Text(
                    '${f['memberships_count']} thành viên · ${f['role'] == 'owner' ? 'Chủ hộ' : 'Thành viên'}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => s.selectFamily(f),
                ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Tạo gia đình'),
        onPressed: () async {
          final ctrl = TextEditingController();
          final name = await showDialog<String>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Tạo gia đình'),
              content: TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Tên gia đình'),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
                FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Tạo')),
              ],
            ),
          );
          if (name == null || name.isEmpty || !context.mounted) return;
          final f = await runAction(context, () => s.api.post('finance/families', {'name': name}));
          if (f != null) await s.selectFamily(Map<String, dynamic>.from(f));
        },
      ),
    );
  }
}
