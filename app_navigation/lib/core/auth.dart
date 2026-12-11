import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'custom_signs.dart';
import 'favorites.dart';
import 'notes.dart';
import 'sync.dart';

/// Tài khoản (dùng chung với các tool khác trên backend_tools, vd Family Finance).
///
/// Đăng nhập để lưu yêu thích + ghi chú lên máy chủ và dùng trên nhiều máy. Có thể bỏ qua: khi đó
/// dữ liệu chỉ lưu trên điện thoại; đăng nhập sau thì dữ liệu này được gửi lên tài khoản.
class Auth extends ChangeNotifier {
  Auth._();

  static final instance = Auth._();

  String? _token;
  String? name;
  String? email;

  /// Đã chọn "Dùng không cần đăng nhập" — không hiện màn đăng nhập khi mở app nữa.
  bool skipped = false;
  bool _loaded = false;

  bool get loggedIn => _token != null;

  /// Hiện màn đăng nhập khi mở app?
  bool get needsLogin => !loggedIn && !skipped;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('auth_token');
    name = prefs.getString('auth_name');
    email = prefs.getString('auth_email');
    skipped = prefs.getBool('auth_skipped') ?? false;
    NavApi.instance.token = _token;
    notifyListeners();
  }

  Future<void> login(String email, String password) =>
      _signIn('auth/login', {'email': email, 'password': password, 'device_name': 'app_navigation'});

  Future<void> register(String name, String email, String password) =>
      _signIn('auth/register', {'name': name, 'email': email, 'password': password, 'device_name': 'app_navigation'});

  Future<void> _signIn(String path, Map<String, Object?> body) async {
    final res = Map<String, dynamic>.from(await NavApi.instance.post(path, body) as Map);
    final user = Map<String, dynamic>.from(res['user'] as Map? ?? const {});
    _token = res['token'] as String;
    name = user['name'] as String?;
    email = user['email'] as String?;
    skipped = false;
    NavApi.instance.token = _token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', _token!);
    await prefs.setString('auth_name', name ?? '');
    await prefs.setString('auth_email', email ?? '');
    await prefs.setBool('auth_skipped', false);
    notifyListeners();
    // Dữ liệu đã có trên máy (dùng khi chưa đăng nhập) được gộp lên tài khoản.
    await Favorites.instance.markAllPending();
    await Notes.instance.markAllPending();
    await CustomSigns.instance.markAllPending();
    await SyncService.instance.reset();
    SyncService.instance.sync();
  }

  Future<void> skip() async {
    skipped = true;
    await (await SharedPreferences.getInstance()).setBool('auth_skipped', true);
    notifyListeners();
  }

  /// Đăng xuất: đồng bộ lần cuối rồi xóa dữ liệu của tài khoản khỏi máy.
  /// Trả false nếu còn thay đổi chưa gửi được và [force] = false (để hỏi người dùng).
  Future<bool> logout({bool force = false}) async {
    if (!force) {
      await SyncService.instance.sync();
      if (Favorites.instance.hasPending || Notes.instance.hasPending || CustomSigns.instance.hasPending) return false;
    }
    try {
      await NavApi.instance.post('auth/logout', const {}, timeout: const Duration(seconds: 8));
    } catch (_) {
      // Mất mạng: token vẫn bị xóa khỏi máy.
    }
    await expire();
    await Favorites.instance.clearLocal();
    await Notes.instance.clearLocal();
    await CustomSigns.instance.clearLocal();
    await SyncService.instance.reset();
    return true;
  }

  /// Token hết hạn / bị thu hồi: về trạng thái chưa đăng nhập (giữ dữ liệu trên máy, đăng nhập lại sẽ gửi tiếp).
  Future<void> expire() async {
    _token = null;
    NavApi.instance.token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    notifyListeners();
  }
}
