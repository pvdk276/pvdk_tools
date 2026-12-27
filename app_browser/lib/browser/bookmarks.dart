import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/api.dart';
import '../core/native.dart';
import '../core/store.dart';
import '../core/urls.dart';

class PageLink {
  const PageLink(this.url, this.title, {this.folder = '', this.pending = false, this.at = 0});

  factory PageLink.fromJson(Map<String, dynamic> j) => PageLink(
    j['url'] as String,
    j['title'] as String? ?? '',
    folder: j['folder'] as String? ?? '',
    pending: j['pending'] == true,
    at: j['at'] as int? ?? 0,
  );

  final String url;
  final String title;

  /// Thư mục yêu thích (tên của space đã xóa); rỗng = nằm ngoài.
  final String folder;

  /// Chưa gửi được lên tài khoản.
  final bool pending;

  /// Thời điểm xem (mili giây), chỉ dùng cho lịch sử.
  final int at;

  String get label => title.isEmpty ? hostOf(url) : title;

  Map<String, Object?> toJson() => {
    'url': url,
    'title': title,
    if (folder.isNotEmpty) 'folder': folder,
    if (pending) 'pending': true,
    if (at > 0) 'at': at,
  };
}

List<PageLink> _read(String key) => [
  for (final e in jsonDecode(prefs.getString(key) ?? '[]') as List) PageLink.fromJson(e as Map<String, dynamic>),
];

/// Trang yêu thích: đồng bộ theo tài khoản (điện thoại và TV thấy như nhau). Điện thoại lưu một bản trên máy,
/// TV chỉ giữ trong RAM.
class Bookmarks extends ChangeNotifier {
  Bookmarks._(this._key, this._path, [this._space = '']);

  static final instance = Bookmarks._('bookmarks', 'browser/bookmarks');

  /// Yêu thích của chế độ riêng tư: danh sách tách hẳn, cũng đồng bộ theo tài khoản nhưng TV không tải.
  static final private = Bookmarks._('private_bookmarks', 'browser/private-bookmarks');

  static final _spaces = <String, Bookmarks>{};

  /// Yêu thích của một space; rỗng = space Chung ([instance]).
  static Bookmarks of(String space) => space.isEmpty
      ? instance
      : _spaces.putIfAbsent(space, () => Bookmarks._('bookmarks_$space', 'browser/bookmarks', space)..load());

  /// Space đã bị xóa.
  static Future<void> forget(String space) async {
    _spaces.remove(space)?._gone = true;
    await prefs.remove('bookmarks_$space');
    await prefs.remove('bookmarks_${space}_deleted');
  }

  /// Danh sách theo loại của tab đang xem.
  static Bookmarks forTab({required bool private, required String space}) => private ? Bookmarks.private : of(space);

  final String _space;
  bool _gone = false;
  Map<String, Object?> get _scope => _space.isEmpty ? const {} : {'space': _space};

  final String _key;
  final String _path;

  /// Gợi ý khi chưa có trang yêu thích nào.
  static const suggestions = [
    PageLink('https://www.google.com', 'Google'),
    PageLink('https://www.youtube.com', 'YouTube'),
    PageLink('https://vnexpress.net', 'VnExpress'),
    PageLink('https://tuoitre.vn', 'Tuổi Trẻ'),
    PageLink('https://vi.wikipedia.org', 'Wikipedia'),
    PageLink('https://www.facebook.com', 'Facebook'),
  ];

  List<PageLink> items = [];
  Set<String> _deleted = {};
  Future<void>? _syncing;

  List<PageLink> get shown => items.isEmpty && _space.isEmpty ? suggestions : items;

  void load() {
    if (Native.isTv) return;
    items = _read(_key);
    _deleted = (prefs.getStringList('${_key}_deleted') ?? const []).toSet();
  }

  /// Tên các thư mục, và các trang trong một thư mục (rỗng = ngoài mọi thư mục).
  List<String> get folders => {
    for (final b in items)
      if (b.folder.isNotEmpty) b.folder,
  }.toList();
  List<PageLink> inFolder(String folder) => shown.where((b) => b.folder == folder).toList();

  /// Space sắp bị xóa: đưa yêu thích của nó sang space Chung, trong thư mục [folder]. Máy chủ cũng tự chuyển phần đã đồng
  /// bộ, nên chỉ mục chưa gửi mới cần gửi lên.
  static Future<void> moveToGeneral(String space, String folder) async {
    final add = of(space).items.where((b) => !instance.has(b.url)).toList();
    if (add.isEmpty) return;
    instance.items = [
      ...instance.items,
      for (final b in add)
        PageLink(b.url, b.title, folder: folder, pending: instance._deleted.remove(b.url) || b.pending),
    ];
    await instance._save();
  }

  bool has(String url) => items.any((b) => b.url == url);

