import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../core/account.dart';
import '../core/api.dart';

/// Thông báo tin nhắn khi app đã đóng (Firebase). Bản build chưa có tệp cấu hình Firebase thì tự tắt.
/// Khi app đang mở, thông báo do app tự hiện ([ChatService.banner]).
class Push {
  Push._();

  static bool _ready = false;
  static String? _sent;

  static Future<void> start(void Function(String thread) onOpen) async {
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Push: chưa cấu hình Firebase ($e)');
      return;
    }
    _ready = true;
    void opened(RemoteMessage m) {
      final t = m.data['thread'];
      if (t is String) onOpen(t);
    }

    final fm = FirebaseMessaging.instance;
    // API thay thế (register / FID) mặc định đang tắt và đổi cả kiểu mã phía máy chủ phải gửi tới.
    // ignore: deprecated_member_use
    fm.onTokenRefresh.listen((_) => _register());
    FirebaseMessaging.onMessageOpenedApp.listen(opened);
    Account.instance.addListener(_register);
    await _register();
    final first = await fm.getInitialMessage();
    if (first != null) opened(first);
  }

  static Future<void> _register() async {
    final session = Api.instance.token;
    if (!_ready || session == null) return;
    try {
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || _sent == '$session$token') return;
      await Api.instance.post('browser/chat/push', {'token': token});
      _sent = '$session$token';
    } catch (e) {
      debugPrint('Push: $e');
    }
  }

  /// Hỏi quyền khi người dùng mở phần tin nhắn, không hỏi ngay lúc mở app.
  static Future<void> askPermission() async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.requestPermission();
      await _register();
    } catch (e) {
      debugPrint('Push: $e');
    }
  }
}
