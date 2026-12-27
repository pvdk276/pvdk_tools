import 'dart:async';

import 'package:flutter/material.dart';

import '../../browser/bookmarks.dart';
import '../../browser/spaces.dart';
import '../../browser/tabs.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import 'wide_bar.dart';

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
  Widget build(BuildContext context) => _list(Spaces.instance.current);

  Widget _list(Space space) => ListenableBuilder(
    listenable: History.of(space.id),
    builder: (context, _) {
      final items = History.of(space.id).items;
      final cs = Theme.of(context).colorScheme;
      return PageScaffold(
        title: space.isGeneral ? 'Lịch sử' : 'Lịch sử · ${space.name}',
        actions: [
          if (items.isNotEmpty)
            TextButton(
              onPressed: () async {
                if (await confirmDialog(
                  'Xóa lịch sử?',
                  'Xóa toàn bộ lịch sử ${space.isGeneral ? '' : 'của space ${space.name} '}trên máy này.',
                  ok: 'Xóa',
                  danger: true,
                )) {
                  History.of(space.id).clear();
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
                          onPressed: () => History.of(space.id).remove(h.url),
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
  final _space = Spaces.instance.current;
  late final _store = Bookmarks.forTab(private: widget.private, space: _space.id);

  /// Đang ở space riêng: yêu thích của space Chung hiện thêm bên dưới.
  late final _shared = !widget.private && !_space.isGeneral;

  @override
  void initState() {
    super.initState();
    unawaited(_store.sync());
  }

  @override
  Widget build(BuildContext context) => PageScaffold(
    title: widget.private
        ? 'Yêu thích riêng tư'
        : _space.isGeneral
        ? 'Yêu thích'
        : 'Yêu thích · ${_space.name}',
    body: ListenableBuilder(
      listenable: Listenable.merge([_store, Bookmarks.instance]),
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
                    isBigScreen(context)
                        ? 'Chưa có trang nào. Khi đang xem một trang, bấm ngôi sao cạnh ô địa chỉ để thêm.'
                        : 'Chưa có trang nào. Khi đang xem một trang, mở menu ⋯ và chọn "Thêm yêu thích".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ..._rows(_store),
              if (_shared && Bookmarks.instance.items.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
                  child: Text('Space Chung', style: Theme.of(context).textTheme.titleMedium),
                ),
                ..._rows(Bookmarks.instance),
              ],
            ],
          ),
        );
      },
    ),
  );

  List<Widget> _rows(Bookmarks store) => [
    if (store.items.isNotEmpty)
      for (final b in store.inFolder('')) _row(store, b),
    for (final f in store.folders)
      ExpansionTile(
        key: PageStorageKey('$f ${store == Bookmarks.instance}'),
        leading: const SizedBox.square(dimension: 34, child: Icon(Icons.folder_rounded)),
        title: Text(f, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${store.inFolder(f).length} trang'),
        children: [for (final b in store.inFolder(f)) _row(store, b)],
      ),
  ];

  Widget _row(Bookmarks store, PageLink b) => ListTile(
    key: ValueKey((store, b.url)),
    leading: SiteIcon(b.url, size: 34),
    title: Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(hostOf(b.url), maxLines: 1, overflow: TextOverflow.ellipsis),
    trailing: IconButton(
      tooltip: 'Bỏ yêu thích',
      icon: const Icon(Icons.close_rounded, size: 18),
      onPressed: () async {
        final ok = await confirmDialog('Bỏ yêu thích?', b.label, ok: 'Bỏ', danger: true);
        if (ok && store.has(b.url)) await store.toggle(b.url, b.title);
      },
    ),
    onTap: () {
      Tabs.instance.open(url: b.url, private: widget.private);
      Navigator.pop(context);
    },
  );
}
