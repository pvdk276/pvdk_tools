import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'auth.dart';
import 'custom_signs.dart';
import 'favorites.dart';
import 'notes.dart';

/// Thời điểm hiện tại (UTC, làm tròn mili giây — cùng độ chính xác với máy chủ để so "bản nào mới hơn").
DateTime syncNow() => DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch, isUtc: true);

final _rand = Random();

/// Mã duy nhất do app sinh cho mỗi mục (máy chủ dùng để nhận ra cùng một mục giữa các máy).
String newUid() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_rand.nextInt(1 << 32).toRadixString(36)}';

/// Danh sách lưu trên máy trước (dùng được khi mất mạng), ghi lại các thay đổi chưa gửi để đồng bộ sau.
///
/// Dùng SharedPreferences cũ (legacy) có chủ ý: trên Android ghi vào "FlutterSharedPreferences" khóa
/// "flutter.[prefsKey]" — phần Android Auto (Kotlin) đọc trực tiếp. Hàng chờ gửi ở khóa riêng "[prefsKey]_pending"
/// để danh sách Android Auto đọc không lẫn mục đã xóa.
abstract class SyncedList<T> extends ChangeNotifier {
  String get prefsKey;
  String uidOf(T x);
  DateTime updatedOf(T x);
  Map<String, dynamic> encode(T x);
  T decode(Map<String, dynamic> j);

  /// Sắp xếp lại sau khi nhận dữ liệu từ máy chủ (mặc định giữ nguyên).
  @protected
  void sortEntries() {}

  /// Dọn dẹp sau khi nhận dữ liệu từ máy chủ (vd gộp mục trùng).
  @protected
  void afterRemote() {}

  @protected
  final List<T> entries = [];

  /// uid → thời điểm sửa (ISO) của các thay đổi chưa gửi lên máy chủ; mục đã xóa không còn trong [entries].
  final Map<String, String> _pending = {};
  bool _loaded = false;

  bool get hasPending => _pending.isNotEmpty;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    var dirty = false;
    try {
      final raw = prefs.getString(prefsKey);
      if (raw != null) {
        for (final j in jsonDecode(raw) as List) {
          final m = Map<String, dynamic>.from(j as Map);
          dirty |= m['uid'] == null; // Dữ liệu bản cũ chưa có uid: lưu lại ngay để uid không đổi.
          entries.add(decode(m));
        }
      }
      final p = prefs.getString('${prefsKey}_pending');
      if (p != null) _pending.addAll(Map<String, String>.from(jsonDecode(p) as Map));
    } catch (_) {
      // Dữ liệu hỏng: bỏ qua, không làm sập app.
    }
    if (dirty) await save();
    notifyListeners();
  }

  /// Thêm mới hoặc thay mục cùng uid, đánh dấu cần gửi.
  @protected
  Future<void> put(T x, {bool atTop = true}) async {
    final i = entries.indexWhere((e) => uidOf(e) == uidOf(x));
    if (i >= 0) {
      entries[i] = x;
    } else if (atTop) {
      entries.insert(0, x);
    } else {
      entries.add(x);
    }
    _pending[uidOf(x)] = updatedOf(x).toIso8601String();
    await save();
    SyncService.instance.schedule();
  }

  @protected
  Future<void> delete(String uid) async {
    entries.removeWhere((e) => uidOf(e) == uid);
    _pending[uid] = syncNow().toIso8601String();
    await save();
    SyncService.instance.schedule();
  }

  /// Bỏ mục khỏi danh sách và ghi nhận là đã xóa (không lưu ngay — dùng trong [afterRemote]).
  @protected
  void forget(String uid) {
    entries.removeWhere((e) => uidOf(e) == uid);
    _pending[uid] = syncNow().toIso8601String();
  }

  @protected
  Future<void> save() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, jsonEncode([for (final e in entries) encode(e)]));
    await prefs.setString('${prefsKey}_pending', jsonEncode(_pending));
  }

  /// Ảnh chụp hàng chờ + nội dung gửi lên máy chủ.
  (Map<String, String>, List<Map<String, dynamic>>) changes() {
    final sent = Map<String, String>.from(_pending);
    final byUid = {for (final e in entries) uidOf(e): e};
    return (
      sent,
      [
        for (final MapEntry(key: uid, value: at) in sent.entries)
          if (byUid[uid] case final e?) encode(e) else {'uid': uid, 'updated_at': at, 'deleted': true},
      ],
    );
  }

  /// Nhận thay đổi từ máy chủ. Bỏ khỏi hàng chờ các mục đã gửi xong ([sent]); mục sửa trên máy trong lúc
  /// đang đồng bộ vẫn giữ trong hàng chờ và không bị bản máy chủ (cũ hơn) ghi đè.
  Future<void> applyRemote(List remote, Map<String, String> sent) async {
    sent.forEach((uid, at) {
      if (_pending[uid] == at) _pending.remove(uid);
    });
    for (final r in remote) {
      final m = Map<String, dynamic>.from(r as Map);
      final uid = '${m['uid']}';
      if (_pending.containsKey(uid)) continue;
      final i = entries.indexWhere((e) => uidOf(e) == uid);
      if (m['deleted'] == true) {
        if (i >= 0) entries.removeAt(i);
      } else if (i >= 0) {
        entries[i] = decode(m);
      } else {
        entries.insert(0, decode(m));
      }
    }
    afterRemote();
    sortEntries();
    await save();
  }

  /// Đăng nhập: gửi toàn bộ dữ liệu đang có trên máy lên tài khoản.
  Future<void> markAllPending() async {
    await load();
    for (final e in entries) {
      _pending[uidOf(e)] = updatedOf(e).toIso8601String();
    }
    await save();
  }

  /// Đăng xuất: xóa dữ liệu của tài khoản khỏi máy.
  Future<void> clearLocal() async {
    await load();
    entries.clear();
    _pending.clear();
    await save();
  }
}

