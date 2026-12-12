import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Một thông báo của app khác (Zalo, Messenger, SMS…).
typedef SystemNotification = ({String key, String app, String? title, String? text, DateTime time});

/// Thông báo mới nhất của hệ thống cho Chế độ lái xe (Android, cần quyền "Truy cập thông báo").
/// Chỉ giữ trong bộ nhớ, không lưu, không gửi đi đâu. Nghe khi có người dùng ([acquire] / [release]).
class SystemNotifications extends ChangeNotifier {
  SystemNotifications._();

  static final instance = SystemNotifications._();

  static const _events = EventChannel('vn.pvdk.navigation/notifications');
  static const _method = MethodChannel('vn.pvdk.navigation/notification_access');

  /// Tắt: Google Play Protect chặn cài APK ngoài Play Store có quyền "Truy cập thông báo". Bật lại cùng với khối
  /// `<service android:name=".NotifListener">` đang comment trong AndroidManifest.xml.
  static const featureEnabled = false;

  bool get supported => featureEnabled && Platform.isAndroid;

  /// Đã được cấp quyền "Truy cập thông báo".
  bool hasAccess = false;

  SystemNotification? latest;

  /// Thông báo người dùng đã ẩn (bấm ✕) — ẩn tới khi có thông báo mới.
  String? _dismissedKey;

  SystemNotification? get visible => latest == null || latest!.key == _dismissedKey ? null : latest;

  int _users = 0;
  StreamSubscription<dynamic>? _sub;
  AppLifecycleListener? _life;

  Future<void> acquire() async {
    if (!supported || _users++ > 0) return;
    // Quay lại từ màn cài đặt quyền: kiểm tra lại.
    _life = AppLifecycleListener(onResume: _checkAccess);
    await _checkAccess();
  }

  void release() {
    if (!supported || --_users > 0) return;
    _life?.dispose();
    _life = null;
    _sub?.cancel();
    _sub = null;
  }

  Future<void> _checkAccess() async {
    try {
      hasAccess = await _method.invokeMethod<bool>('hasAccess') ?? false;
    } catch (_) {
      hasAccess = false;
    }
    if (hasAccess && _users > 0) {
      _sub ??= _events.receiveBroadcastStream().listen(_onEvent, onError: (_) {});
    }
    notifyListeners();
  }

  void _onEvent(dynamic e) {
    if (e is! Map) return;
    final key = '${e['key']}';
    latest = (
      key: key,
      app: '${e['app'] ?? ''}',
      title: e['title'] as String?,
      text: e['text'] as String?,
      time: DateTime.fromMillisecondsSinceEpoch((e['time'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch),
    );
    notifyListeners();
  }

  Future<void> openSettings() => _method.invokeMethod('openSettings');

  /// Mở nội dung thông báo (vd khung chat). false nếu app gửi không cho mở.
  Future<bool> open(SystemNotification n) async {
    try {
      return await _method.invokeMethod<bool>('open', {'key': n.key}) ?? false;
    } catch (_) {
      return false;
    }
  }

  void dismiss() {
    _dismissedKey = latest?.key;
    notifyListeners();
  }
}
