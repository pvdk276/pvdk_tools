import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart' as w;
import 'package:window_manager/window_manager.dart';

import '../core/native.dart';
import 'ad_hosts.dart';
import 'desktop_web.dart';

/// Windows: trang web chạy bằng WebView2 (nhân Chromium của Edge). webview_flutter không có bản Windows nên lớp này
/// nối API của nó sang webview_all_windows; phần còn lại của app dùng chung mã với điện thoại.
class WindowsWeb extends WebViewPlatform {
  static final _live = <WindowsWebController>{};
  static int _adLevel = 0;

  /// Gọi một lần lúc mở app, trước khi tạo trang đầu tiên.
  static Future<void> init() async {
    WebViewPlatform.instance = WindowsWeb();
    await windowManager.ensureInitialized();
    await windowManager.setTitle(Native.privateWindow ? 'KP Browser – Riêng tư' : 'KP Browser');
    // Không nằm đè khít lên cửa sổ chính.
    if (Native.privateWindow) await windowManager.center();
    await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
    await windowManager.setMinimumSize(const Size(420, 560));
    try {
      // Mặc định WebView2 ghi dữ liệu cạnh tệp exe, nơi thường không có quyền ghi.
      await WindowsWebViewController.ensureEnvironment(
        userDataPath: '${(await getApplicationSupportDirectory()).path}\\webview',
      );
    } catch (e) {
      // Máy chưa có WebView2: khung trang web tự hiện nút cài đặt.
      debugPrint('WindowsWeb: $e');
    }
  }

  static Future<bool> privateSupported() async {
    final c = await WindowsWebViewPlatform().getSessionCapabilities();
    return c.supports(w.WebViewSessionMode.incognito);
  }

  /// Mức chặn quảng cáo 0–3, xem Settings.adLevels.
  static Future<void> setAdLevel(int level) async {
    _adLevel = level;
    for (final c in _live.toList()) {
      await c._applyAds();
    }
  }

  static Future<void> clearData() =>
      WindowsWebViewDataManager(const WindowsWebViewDataManagerCreationParams()).clearAllWebsiteData();

  /// Xóa dữ liệu của một space.
  static Future<void> clearProfile(String name) async {
    final c = WindowsWebController(profile: name);
    try {
      await c.c.createSessionDataManager().clearAllWebsiteData();
    } finally {
      await c.close();
    }
  }

  static Future<void> sweepProfiles(List<String> keep) async {
    final manager = WindowsWebViewPlatform().createPlatformWebViewProfileManager();
    for (final p in await manager.listProfiles() ?? const <w.WebViewProfileInfo>[]) {
      if (p.name.startsWith('space-') && !p.deletionPending && !keep.contains(p.name)) {
        await manager.requestDeletion(p.name);
      }
    }
  }

  /// Cửa sổ riêng tư là một tiến trình khác của app; WebView2 cho hai tiến trình dùng chung thư mục dữ liệu, tab ẩn danh
  /// không ghi gì vào đó.
  static Future<void> openPrivateWindow() =>
      Process.start(Platform.resolvedExecutable, ['--private'], mode: ProcessStartMode.detached);

  static Future<void> closeWindow() => windowManager.close();

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      WindowsWebController();

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) =>
      DesktopNavigationDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _Widget(params);
}

class WindowsWebController extends DesktopWebController {
  /// [profile]: kho dữ liệu riêng của space; null = kho chung.
  WindowsWebController({super.private, String? profile})
    : super(
        WindowsWebViewController(
          WindowsWebViewControllerCreationParams(
            // Các tab riêng tư dùng chung một kho; WebView2 tự xóa khi tab cuối cùng đóng.
            sessionMode: private ? w.WebViewSessionMode.incognito : w.WebViewSessionMode.shared,
            profileName: profile,
          ),
        ),
      ) {
    WindowsWeb._live.add(this);
  }

  String? _script;
  Future<void> _ads = Future.value();

  @override
  Future<void> setup({
    required void Function(String url) onNewWindow,
    required void Function(Future<void> Function()? exit) onFullscreen,
  }) async {
    await _applyAds();
    await super.setup(onNewWindow: onNewWindow, onFullscreen: onFullscreen);
  }

  @override
  Future<void> close() {
    WindowsWeb._live.remove(this);
    return super.close();
  }

  // ---- Chặn quảng cáo ----

  /// Đổi mức liên tục thì áp dụng lần lượt, không chồng lên nhau.
  Future<void> _applyAds() => _ads = _ads.then((_) => _setAds()).catchError((Object e) => debugPrint('WindowsWeb: $e'));

  Future<void> _setAds() async {
    final level = WindowsWeb._adLevel;
    final old = _script;
    _script = null;
    if (old != null) await c.removeUserScript(old);
    final source = adScript(level);
    if (source != null) {
      _script = await c.addUserScript(w.WebViewUserScript(source: source, forMainFrameOnly: false));
    }
    // Thư viện nhận tối đa 256 mẫu (mỗi máy chủ 2 mẫu); quá số đó nó bỏ cả danh sách.
    await c.setContentRules(
      [
        for (final host in blockedHosts(level))
          for (final pattern in ['*://$host/*', '*://*.$host/*'])
            w.WebViewContentRule(
              urlPattern: pattern,
              resourceTypes: const {
                w.WebViewNetworkResourceType.image,
                w.WebViewNetworkResourceType.styleSheet,
                w.WebViewNetworkResourceType.script,
                w.WebViewNetworkResourceType.font,
                w.WebViewNetworkResourceType.media,
                w.WebViewNetworkResourceType.raw,
                w.WebViewNetworkResourceType.ping,
                w.WebViewNetworkResourceType.other,
              },
            ),
      ].take(256).toList(),
    );
  }
}

class _Widget extends PlatformWebViewWidget {
  _Widget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => WindowsWebViewWidget(
    WindowsWebViewWidgetCreationParams(controller: (params.controller as WindowsWebController).c),
  ).build(context);
}

/// Mở Explorer và chọn sẵn tệp. Không chạy thẳng tệp: tệp nhận từ máy khác có thể là chương trình.
Future<bool> showInExplorer(String path) async {
  if (!File(path).existsSync()) return false;
  await Process.start('explorer.exe', ['/select,', path.replaceAll('/', '\\')]);
  return true;
}
