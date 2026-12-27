import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/native.dart';
import '../core/urls.dart';
import '../widgets/common.dart';
import '../widgets/window_frame.dart';
import 'ad_hosts.dart';
import 'web_tab.dart';

/// macOS: phần webview_flutter chưa có (tải tệp, chọn tệp, toàn màn hình, tab mới, chặn quảng cáo), làm ở
/// macos/Runner/WebTools.swift.
class MacWeb {
  MacWeb._();

  static const _channel = MethodChannel('vn.pvdk.browser/mac');
  static Future<void> _ads = Future.value();

  static void init() => _channel.setMethodCallHandler((call) async {
    if (call.method == 'fullscreen') {
      windowFullscreen.value = call.arguments == true;
      return;
    }
    final value = call.arguments as String?;
    switch (call.method) {
      case 'download' when Native.privateWindow:
        Native.onPrivateDownload?.call(value ?? '', 'start');
      case 'downloaded' when Native.privateWindow:
        Native.onPrivateDownload?.call(value ?? '', 'done');
      case 'failed' when Native.privateWindow:
        Native.onPrivateDownload?.call(value ?? '', 'failed');
      case 'download':
        Native.onDownload?.call(value);
      case 'failed':
        Native.onDownload?.call(null);
      case 'downloaded':
        toast('Đã tải xong ${value ?? 'tệp'}');
      case 'newWindow':
        if (value != null && isWeb(value)) WebTab.onNewTab?.call(value, Native.privateWindow);
    }
  });

  /// Gọi trước khi tải trang đầu tiên; đợi danh sách chặn sẵn sàng.
  /// [privateFolder]: tab riêng tư. Trả false: kho dữ liệu chưa tách khỏi tab thường, không được tải trang.
  static Future<bool> attach(int id, {String? privateFolder}) async {
    await _ads;
    try {
      return await _channel.invokeMethod<bool>('attach', {'id': id, 'privateFolder': privateFolder}) == true;
    } catch (e) {
      debugPrint('MacWeb: $e');
      return false;
    }
  }

  static Future<void> openPrivateWindow() => _channel.invokeMethod<void>('openPrivate');
  static Future<void> moveWindow() => _channel.invokeMethod<void>('move');
  static Future<void> zoomWindow() => _channel.invokeMethod<void>('zoom');
  static Future<void> closeWindow() => _channel.invokeMethod<void>('close');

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
