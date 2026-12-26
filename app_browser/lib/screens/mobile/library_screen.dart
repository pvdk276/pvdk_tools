import 'dart:async';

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
                          Tabs.instance.open(url: h.url, private: Tabs.instance.current.private);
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

/// Các trang yêu thích đã lưu (đồng bộ theo tài khoản).
class BookmarksScreen extends StatefulWidget {
  const BookmarksScreen({super.key, this.private = false});

  /// Danh sách của chế độ riêng tư.
  final bool private;

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen> {
  late final _store = widget.private ? Bookmarks.private : Bookmarks.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_store.sync());
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: widget.private ? 'Yêu thích riêng tư' : 'Yêu thích',
    body: ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final items = _store.items;
        return RefreshIndicator(
          onRefresh: _store.sync,
          child: ListView(
            children: [
              if (items.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 80, 32, 0),
                  child: Text(
                    'Chưa có trang nào. Khi đang xem một trang, mở menu ⋯ và chọn "Thêm yêu thích".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              for (final b in items)
                ListTile(
                  key: ValueKey(b.url),
                  leading: SiteIcon(b.url, size: 34),
                  title: Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(hostOf(b.url), maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: 'Bỏ yêu thích',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () async {
                      final ok = await confirmDialog('Bỏ yêu thích?', b.label, ok: 'Bỏ', danger: true);
                      if (ok && _store.has(b.url)) await _store.toggle(b.url, b.title);
                    },
                  ),
                  onTap: () {
                    Tabs.instance.open(url: b.url, private: widget.private);
                    Navigator.pop(context);
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}
