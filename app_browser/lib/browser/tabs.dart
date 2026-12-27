import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/native.dart';
import '../core/store.dart';
import 'web_tab.dart';

/// Các tab trên điện thoại; tab thường được nhớ lại sau khi đóng app, tab riêng tư thì không.
class Tabs extends ChangeNotifier {
  Tabs._();

  static final instance = Tabs._();

  List<WebTab> tabs = [];
  int _index = 0;
  Timer? _save;

  /// Kho cookie / dữ liệu riêng cho lượt riêng tư đang mở; đóng hết tab riêng tư là bỏ.
  String? _profile;

  WebTab get current => tabs[_index];

  void load() {
    WebTab.onNewTab = (url, private) => open(url: url, private: private);
    if (Native.privateWindow) return open();
    final saved = jsonDecode(prefs.getString('tabs') ?? '[]') as List;
    for (final e in saved.cast<Map<String, dynamic>>()) {
      _add(WebTab(url: e['url'] as String?, title: e['title'] as String? ?? '', desktop: e['desktop'] == true));
    }
    if (tabs.isEmpty) _add(WebTab());
    _index = (prefs.getInt('tab_index') ?? 0).clamp(0, tabs.length - 1);
    // App bị tắt khi còn tab riêng tư: dọn dữ liệu còn sót.
    if (prefs.getBool('private_used') == true) unawaited(_sweep());
  }

  static Future<void> _sweep() async {
    if (await Native.sweepPrivate()) await prefs.remove('private_used');
  }

  void _add(WebTab t) {
    tabs.add(t);
    t.addListener(_scheduleSave);
  }

  void open({String? url, bool private = false}) {
    private = private || Native.privateWindow;
    // Đang ở trang bắt đầu trống cùng loại thì dùng luôn tab đó.
    if (url != null && tabs.isNotEmpty && current.home && current.private == private) {
      unawaited(current.load(url));
      return;
    }
    if (private && _profile == null) {
      _profile = 'private-${DateTime.now().microsecondsSinceEpoch}';
      unawaited(prefs.setBool('private_used', true));
    }
    _add(WebTab(url: url, profile: private ? _profile : null));
    _index = tabs.length - 1;
    _changed();
  }

  void select(WebTab t) {
    _index = tabs.indexOf(t);
    _changed();
  }

  /// Về tab thường gần nhất, giữ nguyên các tab riêng tư.
  void leavePrivate() {
    if (Native.privateWindow) return unawaited(Native.closeWindow());
    final i = tabs.lastIndexWhere((t) => !t.private);
    if (i < 0) return open();
    _index = i;
    _changed();
  }

  void close(WebTab t) {
    final i = tabs.indexOf(t);
    if (i < 0) return;
    // Đóng tab cuối của cửa sổ riêng tư là đóng cửa sổ.
    if (Native.privateWindow && tabs.length == 1) return unawaited(Native.closeWindow());
    var next = current;
    tabs.removeAt(i);
    if (next == t) {
      // Ưu tiên tab liền kề cùng loại; không tự nhảy từ tab thường vào tab riêng tư.
      final same = tabs.where((x) => x.private == t.private).toList();
      final pool = same.isNotEmpty ? same : tabs.where((x) => !x.private).toList();
      if (pool.isEmpty) {
        _add(WebTab());
        next = tabs.last;
      } else {
        next = pool.lastWhere((x) => tabs.indexOf(x) < i, orElse: () => pool.first);
      }
    }
    _index = tabs.indexOf(next);
    _changed();
    t.dispose();
    _endPrivate();
  }

  void closePrivate() {
    final old = tabs.where((t) => t.private).toList();
    if (old.isEmpty) return;
    if (current.private) leavePrivate();
    final next = current;
    tabs.removeWhere((t) => t.private);
    _index = tabs.indexOf(next);
    _changed();
    for (final t in old) {
      t.dispose();
    }
    _endPrivate();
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
    _endPrivate();
  }

  void _endPrivate() {
    final name = _profile;
    if (name == null || tabs.any((t) => t.private)) return;
    _profile = null;
    // Chờ trang vừa đóng dừng hẳn, tránh ghi lại sau khi xóa. Lượt sau dùng kho khác nên không ảnh hưởng.
    Timer(const Duration(seconds: 1), () => unawaited(Native.endPrivate(name)));
  }

  void _changed() {
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    if (Native.privateWindow) return;
    _save?.cancel();
    _save = Timer(const Duration(seconds: 1), () async {
      final normal = tabs.where((t) => !t.private).toList();
      if (!current.private) await prefs.setInt('tab_index', normal.indexOf(current));
      await prefs.setString(
        'tabs',
        jsonEncode([
          for (final t in normal) {'url': t.home ? null : t.url, 'title': t.title, 'desktop': t.desktop},
        ]),
      );
    });
  }
}
