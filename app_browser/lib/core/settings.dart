import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../browser/home_widget.dart';
import '../browser/spaces.dart';
import 'api.dart';
import 'home_background.dart';
import 'native.dart';
import 'passcode.dart';
import 'store.dart';

/// Cài đặt theo tài khoản, lấy từ backend_tools. Tách nhóm `tv` và `phone`: mọi TV dùng chung một bộ, mọi điện
/// thoại dùng chung một bộ. TV chỉ giữ trong RAM; điện thoại nhớ bản gần nhất để mở app khi mất mạng.
class Settings {
  Settings._();

  static final instance = Settings._();

  static String get scope => Native.isTv ? 'tv' : 'phone';

  /// Mức phóng to trang web của TV; null khi chưa đặt.
  double? zoom;

  /// Mức chặn quảng cáo; null khi chưa đặt. TV mặc định Vừa, điện thoại mặc định Tắt.
  int? adLevel;
  static const adLevels = {
    0: 'Tắt',
    1: 'Nhẹ: cửa sổ bật ra',
    2: 'Vừa: thêm máy chủ quảng cáo',
    3: 'Mạnh: thêm theo dõi, ẩn ô quảng cáo',
  };

  /// TV: các mục bật / tắt khi xem phim (auto_fullscreen, direct_video).
  Map<String, bool> switches = {};
  Future<void>? _syncing;

  Future<void> sync() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    final token = Api.instance.token;
    if (token == null) return;
    final edits = HomeBackground.edits;
    final colorEdits = Spaces.instance.colorEdits;
    final widgetEdits = HomeWidgets.instance.edits;
    try {
      final res = await Api.instance.get('browser/settings/$scope');
      if (Api.instance.token != token) return;
      final data = res['data'] as Map<String, dynamic>? ?? const {};
      zoom = (data['zoom'] as num?)?.toDouble();
      adLevel = (data['ad_level'] as num?)?.toInt();
      if (!Native.isTv && adLevel != null) await applyAdLevel(adLevel!);
      switches = {
        for (final e in data.entries)
          if (e.value is bool) e.key: e.value as bool,
      };
      final lockAfter = data['lock_after'];
      if (!Native.isTv && lockAfter is int) await Passcode.instance.applyLockAfter(lockAfter);
      if (!Native.isTv && data.containsKey('color') && Spaces.instance.colorEdits == colorEdits) {
        await Spaces.instance.applyColor((data['color'] as num?)?.toInt());
      }
      final widget = data['widget'];
      if (!Native.isTv && widget is String && HomeWidgets.instance.edits == widgetEdits) {
        await HomeWidgets.instance.apply(widget);
      }
      // Vừa đổi ảnh trong lúc chờ thì bản trả về đã cũ.
      if (HomeBackground.edits == edits) {
        await HomeBackground.instance.apply(res['background'] as String?, res['background_wide'] as String?);
      }
    } on ApiException catch (e) {
      debugPrint('Settings: $e');
    }
  }

  /// Điện thoại: áp dụng cho mọi tab và nhớ trên máy để mở app là có ngay.
  Future<void> applyAdLevel(int level) async {
    adLevel = level.clamp(0, 3);
    await prefs.setInt('ad_level', adLevel!);
    await Native.configurePages(adLevel!, jsonEncode({'c': 'cfg', 'auto': false, 'block': adLevel, 'full': true}));
  }

  Future<void> save(Map<String, Object?> data) => Api.instance.put('browser/settings/$scope', data);
}
