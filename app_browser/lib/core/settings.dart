import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'home_background.dart';
import 'native.dart';
import 'passcode.dart';

/// Cài đặt theo tài khoản, lấy từ backend_tools. Tách nhóm `tv` và `phone`: mọi TV dùng chung một bộ, mọi điện
/// thoại dùng chung một bộ. TV chỉ giữ trong RAM; điện thoại nhớ bản gần nhất để mở app khi mất mạng.
class Settings {
  Settings._();

  static final instance = Settings._();

  static String get scope => Native.isTv ? 'tv' : 'phone';

  /// Mức phóng to trang web của TV; null khi chưa đặt.
  double? zoom;
  Future<void>? _syncing;

  Future<void> sync() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    final token = Api.instance.token;
    if (token == null) return;
    final edits = HomeBackground.instance.edits;
    try {
      final res = await Api.instance.get('browser/settings/$scope');
      if (Api.instance.token != token) return;
      final data = res['data'] as Map<String, dynamic>? ?? const {};
      zoom = (data['zoom'] as num?)?.toDouble();
      final lockAfter = data['lock_after'];
      if (!Native.isTv && lockAfter is int) await Passcode.instance.applyLockAfter(lockAfter);
      // Vừa đổi ảnh trong lúc chờ thì bản trả về đã cũ.
      if (HomeBackground.instance.edits == edits) {
        await HomeBackground.instance.apply(res['background'] as String?);
      }
    } on ApiException catch (e) {
      debugPrint('Settings: $e');
    }
  }

  Future<void> save(Map<String, Object?> data) => Api.instance.put('browser/settings/$scope', data);
}
