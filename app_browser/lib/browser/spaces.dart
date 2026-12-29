import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/home_background.dart';
import '../core/native.dart';
import '../core/settings.dart';
import '../core/store.dart';
import 'bookmarks.dart';
import 'passwords.dart';
import 'space_store.dart';
import 'tabs.dart';

class Space {
  const Space(this.id, this.name, this.icon, this.color, {this.widget = '', this.pending = false});

  factory Space.fromJson(Map<String, dynamic> j) => Space(
    j['id'] as String,
    j['name'] as String,
    j['icon'] as String? ?? '',
    j['color'] as int? ?? 0,
    widget: j['widget'] as String? ?? '',
    pending: j['pending'] == true,
  );

  /// Có sẵn, không sửa hay xóa được. Yêu thích và mật khẩu ở đây dùng được từ mọi space.
  /// Màu là màu mặc định của app, đổi trong Cài đặt.
  static Space get general => Space('', 'Chung', 'public', Spaces.instance.color ?? defaultColor);

  static const defaultColor = 0x0A7AFF;

  static const icons = {
    'work': Icons.work_rounded,
    'home': Icons.home_rounded,
    'person': Icons.person_rounded,
    'school': Icons.school_rounded,
    'code': Icons.code_rounded,
    'shopping': Icons.shopping_bag_rounded,
    'money': Icons.account_balance_wallet_rounded,
    'game': Icons.sports_esports_rounded,
    'movie': Icons.movie_rounded,
    'music': Icons.music_note_rounded,
    'travel': Icons.flight_rounded,
    'health': Icons.favorite_rounded,
    'book': Icons.menu_book_rounded,
    'camera': Icons.photo_camera_rounded,
    'star': Icons.star_rounded,
    'rocket': Icons.rocket_launch_rounded,
  };

  static const colors = [
    0xFF453A,
    0xFF9F0A,
    0xD9A400,
    0x30B45A,
    0x12A5B8,
    0x5E6AD2,
    0x8E5CF7,
    0xFF375F,
    0x8D6E63,
    0x607D8B,
  ];

  /// Rỗng = space Chung.
  final String id;
  final String name;
  final String icon;
  final int color;

  /// Widget ở trang bắt đầu, xem HomeWidget; rỗng = theo space Chung.
  final String widget;

  /// Chưa gửi được lên tài khoản.
  final bool pending;

  bool get isGeneral => id.isEmpty;
  IconData get iconData => isGeneral ? Icons.public_rounded : icons[icon] ?? Icons.folder_rounded;
  Color get tint => Color(0xFF000000 | color);

  Space copy({String? name, String? icon, int? color, String? widget, required bool pending}) => Space(
    id,
    name ?? this.name,
    icon ?? this.icon,
    color ?? this.color,
    widget: widget ?? this.widget,
    pending: pending,
  );

  Map<String, Object?> toApi() => {'name': name, 'icon': icon, 'color': color, 'widget': widget};
  Map<String, Object?> toJson() => {'id': id, ...toApi(), if (pending) 'pending': true};
}

/// Các space: mỗi space có tab, lịch sử, yêu thích, mật khẩu, cookie và ảnh nền riêng.
///
/// Danh sách space, ảnh nền và yêu thích đồng bộ theo tài khoản, mật khẩu theo kho mã hóa ([Passwords]); tab, lịch sử và cookie chỉ
/// nằm trên máy. TV và cửa sổ riêng tư chỉ có space Chung.
class Spaces extends ChangeNotifier {
  Spaces._();

  static final instance = Spaces._();

  /// Không tính space Chung; máy chủ cũng chặn ở mức này.
  static const max = 10;
  static const maxName = 40;

  static bool get enabled => !Native.isTv && !Native.privateWindow && !Platform.isLinux;

  List<Space> items = [];
  Set<String> _deleted = {};
  String _current = '';
  String? syncError;
  Future<void>? _syncing;
  bool _dirty = false;

  /// Màu mặc định người dùng chọn cho space Chung; null = màu gốc của app.
  int? get color => prefs.getInt('app_color');

