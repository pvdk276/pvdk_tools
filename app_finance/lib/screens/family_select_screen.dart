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
        actions: [IconButton(onPressed: s.logout, icon: const Icon(Icons.logout_rounded), tooltip: 'Đăng xuất')],
      ),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get('finance/families'),
          builder: (context, data, reload) {
            final list = List<Map<String, dynamic>>.from((data as List).map((e) => Map<String, dynamic>.from(e)));
            final cs = Theme.of(context).colorScheme;
            // Danh sách kiểu iOS: các gia đình nằm chung một thẻ, ngăn cách bằng đường mảnh.
            return ListView(
              padding: const EdgeInsets.only(bottom: 120),
              children: [
                if (list.isEmpty)
                  const EmptyState('Bạn chưa thuộc gia đình nào. Hãy tạo mới.', icon: Icons.family_restroom),
                if (list.isNotEmpty)
                  SectionCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < list.length; i++) ...[
                          if (i > 0) const Divider(indent: 72),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            // Màu icon hộ = màu giao diện đã chọn cho hộ đó.
                            leading: IconBubble(
                              Icons.home_rounded,
                              size: 44,
                              filled: true,
                              color: switch (list[i]['appearance']?['theme_color']) {
                                final num c => Color(c.toInt()),
                                _ => cs.primary,
                              },
                            ),
                            title: Text(list[i]['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Row(
                              children: [
                                IconText(Icons.group_rounded, '${list[i]['memberships_count']} thành viên'),
                                const SizedBox(width: 12),
                                if (list[i]['role'] == 'owner') const IconText(Icons.verified_user_rounded, 'Chủ hộ'),
                              ],
                            ),
                            trailing: Icon(Icons.chevron_right_rounded, color: cs.outline),
                            onTap: () => s.selectFamily(list[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add_rounded),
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
          if (f != null) await s.selectFamily(Map<String, dynamic>.from(f), requirePasscode: false);
        },
      ),
    );
  }
}