/// Đồng bộ yêu thích + ghi chú với máy chủ khi đã đăng nhập: sau mỗi thay đổi (gom 2 giây), khi mở app /
/// quay lại app, và thử lại mỗi phút khi mất mạng. Mọi thao tác vẫn dùng được khi không có mạng.
class SyncService extends ChangeNotifier with WidgetsBindingObserver {
  SyncService._();

  static final instance = SyncService._();

  bool running = false;
  DateTime? lastSync;
  String? error;

  Timer? _debounce;
  Timer? _retry;
  bool _again = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance().then((p) {
      final t = p.getString('sync_last');
      if (t != null) lastSync = DateTime.tryParse(t)?.toLocal();
      notifyListeners();
    });
    sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) schedule(delay: const Duration(milliseconds: 500));
  }

  void schedule({Duration delay = const Duration(seconds: 2)}) {
    if (!Auth.instance.loggedIn) return;
    _debounce?.cancel();
    _debounce = Timer(delay, sync);
  }

  /// Đổi tài khoản: lần sau lấy lại toàn bộ dữ liệu.
  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('sync_since');
    await prefs.remove('sync_last');
    lastSync = null;
    error = null;
    notifyListeners();
  }

  Future<void> sync() async {
    if (!Auth.instance.loggedIn) return;
    if (running) {
      _again = true;
      return;
    }
    running = true;
    _retry?.cancel();
    notifyListeners();
    try {
      await Favorites.instance.load();
      await Notes.instance.load();
      await CustomSigns.instance.load();
      final prefs = await SharedPreferences.getInstance();
      final (favSent, favChanges) = Favorites.instance.changes();
      final (noteSent, noteChanges) = Notes.instance.changes();
      final (signSent, signChanges) = CustomSigns.instance.changes();
      final res = await NavApi.instance.sync({
        'since': prefs.getString('sync_since'),
        'favorites': favChanges,
        'notes': noteChanges,
        'signs': signChanges,
      });
      // Đăng xuất trong lúc chờ: bỏ kết quả.
      if (!Auth.instance.loggedIn) return;
      await Favorites.instance.applyRemote(res['favorites'] as List? ?? const [], favSent);
      await Notes.instance.applyRemote(res['notes'] as List? ?? const [], noteSent);
      await CustomSigns.instance.applyRemote(res['signs'] as List? ?? const [], signSent);
      await prefs.setString('sync_since', '${res['server_time']}');
      lastSync = DateTime.now();
      await prefs.setString('sync_last', lastSync!.toIso8601String());
      error = null;
    } on ApiException catch (e) {
      error = e.message;
      if (e.status == 401) {
        await Auth.instance.expire();
      } else {
        _retry = Timer(const Duration(minutes: 1), sync);
      }
    } catch (e) {
      error = '$e';
      _retry = Timer(const Duration(minutes: 1), sync);
    } finally {
      running = false;
      notifyListeners();
      if (_again) {
        _again = false;
        schedule(delay: Duration.zero);
      }
    }
  }
}
