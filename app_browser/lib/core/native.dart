import 'dart:io';

import 'package:flutter/services.dart';

import '../browser/mac_web.dart';
import '../browser/windows_web.dart';
import '../share/share_service.dart' show SharedFile;

/// Mã phím Android dùng trong app.
class Keys {
  static const back = 4, up = 19, down = 20, left = 21, right = 22, center = 23;
  static const enter = 66, del = 67, menu = 82, playPause = 85, rewind = 89, forward = 90;
  static const stop = 86, next = 87, previous = 88, captions = 175;
  static const numpadEnter = 160, play = 126, pause = 127;
}

/// Cầu nối tới MainActivity.kt (Android). Windows: vài việc chuyển sang windows_web.dart; macOS: mac_web.dart; Linux: linux_web.dart; iOS
/// không cần.
class Native {
  Native._();

  static const _channel = MethodChannel('vn.pvdk.browser/native');

  static bool isTv = false;

  /// Chạy trong cửa sổ trên máy tính.
  static final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// Máy tính: đây là cửa sổ riêng tư, mọi tab trong đó đều riêng tư.
  static bool privateWindow = false;

  /// Máy có chế độ riêng tư (iOS, Linux chưa có).
  static final hasPrivate = Platform.isAndroid || Platform.isWindows || Platform.isMacOS;

  /// Máy chặn được quảng cáo (iOS, Linux chưa có).
  static final hasAdBlock = hasPrivate;
  static String deviceName = 'Điện thoại';
  static String? initialUrl;

  static void Function(int code, bool down, int repeat)? onKey;
  static void Function(String url)? onOpenUrl;

  /// TV: tin từ trình phát trong trang (JSON), xem remote/tv_media_script.dart.
  static void Function(String json)? onMedia;

  /// Tên tệp bắt đầu tải; null = không tải được.
  static void Function(String? name)? onDownload;

  /// Tải trong chế độ riêng tư; state: start, done, failed.
  static void Function(String name, String state)? onPrivateDownload;