  /// Số lần người dùng tự đổi màu, để bỏ kết quả đồng bộ đã cũ.
  int colorEdits = 0;

  Future<void> setColor(int? v) async {
    colorEdits++;
    if (Account.instance.loggedIn) await Settings.instance.save({'color': v});
    colorEdits++;
    await applyColor(v);
  }

  /// Bản trên tài khoản.
  Future<void> applyColor(int? v) async {
    if (v == color) return;
    v == null ? await prefs.remove('app_color') : await prefs.setInt('app_color', v);
    notifyListeners();
  }

  List<Space> get all => [Space.general, ...items];
  Space get current => find(_current) ?? Space.general;
  Space? find(String id) => id.isEmpty ? Space.general : items.where((s) => s.id == id).firstOrNull;

  /// Gọi trước [Tabs.load].
  void load() {
    if (!enabled) return;
    items = [
      for (final e in jsonDecode(prefs.getString('spaces') ?? '[]') as List) Space.fromJson(e as Map<String, dynamic>),
    ];
    _deleted = (prefs.getStringList('spaces_deleted') ?? const []).toSet();
    _current = prefs.getString('space_current') ?? '';
    if (find(_current) == null) _current = '';
    // Chỉ dọn khi lần trước có xóa space: phần lớn lần mở app không cần đụng tới WebView.
    if (prefs.getBool('spaces_sweep') == true) {
      unawaited(prefs.remove('spaces_sweep'));
      unawaited(SpaceStore.sweep([for (final s in items) s.id]));
    }
  }

  Future<void> _save() async {
    notifyListeners();
    await prefs.setString('spaces', jsonEncode(items));
    await prefs.setStringList('spaces_deleted', _deleted.toList());
  }

  void select(String id) {
    if (find(id) == null) return;
    _current = id;
    unawaited(prefs.setString('space_current', id));
    Tabs.instance.showSpace();
    notifyListeners();
  }

  Future<Space> create(String name, String icon, int color) async {
    final s = Space(_newId(), name, icon, color, pending: true);
    items = [...items, s];
    await _save();
    _changed();
    return s;
  }

  Future<void> update(String id, {String? name, String? icon, int? color, String? widget}) async {
    items = [
      for (final x in items)
        x.id == id ? x.copy(name: name, icon: icon, color: color, widget: widget, pending: true) : x,
    ];
    await _save();
    _changed();
  }

  /// Xóa space trên máy này và trên tài khoản. Yêu thích, mật khẩu chuyển sang space Chung; phần còn lại xóa hẳn.
  Future<void> remove(Space s) async {
    if (s.isGeneral) return;
    _deleted.add(s.id);
    await _forget([s], keep: true);
    _changed();
  }

  void _changed() {
    _dirty = true;
    unawaited(sync());
  }

  /// Bỏ space khỏi máy này. [keep]: space bị xóa hẳn, đưa yêu thích và mật khẩu sang space Chung, trong thư mục mang tên
  /// space (chuyển trước khi bỏ, lỡ app tắt giữa chừng cũng không mất).
  Future<void> _forget(List<Space> gone, {bool keep = false}) async {
    if (gone.isEmpty) return;
    if (keep) {
      for (final s in gone) {
        await Bookmarks.moveToGeneral(s.id, s.name);
        await Passwords.instance.moveToGeneral(s.id, s.name);
      }
    }
    final ids = {for (final s in gone) s.id};
    await prefs.setBool('spaces_sweep', true);
    items = items.where((s) => !ids.contains(s.id)).toList();
    if (ids.contains(_current)) {
      _current = '';
      await prefs.setString('space_current', '');
    }
    Tabs.instance.closeSpaces(ids);
    await _save();
    for (final id in ids) {
      await Bookmarks.forget(id);
      await History.forgetSpace(id);
      await HomeBackground.forgetSpace(id);
      // Chờ các trang vừa đóng dừng hẳn, tránh ghi lại sau khi xóa.
      Timer(const Duration(seconds: 1), () => unawaited(SpaceStore.clear(id)));
    }
  }

  // ---- Tài khoản ----