  /// Máy tính: yêu thích riêng tư có thể vừa được sửa ở cửa sổ khác.
  Future<void> _reload() async {
    if (!Native.isDesktop || this != private) return;
    await refreshShared();
    load();
  }

  Future<void> toggle(String url, String title) async {
    await _reload();
    if (has(url)) {
      items = items.where((b) => b.url != url).toList();
      _deleted.add(url);
    } else {
      items = [...items, PageLink(url, clip(title.trim().isEmpty ? hostOf(url) : title.trim(), 200), pending: true)];
      _deleted.remove(url);
    }
    await _save();
    unawaited(sync());
  }

  Future<void> sync() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    if (Api.instance.token == null) return;
    await _reload();
    try {
      for (final url in _deleted.toList()) {
        await Api.instance.delete(_path, {'url': url, ..._scope});
        _deleted.remove(url);
      }
      for (final b in items.where((b) => b.pending).toList()) {
        try {
          await Api.instance.post(_path, {
            'url': b.url,
            'title': b.title,
            if (b.folder.isNotEmpty) 'folder': b.folder,
            ..._scope,
          });
        } on ApiException catch (e) {
          // 422: máy chủ không nhận trang này (URL quá dài…), chỉ giữ trên máy; không chặn các trang khác.
          if (e.status != 422) rethrow;
          continue;
        }
        items = [for (final x in items) x.url == b.url ? PageLink(x.url, x.title, folder: x.folder) : x];
      }
      final res = await Api.instance.get(_space.isEmpty ? _path : '$_path?space=$_space');
      final remote = [for (final e in res['bookmarks'] as List) PageLink.fromJson(e as Map<String, dynamic>)]
          .where((b) => isWeb(b.url) && !_deleted.contains(b.url))
          .toList();
      final urls = {for (final b in remote) b.url};
      items = [...remote, ...items.where((b) => b.pending && !urls.contains(b.url))];
      await _save();
    } on ApiException {
      // Mất mạng: giữ bản trên máy, lần sau gửi tiếp.
    }
  }

  Future<void> clear() async {
    items = [];
    _deleted = {};
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    if (Native.isTv || _gone) return;
    await prefs.setString(_key, jsonEncode(items));
    await prefs.setStringList('${_key}_deleted', _deleted.toList());
  }
}

/// Lịch sử duyệt web. Điện thoại: chỉ lưu trên máy. TV: lưu ở backend_tools, trên máy chỉ giữ trong RAM.
class History extends ChangeNotifier {
  History._([this._key = 'history']);

  static final instance = History._();
  static final _spaces = <String, History>{};

  /// Lịch sử của một space; rỗng = space Chung ([instance]).
  static History of(String space) =>
      space.isEmpty ? instance : _spaces.putIfAbsent(space, () => History._('history_$space')..load());

  /// Space đã bị xóa.
  static Future<void> forgetSpace(String space) async {
    _spaces.remove(space)?._gone = true;
    await prefs.remove('history_$space');
  }

  final String _key;
  bool _gone = false;

  static const _max = 500;
  List<PageLink> items = [];

  void load() {
    if (!Native.isTv) items = _read(_key);
  }

  /// TV: lấy lịch sử của tài khoản.
  Future<void> sync() async {
    final token = Api.instance.token;
    if (!Native.isTv || token == null) return;
    try {
      final res = await Api.instance.get('browser/history');
      if (token != Api.instance.token) return;
      items = [for (final h in res['history'] as List) PageLink.fromJson(h as Map<String, dynamic>)];
      notifyListeners();
    } on ApiException catch (e) {
      debugPrint('History: $e');
    }
  }

  void add(String url, String title) {
    if (!isWeb(url)) return;
    items = [
      PageLink(url, clip(title, 200), at: DateTime.now().millisecondsSinceEpoch),
      ...items.where((h) => h.url != url).take(_max - 1),
    ];
    if (Native.isTv && Api.instance.token != null) {
      unawaited(
        Api.instance
            .post('browser/history', {'url': url, 'title': clip(title, 200)})
            .then((_) {}, onError: (Object e) => debugPrint('History: $e')),
      );
    }
    _save();
  }

  void remove(String url) {
    items = items.where((h) => h.url != url).toList();
    _save();
  }

  Future<void> clear() async {
    items = [];
    _save();
    if (!Native.isTv || Api.instance.token == null) return;
    try {
      await Api.instance.delete('browser/history').timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('History: $e');
    }
  }

  /// Đăng xuất TV: bỏ khỏi RAM, vẫn còn trong tài khoản.
  void forget() {
    items = [];
    notifyListeners();
  }

  void _save() {
    notifyListeners();
    if (Native.isTv || _gone) return;
    unawaited(prefs.setString(_key, jsonEncode(items)));
  }
}