  static Future<void> init() async {
    if (!Platform.isAndroid) {
      if (Platform.isMacOS) MacWeb.init();
      deviceName = isDesktop ? Platform.localHostname.replaceFirst(RegExp(r'\.local$'), '') : 'iPhone';
      return;
    }
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'key':
          final a = call.arguments as Map;
          onKey?.call(a['code'] as int, a['down'] as bool, a['repeat'] as int);
        case 'media':
          onMedia?.call(call.arguments as String);
        case 'openUrl':
          onOpenUrl?.call(call.arguments as String);
        case 'download':
          onDownload?.call(call.arguments as String?);
        case 'privateDownload':
          final a = call.arguments as Map;
          onPrivateDownload?.call(a['name'] as String, a['state'] as String);
      }
    });
    final info = await _channel.invokeMapMethod<String, dynamic>('info') ?? const {};
    isTv = info['tv'] == true;
    deviceName = info['name'] as String? ?? deviceName;
    initialUrl = info['url'] as String?;
  }

  static Future<void> _call(String method, [Object? args]) async {
    if (Platform.isAndroid) await _channel.invokeMethod<void>(method, args);
  }

  /// [privateFolder]: tab riêng tư, tệp tải về nằm trong thư mục này của app.
  static Future<void> attach(int id, {String? privateFolder}) =>
      _call('attach', {'id': id, 'privateFolder': privateFolder});

  /// iOS: trang mở cửa sổ đăng nhập thì hiện thành cửa sổ riêng (AppDelegate.swift).
  static Future<void> attachPopups(int id) => _ios.invokeMethod<void>('attach', id);
  static const _ios = MethodChannel('vn.pvdk.browser/popups');

  /// Điện thoại, máy tính bảng: cho trang web coi máy này là máy tính (DesktopSite.kt, AppDelegate.swift). Gọi sau khi đặt
  /// tên trình duyệt.
  static Future<void> desktopSite(int id, bool on) =>
      (Platform.isIOS ? _ios : _channel).invokeMethod<void>('desktopSite', {'id': id, 'on': on});

  static Future<bool> _ask(String method, [Object? args]) async =>
      Platform.isAndroid && await _channel.invokeMethod<bool>(method, args) == true;

  static Future<bool> privateSupported() => Platform.isWindows
      ? WindowsWeb.privateSupported()
      : Platform.isMacOS
      ? Future.value(true)
      : _ask('privateSupported');

  static Future<void> openPrivateWindow() =>
      Platform.isWindows ? WindowsWeb.openPrivateWindow() : MacWeb.openPrivateWindow();
  static Future<void> closeWindow() => Platform.isWindows ? WindowsWeb.closeWindow() : MacWeb.closeWindow();

  /// Cho WebView (chưa tải gì) dùng kho cookie / dữ liệu [profile].
  static Future<bool> usePrivate(int id, String profile) => _ask('usePrivate', {'id': id, 'profile': profile});
  static Future<void> endPrivate(String profile) => _call('endPrivate', profile);

  /// Xóa các kho riêng tư còn sót từ lần chạy trước. true = đã sạch.
  /// Máy tính: tự mất khi đóng.
  static Future<bool> sweepPrivate() async => isDesktop || await _ask('sweepPrivate');

  /// Android: bỏ kho của các space không còn trong [keep].
  static Future<void> sweepSpaces(List<String> keep) => _call('sweepSpaces', keep);

  /// Chặn chụp màn hình và ảnh xem trước trong trình chuyển app.
  static Future<void> secure(bool on) => _call('secure', on);
  static Future<bool> openPrivateFile(String path) => _ask('openPrivateFile', path);

  /// Gắn mã chạy trong trang và bộ chặn quảng cáo; gọi trước khi tải trang đầu tiên.
  static Future<void> attachMedia(int id, String script) => _call('attachMedia', {'id': id, 'script': script});
  static Future<void> mediaSend(String? frame, String json) => _call('mediaSend', {'frame': frame, 'data': json});

  /// [level]: mức chặn quảng cáo 0–3. [config]: gửi cho mọi khung của trang, cả khung mở sau này.
  static Future<void> configurePages(int level, String config) => Platform.isWindows
      ? WindowsWeb.setAdLevel(level)
      : Platform.isMacOS
      ? MacWeb.setAdLevel(level)
      : _call('configurePages', {'level': level, 'config': config});

  /// Cho trang nghỉ khi không nhìn thấy (đỡ tốn CPU / RAM của TV).
  static Future<void> webActive(int id, bool on) => _call('webActive', {'id': id, 'on': on});

  /// Mở bằng app đã cài của chính trang đó (YouTube). false: chưa cài.
  static Future<bool> openInApp(String url, List<String> packages) =>
      _ask('openInApp', {'url': url, 'packages': packages});
  static Future<void> captureKeys(bool on) => _call('captureKeys', on);
  static Future<void> suppressIme(bool on) => _call('suppressIme', on);

  /// Chạm tại tọa độ pixel vật lý của cửa sổ.
  static Future<void> tap(Offset p) => _call('tap', {'x': p.dx, 'y': p.dy});

  /// [p]: vị trí theo tỉ lệ 0..1 của trang.
  static Future<void> hover(int id, Offset p) => _call('hover', {'id': id, 'x': p.dx, 'y': p.dy});
  static Future<void> scroll(int id, Offset p, double dx, double dy) =>
      _call('scroll', {'id': id, 'x': p.dx, 'y': p.dy, 'dx': dx, 'dy': dy});
  static Future<void> key(int id, int code, {int times = 1}) => _call('key', {'id': id, 'code': code, 'times': times});
  static Future<void> type(int id, String text) => _call('type', {'id': id, 'text': text});

  static Future<List<SharedFile>> pickFiles({required bool multiple, required List<String> mimeTypes}) async {
    final r = await _channel.invokeListMethod<Map<Object?, Object?>>('pickFiles', {
      'multiple': multiple,
      'types': mimeTypes,
    });
    return [
      for (final f in r ?? const <Map<Object?, Object?>>[])
        SharedFile(f['name']! as String, f['size']! as int, path: f['path']! as String),
    ];
  }

  /// Chuyển tệp vào Download, trả về content:// của tệp.
  static Future<String> saveToDownloads(String path, String name) async =>
      (await _channel.invokeMethod<String>('saveToDownloads', {'path': path, 'name': name}))!;

  static Future<bool> openFile(String uri) async => await _channel.invokeMethod<bool>('openFile', uri) ?? false;

  /// 1 = tăng, -1 = giảm, 0 = tắt / bật tiếng.
  static Future<void> volume(int direction) => _call('volume', direction);
}
