import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/native.dart';
import '../core/urls.dart';
import '../widgets/common.dart';
import 'ad_hosts.dart';
import 'web_tab.dart';

/// macOS: phần webview_flutter chưa có (tải tệp, chọn tệp, toàn màn hình, tab mới, chặn quảng cáo), làm ở
/// macos/Runner/WebTools.swift.
class MacWeb {
  MacWeb._();

  static const _channel = MethodChannel('vn.pvdk.browser/mac');
  static Future<void> _ads = Future.value();

  static void init() => _channel.setMethodCallHandler((call) async {
    final value = call.arguments as String?;
    switch (call.method) {
      case 'download':
        Native.onDownload?.call(value);
      case 'downloaded':
        toast('Đã tải xong ${value ?? 'tệp'}');
      case 'newWindow':
        if (value != null && isWeb(value)) WebTab.onNewTab?.call(value, false);
    }
  });

  /// Gọi trước khi tải trang đầu tiên; đợi danh sách chặn sẵn sàng.
  static Future<void> attach(int id) async {
    await _ads;
    try {
      await _channel.invokeMethod<void>('attach', id);
    } catch (e) {
      // Thiếu phần này vẫn xem web được.
      debugPrint('MacWeb: $e');
    }
  }

  /// Đổi mức liên tục thì áp dụng lần lượt.
  static Future<void> setAdLevel(int level) => _ads = _ads.then((_) => _setAds(level)).catchError((Object e) {
    debugPrint('MacWeb: $e');
  });

  static Future<void> _setAds(int level) {
    final hosts = blockedHosts(level);
    return _channel.invokeMethod<void>('ads', {
      'script': adScript(level) ?? '',
      'rules': hosts.isEmpty
          ? ''
          : jsonEncode([
              for (final host in hosts)
                {
                  'trigger': {
                    'url-filter': '^https?://([^/:]+\\.)?${host.replaceAll('.', r'\.')}[/:]',
                    // Không có "document": người dùng vẫn mở thẳng được trang đó.
                    'resource-type': [
                      'image',
                      'style-sheet',
                      'script',
                      'font',
                      'raw',
                      'svg-document',
                      'media',
                      'popup',
                    ],
                  },
                  'action': {'type': 'block'},
                },
            ]),
    });
  }
}
