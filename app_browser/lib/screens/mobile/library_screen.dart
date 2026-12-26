import 'package:flutter/material.dart';

import '../../browser/bookmarks.dart';
import '../../browser/tabs.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';

/// Lịch sử duyệt web trên máy này.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  static String _day(int at) {
    final d = DateTime.fromMillisecondsSinceEpoch(at);
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    return switch (days) {
      0 => 'Hôm nay',
      1 => 'Hôm qua',
      _ => '${d.day}/${d.month}/${d.year}',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: History.instance,
    builder: (context, _) {
      final items = History.instance.items;
      final cs = Theme.of(context).colorScheme;
      return PageScaffold(
        title: 'Lịch sử',
        actions: [
          if (items.isNotEmpty)
            TextButton(
              onPressed: () async {
                if (await confirmDialog('Xóa lịch sử?', 'Xóa toàn bộ lịch sử trên máy này.', ok: 'Xóa', danger: true)) {
                  History.instance.clear();
                }
              },
              child: const Text('Xóa'),
            ),
        ],
        body: items.isEmpty
            ? Center(
                child: Text('Chưa có trang nào', style: TextStyle(color: cs.onSurfaceVariant)),
              )
            : ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final h = items[i];
                  final day = _day(h.at);
                  return Column(
                    key: ValueKey(h.url),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (i == 0 || _day(items[i - 1].at) != day)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                          child: Text(day, style: Theme.of(context).textTheme.titleMedium),
                        ),
                      ListTile(
                        leading: SiteIcon(h.url, size: 34),
                        title: Text(h.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(hostOf(h.url), maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          tooltip: 'Xóa khỏi lịch sử',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => History.instance.remove(h.url),
                        ),
                        onTap: () {
                          Tabs.instance.open(h.url);
                          Navigator.pop(context);
                        },
                      ),
                    ],
                  );
                },
              ),
      );
    },
  );
}