  /// Người khác đăng nhập sau khi phiên cũ hết hạn: không trộn space của hai người.
  Future<void> onLogin() async {
    final owner = prefs.getString('spaces_owner');
    if (owner != null && owner != Account.instance.email) await signOut();
    await sync();
  }

  /// Gọi sau khi đăng xuất. Space đã đồng bộ còn trong tài khoản; mật khẩu chưa đồng bộ được giữ, đăng nhập lại là thấy.
  Future<void> signOut() async {
    _deleted = {};
    await prefs.remove('spaces_owner');
    await _forget(items.where((s) => !s.pending).toList());
  }

  /// Xóa mọi space khỏi máy này.
  Future<void> wipe() async {
    _deleted = {};
    await prefs.remove('spaces_owner');
    await _forget(items);
  }

  Future<void> sync() => _syncing ??= _sync().whenComplete(() {
    _syncing = null;
    // Vừa sửa trong lúc đang đồng bộ.
    if (_dirty && syncError == null) unawaited(sync());
  });

  Future<void> _sync() async {
    final token = Api.instance.token;
    _dirty = false;
    if (token == null || !enabled) return;
    bool stale() => Api.instance.token != token;
    String? rejected;
    final removed = _deleted.isNotEmpty;
    try {
      for (final id in _deleted.toList()) {
        await Api.instance.delete('browser/spaces/$id');
        if (stale()) return;
        _deleted.remove(id);
      }
      for (final s in items.where((s) => s.pending).toList()) {
        try {
          await Api.instance.put('browser/spaces/${s.id}', s.toApi());
        } on ApiException catch (e) {
          // 422: tài khoản đã đủ số space. Giữ trên máy, không chặn các space khác.
          if (e.status != 422) rethrow;
          rejected = '${s.name}: ${e.message}';
          continue;
        }
        if (stale()) return;
        items = [for (final x in items) identical(x, s) ? s.copy(pending: false) : x];
      }
      final edits = HomeBackground.edits;
      final res = await Api.instance.get('browser/spaces');
      if (stale()) return;
      await prefs.setString('spaces_owner', Account.instance.email ?? '');
      final remote = [for (final e in res['spaces'] as List) Space.fromJson(e as Map<String, dynamic>)]
          .where((s) => !_deleted.contains(s.id))
          .toList();
      final ids = {for (final s in remote) s.id};
      final mine = {
        for (final s in items)
          if (s.pending) s.id: s,
      };
      final gone = items.where((s) => !s.pending && !ids.contains(s.id)).toList();
      items = [for (final s in remote) mine.remove(s.id) ?? s, ...mine.values, ...gone];
      syncError = rejected;
      await _save();
      // Đã bị xóa ở máy khác: lấy về những mật khẩu máy đó đã chuyển trước, chỉ chuyển phần còn sót.
      if (gone.isNotEmpty) await Passwords.instance.sync();
      await _forget(gone, keep: true);
      await Future.wait([
        for (final s in items) Bookmarks.of(s.id).sync(),
        // Máy chủ vừa chuyển yêu thích của space bị xóa sang đây.
        if (removed || gone.isNotEmpty) Bookmarks.instance.sync(),
      ]);
      // Vừa đổi ảnh nền trong lúc chờ thì bản trả về đã cũ; space bị xóa ở trên cũng tính là đổi nên để lần sau.
      if (stale() || HomeBackground.edits != edits) return;
      await Future.wait([
        for (final e in (res['spaces'] as List).cast<Map<String, dynamic>>())
          if (items.any((s) => s.id == e['id'])) _applyBackground(e),
      ]);
    } on ApiException catch (e) {
      syncError = e.message;
      notifyListeners();
    }
  }

  static Future<void> _applyBackground(Map<String, dynamic> e) async {
    try {
      await HomeBackground.of(e['id'] as String).apply(e['background'] as String?, e['background_wide'] as String?);
    } catch (e) {
      debugPrint('Spaces: $e');
    }
  }

  /// UUID ngẫu nhiên (v4): WebKit và máy chủ đều cần đúng dạng này.
  static String _newId() {
    final r = Random.secure();
    final b = List.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}
