import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/native.dart';
import 'windows_web.dart';

/// Kho cookie / dữ liệu trang web riêng của từng space, theo cách của từng nền tảng: profile của WebView (Android), profile
/// của WebView2 (Windows), WKWebsiteDataStore theo mã (macOS 14, iOS 17 trở lên; SpaceStore.swift, AppDelegate.swift).
class SpaceStore {
  SpaceStore._();

  static const _webKit = MethodChannel('vn.pvdk.browser/spaces');
  static final isWebKit = Platform.isMacOS || Platform.isIOS;

  static String profile(String space) => 'space-$space';

  static String get requirement => Platform.isAndroid
      ? 'Hãy cập nhật "Android System WebView" trên CH Play để dùng space'
      : Platform.isWindows
      ? 'Hãy cập nhật Microsoft Edge WebView2 Runtime để dùng space'
      : Platform.isLinux
      ? 'Bản Linux chưa có space'
      : 'Space cần ${Platform.isMacOS ? 'macOS 14' : 'iOS 17'} trở lên';

  static Future<bool> supported() async {
    try {
      return isWebKit ? await _webKit.invokeMethod<bool>('supported') == true : await Native.privateSupported();
    } catch (e) {
      debugPrint('SpaceStore: $e');
      return false;
    }
  }

  /// WebKit: gọi ngay trước khi tạo tab. Tin gửi đi theo thứ tự nên không cần đợi.
  static void prepare(String space) =>
      _webKit.invokeMethod<void>('use', space).then<void>((_) {}, onError: (Object e) => debugPrint('SpaceStore: $e'));

  /// WebKit: tab đã dùng đúng kho của space chưa.
  static Future<bool> check(int id, String space) async {
    try {
      return await _webKit.invokeMethod<bool>('check', {'id': id, 'space': space}) == true;
    } catch (e) {
      debugPrint('SpaceStore: $e');
      return false;
    }
  }

  /// Xóa sạch cookie và dữ liệu trang web của space.
  static Future<void> clear(String space) async {
    try {
      if (isWebKit) return await _webKit.invokeMethod<void>('clear', space);
      if (Platform.isWindows) return await WindowsWeb.clearProfile(profile(space));
      await Native.endPrivate(profile(space));
    } catch (e) {
      debugPrint('SpaceStore: $e');
    }
  }

  /// Lúc mở app: bỏ hẳn kho của các space không còn ([keep] là các space đang có).
  static Future<void> sweep(List<String> keep) async {
    try {
      if (isWebKit) return await _webKit.invokeMethod<void>('sweep', keep);
      final names = keep.map(profile).toList();
      Platform.isWindows ? await WindowsWeb.sweepProfiles(names) : await Native.sweepSpaces(names);
    } catch (e) {
      debugPrint('SpaceStore: $e');
    }
  }
}
