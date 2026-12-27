import 'dart:async';

import 'package:flutter/foundation.dart';

import '../browser/bookmarks.dart';
import '../browser/home_widget.dart';
import '../browser/passwords.dart';
import '../browser/spaces.dart';
import 'api.dart';
import 'home_background.dart';
import 'native.dart';
import 'settings.dart';
import 'store.dart';

/// Tài khoản hệ thống (dùng chung với Family Finance, KP Auto… trên backend_tools).
///
/// Không bắt buộc để lướt web; cần để điều khiển TV và đồng bộ trang yêu thích.
class Account extends ChangeNotifier {
  Account._();

  static final instance = Account._();

  String? name;
  String? email;

  /// Đã chọn "Dùng không cần đăng nhập".
  bool skipped = false;

  bool get loggedIn => Api.instance.token != null;
  bool get needsLogin => !loggedIn && !skipped;

  void load() {
    Api.instance
      ..token = prefs.getString('auth_token')
      ..onUnauthorized = expire;
    name = prefs.getString('auth_name');
    email = prefs.getString('auth_email');
    skipped = prefs.getBool('auth_skipped') ?? false;
  }

  Future<void> login(String email, String password) async => accept(
    await Api.instance.post('auth/login', {'email': email, 'password': password, 'device_name': 'app_browser'}),
  );

  Future<void> register(String name, String email, String password) async => accept(
    await Api.instance.post('auth/register', {
      'name': name,
      'email': email,
      'password': password,
      'device_name': 'app_browser',
    }),
  );

  /// Nhận kết quả đăng nhập {token, user} (từ form hoặc từ mã ghép TV).
  Future<void> accept(Map<String, dynamic> res) async {
    final user = res['user'] as Map<String, dynamic>? ?? const {};
    Api.instance.token = res['token'] as String;
    name = user['name'] as String?;
    email = user['email'] as String?;
    await prefs.setString('auth_token', Api.instance.token!);
    await prefs.setString('auth_name', name ?? '');
    await prefs.setString('auth_email', email ?? '');
    notifyListeners();
    // TV đồng bộ khi đăng ký xong với máy chủ (TvController).
    if (Native.isTv) return;
    unawaited(Bookmarks.instance.sync());
    unawaited(Bookmarks.private.sync());
    unawaited(Passwords.instance.onLogin());
    unawaited(Spaces.instance.onLogin());
    unawaited(Settings.instance.sync());
  }

  Future<void> skip() async {
    skipped = true;
    await prefs.setBool('auth_skipped', true);
    notifyListeners();
  }

  /// Hiện lại màn đăng nhập (TV).
  void unskip() {
    skipped = false;
    unawaited(prefs.remove('auth_skipped'));
    notifyListeners();
  }

  Future<void> logout() async {
    if (!Native.isTv) await Passwords.instance.beforeLogout();
    try {
      await Api.instance.post('auth/logout').timeout(const Duration(seconds: 6));
    } catch (_) {
      // Mất mạng: vẫn xóa token khỏi máy.
    }
    await expire();
    await Bookmarks.instance.clear();
    await Bookmarks.private.clear();
    if (!Native.isTv) await Passwords.instance.afterLogout();
    await Spaces.instance.signOut();
  }

  /// Token bị thu hồi: về trạng thái chưa đăng nhập.
  Future<void> expire() async {
    Api.instance.token = null;
    name = email = null;
    skipped = false;
    Settings.instance.zoom = null;
    notifyListeners();
    if (Native.isTv) History.instance.forget();
    await HomeBackground.instance.forget();
    await HomeWidgets.instance.forget();
    await Spaces.instance.applyColor(null);
    for (final k in ['auth_token', 'auth_name', 'auth_email', 'auth_skipped']) {
      await prefs.remove(k);
    }
  }
}
