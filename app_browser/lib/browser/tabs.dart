import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/native.dart';
import '../core/store.dart';
import 'home_widget.dart';
import 'spaces.dart';
import 'web_tab.dart';

/// Các tab trên điện thoại và máy tính; tab thường được nhớ lại sau khi đóng app, tab riêng tư thì không.
class Tabs extends ChangeNotifier {
  Tabs._();

  static final instance = Tabs._();

  /// Tab của mọi space.
  List<WebTab> _all = [];
  WebTab? _current;

  /// Tab xem gần nhất của từng space.
  final _last = <String, WebTab>{};
  Timer? _save;

  /// Kho cookie / dữ liệu riêng cho lượt riêng tư đang mở; đóng hết tab riêng tư là bỏ.
  String? _profile;

  WebTab get current => _current!;

  /// Tab của space đang mở; tab riêng tư không thuộc space nào nên luôn hiện.
  List<WebTab> get tabs => _all.where((t) => t.private || t.space == Spaces.instance.current.id).toList();

  /// Điện thoại, máy tính bảng: tab mới mở trang ở bản máy tính. Riêng từng máy, không đồng bộ: iPad và điện thoại thường cần
  /// khác nhau.
  static bool get desktopSites => !Native.isDesktop && prefs.getBool('desktop_sites') == true;

  /// Đổi cả các tab đang mở.
  Future<void> setDesktopSites(bool on) async {
    await prefs.setBool('desktop_sites', on);
    await Future.wait([
      for (final t in _all)
        if (t.desktop != on) t.setDesktop(on),
    ]);
  }

  int countIn(String space) => _all.where((t) => !t.private && t.space == space).length;

  void load() {
    WebTab.onNewTab = (url, private) => open(url: url, private: private);
    if (Native.privateWindow) return open();
    final saved = (jsonDecode(prefs.getString('tabs') ?? '[]') as List).cast<Map<String, dynamic>>();
    for (final e in saved) {
      final space = e['space'] as String? ?? '';
      if (Spaces.instance.find(space) == null) continue;
      final t = WebTab(
        url: e['url'] as String?,
        title: e['title'] as String? ?? '',
        desktop: e['desktop'] == true,
        space: space,
      );
      _add(t);
      if (e['on'] == true) _last[space] = t;
    }
    // Bản cũ, chưa có space, nhớ tab đang xem theo số thứ tự.
    if (_last.isEmpty && _all.isNotEmpty) {
      _last[_all.first.space] = _all[(prefs.getInt('tab_index') ?? 0).clamp(0, _all.length - 1)];
    }
    showSpace();
    // App bị tắt khi còn tab riêng tư: dọn dữ liệu còn sót.
    if (prefs.getBool('private_used') == true) unawaited(_sweep());
  }

  static Future<void> _sweep() async {
    if (await Native.sweepPrivate()) await prefs.remove('private_used');
  }

  WebTab _add(WebTab t) {
    _all.add(t);
    t.addListener(_scheduleSave);
    return t;
  }

  void _show(WebTab t) {
    _current = t;
    if (!t.private) _last[t.space] = t;
    _changed();
  }

  /// Hiện tab xem gần nhất của space đang mở, chưa có thì mở trang bắt đầu.
  void showSpace() {
    final space = Spaces.instance.current.id;
    _show(
      _last[space] ??
          _all.where((t) => !t.private && t.space == space).lastOrNull ??
          _add(WebTab(space: space, desktop: desktopSites)),
    );
  }

  void open({String? url, bool private = false}) {
    private = private || Native.privateWindow;
    final now = _current;
    // Đang ở trang bắt đầu trống cùng loại thì dùng luôn tab đó.
    if (url != null && now != null && now.home && now.private == private) {
      unawaited(now.load(url));
      return;
    }
    if (private && _profile == null) {
      _profile = 'private-${DateTime.now().microsecondsSinceEpoch}';
      unawaited(prefs.setBool('private_used', true));
    }
    _show(
      _add(
        WebTab(
          url: url,
          desktop: desktopSites,
          profile: private ? _profile : null,
          space: private ? '' : Spaces.instance.current.id,
        ),
      ),
    );
  }

  void select(WebTab t) => _show(t);

  /// Về tab thường gần nhất, giữ nguyên các tab riêng tư.
  void leavePrivate() {
    if (Native.privateWindow) return unawaited(Native.closeWindow());
    showSpace();
  }

  void close(WebTab t) {
    final i = tabs.indexOf(t);
    if (i < 0) return;
    // Đóng tab cuối của cửa sổ riêng tư là đóng cửa sổ.
    if (Native.privateWindow && tabs.length == 1) return unawaited(Native.closeWindow());
    _drop([t]);
    if (_current == t) {
      // Ưu tiên tab liền kề cùng loại; không tự nhảy từ tab thường vào tab riêng tư.
      final left = tabs;
      final same = left.where((x) => x.private == t.private).toList();
      final pool = same.isNotEmpty ? same : left.where((x) => !x.private).toList();
      pool.isEmpty ? showSpace() : _show(pool.lastWhere((x) => left.indexOf(x) < i, orElse: () => pool.first));
    } else {
      _changed();
    }
    _dispose([t]);
  }

  void closePrivate() {
    final old = _all.where((t) => t.private).toList();
    if (old.isEmpty) return;
    if (current.private) leavePrivate();
    _drop(old);
    _changed();
    _dispose(old);
  }

  /// Đóng mọi tab đang thấy; tab của space khác giữ nguyên.
  void closeShown() => _closeAll(tabs);

  /// Đóng tab của mọi space và trang trong widget; gọi [HomeWidgets.release] sau khi xóa xong dữ liệu.
  void closeAll() {
    HomeWidgets.instance.closePanel(hold: true);
    _closeAll(_all.toList());
  }

  /// Các space này vừa bị bỏ.
  void closeSpaces(Set<String> ids) {
    HomeWidgets.instance.closePanel();
    _closeAll(_all.where((t) => !t.private && ids.contains(t.space)).toList());
  }

  void _closeAll(List<WebTab> old) {
    _drop(old);
    old.contains(_current) ? showSpace() : _changed();
    _dispose(old);
  }

  void _drop(List<WebTab> old) {
    _all = _all.where((t) => !old.contains(t)).toList();
    _last.removeWhere((_, t) => old.contains(t));
  }

  /// Gọi sau khi giao diện đã chuyển sang tab khác.
  void _dispose(List<WebTab> old) {
    for (final t in old) {
      t.dispose();
    }
    _endPrivate();
  }

  void _endPrivate() {
    final name = _profile;
    if (name == null || _all.any((t) => t.private)) return;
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
      await prefs.setString(
        'tabs',
        jsonEncode([
          for (final t in _all)
            if (!t.private)
              {
                'url': t.home ? null : t.url,
                'title': t.title,
                'desktop': t.desktop,
                if (t.space.isNotEmpty) 'space': t.space,
                if (_last[t.space] == t) 'on': true,
              },
        ]),
      );
    });
  }
}
