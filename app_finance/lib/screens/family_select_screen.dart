import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';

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
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get('finance/families'),
          builder: (context, data, reload) {
            final list = List<Map<String, dynamic>>.from((data as List).map((e) => Map<String, dynamic>.from(e)));
            return ListView(
              children: [
                if (list.isEmpty)
                  const EmptyState('Bạn chưa thuộc gia đình nào. Hãy tạo mới.', icon: Icons.family_restroom),
                for (final f in list)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                    child: Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(12),
                        leading: const IconBubble(Icons.home_rounded, size: 48),
                        title: Text(f['name'], style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Row(
                          children: [
                            IconText(Icons.group_rounded, '${f['memberships_count']}'),
                            const SizedBox(width: 12),
                            if (f['role'] == 'owner') const IconText(Icons.verified_user_rounded, 'Chủ hộ'),
                          ],
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => s.selectFamily(f),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Tạo gia đình'),
        onPressed: () async {
          final ctrl = TextEditingController();
          final name = await showDialog<String>(
            context: context,
            builder: (c) => AppDialog(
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
