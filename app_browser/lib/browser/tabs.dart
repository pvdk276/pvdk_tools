import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/store.dart';
import 'web_tab.dart';

/// Các tab trên điện thoại; nhớ lại sau khi đóng app.
class Tabs extends ChangeNotifier {
  Tabs._();

  static final instance = Tabs._();

  List<WebTab> tabs = [];
  int _index = 0;
  Timer? _save;

  WebTab get current => tabs[_index];

  void load() {
    final saved = jsonDecode(prefs.getString('tabs') ?? '[]') as List;
    for (final e in saved.cast<Map<String, dynamic>>()) {
      _add(WebTab(url: e['url'] as String?, title: e['title'] as String? ?? '', desktop: e['desktop'] == true));
    }
    if (tabs.isEmpty) _add(WebTab());
    _index = (prefs.getInt('tab_index') ?? 0).clamp(0, tabs.length - 1);
  }

  void _add(WebTab t) {
    tabs.add(t);
    t.addListener(_scheduleSave);
  }

  void open([String? url]) {
    // Đang ở trang bắt đầu trống thì dùng luôn tab đó.
    if (url != null && tabs.isNotEmpty && current.home) {
      unawaited(current.load(url));
      return;
    }
    _add(WebTab(url: url));
    _index = tabs.length - 1;
    _changed();
  }

  void select(WebTab t) {
    _index = tabs.indexOf(t);
    _changed();
  }

  void close(WebTab t) {
    final i = tabs.indexOf(t);
    if (i < 0) return;
    tabs.removeAt(i);
    if (tabs.isEmpty) _add(WebTab());
    if (i < _index || _index >= tabs.length) _index--;
    if (_index < 0) _index = 0;
    _changed();
    t.dispose();
  }

  void closeAll() {
    final old = tabs;
    tabs = [];
    _add(WebTab());
    _index = 0;
    _changed();
    for (final t in old) {
      t.dispose();
    }
  }

  void _changed() {
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    _save?.cancel();
    _save = Timer(const Duration(seconds: 1), () async {
      await prefs.setInt('tab_index', _index);
      await prefs.setString(
        'tabs',
        jsonEncode([
          for (final t in tabs) {'url': t.home ? null : t.url, 'title': t.title, 'desktop': t.desktop},
        ]),
      );
    });
  }
}
