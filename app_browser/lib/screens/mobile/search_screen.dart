import 'package:flutter/material.dart';

import '../../browser/bookmarks.dart';
import '../../browser/private_mode.dart';
import '../../browser/spaces.dart';
import '../../core/urls.dart';
import '../../widgets/common.dart';
import '../../widgets/glass.dart';

/// Trang gợi ý khi gõ địa chỉ; [query] trống thì lấy các trang vừa xem.
List<PageLink> suggestPages(String query, {required bool private, required int limit}) {
  final q = query.trim().toLowerCase();
  final space = private ? '' : Spaces.instance.current.id;
  final history = History.of(space).items;
  if (q.isEmpty) return history.take(limit).toList();
  final seen = <String>{};
  return [
        if (private) ...Bookmarks.private.items,
        if (space.isNotEmpty) ...Bookmarks.of(space).items,
        ...Bookmarks.instance.items,
        ...history,
      ]
      .where((p) => (p.url.toLowerCase().contains(q) || p.title.toLowerCase().contains(q)) && seen.add(p.url))
      .take(limit)
      .toList();
}

/// Ô địa chỉ / tìm kiếm toàn màn hình (điện thoại; màn hình lớn dùng address_bar.dart). Trả về URL cần mở, null nếu hủy.
Future<String?> openSearch(BuildContext context, {String initial = '', bool forTv = false, bool private = false}) =>
    Navigator.push<String>(
      context,
      PageRouteBuilder(
        settings: private ? const RouteSettings(name: PrivateMode.route) : null,
        transitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => _SearchScreen(initial: initial, forTv: forTv, private: private),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );

class _SearchScreen extends StatefulWidget {
  const _SearchScreen({required this.initial, required this.forTv, required this.private});

  final String initial;
  final bool forTv;
  final bool private;

  @override
  State<_SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<_SearchScreen> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _go(String v) {
    if (v.trim().isNotEmpty) Navigator.pop(context, toUrl(v));
  }

  List<PageLink> get _matches =>
      suggestPages(_text.text == widget.initial ? '' : _text.text, private: widget.private, limit: 20);

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Ambient(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  reverse: true,
                  padding: const EdgeInsets.all(8),
                  children: [
                    for (final p in matches)
                      ListTile(
                        leading: SiteIcon(p.url, size: 34),
                        title: Text(p.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(p.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => Navigator.pop(context, p.url),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Glass(
                        borderRadius: BorderRadius.circular(26),
                        child: TextField(
                          controller: _text,
                          autofocus: true,
                          autocorrect: false,
                          keyboardType: TextInputType.webSearch,
                          textInputAction: TextInputAction.go,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: _go,
                          decoration: InputDecoration(
                            filled: false,
                            hintText: widget.forTv ? 'Mở trên TV: tìm hoặc nhập địa chỉ' : 'Tìm hoặc nhập địa chỉ web',
                            prefixIcon: Icon(widget.forTv ? Icons.tv_rounded : Icons.search_rounded),
                            suffixIcon: _text.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Xóa',
                                    icon: const Icon(Icons.cancel_rounded),
                                    onPressed: () => setState(_text.clear),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
