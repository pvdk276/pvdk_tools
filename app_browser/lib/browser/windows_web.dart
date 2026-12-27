import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_all_windows/webview_all_windows.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart' as w;
import 'package:window_manager/window_manager.dart';

import '../core/files.dart';
import '../core/native.dart';
import '../core/urls.dart';
import '../widgets/common.dart';
import '../widgets/window_frame.dart';
import 'ad_hosts.dart';
import 'private_mode.dart';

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
      await c._c.createSessionDataManager().clearAllWebsiteData();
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

  static Future<void> fullscreen(bool on) {
    windowFullscreen.value = on;
    return windowManager.setFullScreen(on);
  }

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) =>
      WindowsWebController();

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) =>
      _Delegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _Widget(params);
}

class WindowsWebController extends PlatformWebViewController {
  /// [profile]: kho dữ liệu riêng của space; null = kho chung.
  WindowsWebController({this.private = false, String? profile})
    : _c = WindowsWebViewController(
        WindowsWebViewControllerCreationParams(
          // Các tab riêng tư dùng chung một kho; WebView2 tự xóa khi tab cuối cùng đóng.
          sessionMode: private ? w.WebViewSessionMode.incognito : w.WebViewSessionMode.shared,
          profileName: profile,
        ),
      ),
      super.implementation(const PlatformWebViewControllerCreationParams()) {
    WindowsWeb._live.add(this);
  }

  final bool private;
  final WindowsWebViewController _c;
  String? _script;
  Future<void> _ads = Future.value();

  /// Phần chỉ có trên Windows; gọi trước khi tải trang đầu tiên.
  Future<void> setup({
    required void Function(String url) onNewWindow,
    required void Function(Future<void> Function()? exit) onFullscreen,
  }) async {
    await _applyAds();
    await _c.setNewWindowDelegate((r) async {
      final url = r.url?.toString() ?? '';
      // Cửa sổ trang tự bật (không do người dùng bấm) thì bỏ qua.
      if (r.isUserGesture == false) return r.reject();
      // Có trang mở cửa sổ trống trước, địa chỉ đăng nhập điền sau.
      if (url.isEmpty || url == 'about:blank' || isLogin(url)) return _openPopup(r);
      onNewWindow(url);
      await r.reject();
    });
    await _c.setFullscreenDelegate(
      w.WebViewFullscreenDelegate(onEnter: (r) => onFullscreen(r.exit), onExit: () => onFullscreen(null)),
    );
    await _c.setDownloadDelegate(_downloads());
  }

  Future<void> close() async {
    WindowsWeb._live.remove(this);
    await _c.closeWebViewSession();
  }

  /// Cửa sổ đăng nhập: vẫn nối với trang gốc (window.opener) và chung cookie với nó thì mới trả được kết quả về.
  static Future<void> _openPopup(w.WebViewNewWindowRequest<w.PlatformWebViewController> r) async {
    final nav = navigatorKey.currentState;
    final child = nav == null ? null : await r.createController();
    if (nav == null || child is! WindowsWebViewController) return r.reject();
    if (!nav.mounted) {
      unawaited(child.closeWebViewSession());
      return r.reject();
    }

    // Tên miền thật, để người dùng biết đang nhập mật khẩu ở đâu.
    final host = ValueNotifier('');
    late final DialogRoute<void> route;
    var closed = false;
    void close() {
      if (closed) return;
      closed = true;
      if (route.isActive) nav.removeRoute(route);
      unawaited(child.closeWebViewSession());
    }

    route = DialogRoute<void>(
      context: nav.context,
      barrierDismissible: false,
      builder: (c) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: 520,
          height: 680,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: ValueListenableBuilder(
                        valueListenable: host,
                        builder: (_, v, _) => Text(v, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    IconButton(tooltip: 'Đóng', onPressed: close, icon: const Icon(Icons.close_rounded)),
                  ],
                ),
              ),
              Expanded(child: WindowsWebViewWidget(WindowsWebViewWidgetCreationParams(controller: child)).build(c)),
            ],
          ),
        ),
      ),
    );
    try {
      final delegate = WindowsNavigationDelegate(const WindowsNavigationDelegateCreationParams());
      await delegate.setOnUrlChange((c) => host.value = Uri.tryParse(c.url ?? '')?.host ?? '');
      await child.setPlatformNavigationDelegate(delegate);
      await child.setJavaScriptMode(w.JavaScriptMode.unrestricted);
      // Trang tự đóng sau khi đăng nhập xong.
      await child.setOnWindowCloseRequested(close);
      await child.setNewWindowDelegate((n) async {
        final url = n.url;
        await n.reject();
        if (url != null && isWeb('$url')) await child.loadRequest(w.LoadRequestParams(uri: url));
      });
      if (!await r.attach(child)) return close();
    } catch (e) {
      debugPrint('WindowsWeb: $e');
      close();
      return r.reject();
    }
    if (!closed) unawaited(nav.push(route).whenComplete(close));
  }

  // ---- Tải tệp ----

  w.WebViewDownloadDelegate _downloads() {
    final names = <String, String>{};
    return w.WebViewDownloadDelegate(
      onDownloadRequest: (r) async {
        final name = safeFileName(
          r.suggestedFilename ??
              w.webViewDownloadSuggestedFilename(url: r.url, contentDisposition: r.contentDisposition),
        );
        final dir = private ? await PrivateFiles.folder() : await downloadFolder();
        final path = freeFile(dir, name).path.replaceAll('/', '\\');
        final saved = path.split('\\').last;
        names[r.id] = saved;
        private ? Native.onPrivateDownload?.call(saved, 'start') : Native.onDownload?.call(saved);
        return w.WebViewDownloadDecision.saveToFile(path);
      },
      onDownloadResult: (r) {
        final name = names.remove(r.id);
        if (name == null) return;
        final done = r.status == w.WebViewDownloadStatus.completed;
        if (private) {
          Native.onPrivateDownload?.call(name, done ? 'done' : 'failed');
        } else if (done) {
          toast('Đã tải xong $name');
        } else {
          Native.onDownload?.call(null);
        }
      },
    );
  }

  // ---- Chặn quảng cáo ----

  /// Đổi mức liên tục thì áp dụng lần lượt, không chồng lên nhau.
  Future<void> _applyAds() => _ads = _ads.then((_) => _setAds()).catchError((Object e) => debugPrint('WindowsWeb: $e'));

  Future<void> _setAds() async {
    final level = WindowsWeb._adLevel;
    final old = _script;
    _script = null;
    if (old != null) await _c.removeUserScript(old);
    final source = adScript(level);
    if (source != null) {
      _script = await _c.addUserScript(w.WebViewUserScript(source: source, forMainFrameOnly: false));
    }
    // Thư viện nhận tối đa 256 mẫu (mỗi máy chủ 2 mẫu); quá số đó nó bỏ cả danh sách.
    await _c.setContentRules(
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

  // ---- API của webview_flutter ----

  @override
  Future<void> loadRequest(LoadRequestParams params) =>
      _c.loadRequest(w.LoadRequestParams(uri: params.uri, headers: params.headers));
  @override
  Future<String?> currentUrl() => _c.currentUrl();
  @override
  Future<bool> canGoBack() => _c.canGoBack();
  @override
  Future<bool> canGoForward() => _c.canGoForward();
  @override
  Future<void> goBack() => _c.goBack();
  @override
  Future<void> goForward() => _c.goForward();
  @override
  Future<void> reload() => _c.reload();
  @override
  Future<String?> getTitle() => _c.getTitle();
  @override
  Future<void> runJavaScript(String javaScript) => _c.runJavaScript(javaScript);
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) => _c.runJavaScriptReturningResult(javaScript);
  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) => _c.setJavaScriptMode(
    javaScriptMode == JavaScriptMode.disabled ? w.JavaScriptMode.disabled : w.JavaScriptMode.unrestricted,
  );

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) => _c.addJavaScriptChannel(
    w.JavaScriptChannelParams(
      name: javaScriptChannelParams.name,
      onMessageReceived: (m) => javaScriptChannelParams.onMessageReceived(JavaScriptMessage(message: m.message)),
    ),
  );

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) =>
      _c.setPlatformNavigationDelegate((handler as _Delegate)._d);

  @override
  Future<void> setOnScrollPositionChange(void Function(ScrollPositionChange change)? onScrollPositionChange) =>
      _c.setOnScrollPositionChange(
        onScrollPositionChange == null ? null : (p) => onScrollPositionChange(ScrollPositionChange(p.x, p.y)),
      );

  @override
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(JavaScriptAlertDialogRequest request) onJavaScriptAlertDialog,
  ) => _c.setOnJavaScriptAlertDialog(
    (r) => onJavaScriptAlertDialog(JavaScriptAlertDialogRequest(message: r.message, url: r.url)),
  );

  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest request) onJavaScriptConfirmDialog,
  ) => _c.setOnJavaScriptConfirmDialog(
    (r) => onJavaScriptConfirmDialog(JavaScriptConfirmDialogRequest(message: r.message, url: r.url)),
  );

  @override
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(JavaScriptTextInputDialogRequest request) onJavaScriptTextInputDialog,
  ) => _c.setOnJavaScriptTextInputDialog(
    (r) => onJavaScriptTextInputDialog(
      JavaScriptTextInputDialogRequest(message: r.message, url: r.url, defaultText: r.defaultText),
    ),
  );
}

class _Delegate extends PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();

  final _d = WindowsNavigationDelegate(const WindowsNavigationDelegateCreationParams());

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) =>
      _d.setOnNavigationRequest((r) async {
        final d = await onNavigationRequest(NavigationRequest(url: r.url, isMainFrame: r.isMainFrame));
        return d == NavigationDecision.navigate ? w.NavigationDecision.navigate : w.NavigationDecision.prevent;
      });
  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) => _d.setOnPageStarted(onPageStarted);
  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) => _d.setOnPageFinished(onPageFinished);
  @override
  Future<void> setOnProgress(ProgressCallback onProgress) => _d.setOnProgress(onProgress);
  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) =>
      _d.setOnUrlChange((c) => onUrlChange(UrlChange(url: c.url)));

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) => _d.setOnWebResourceError((e) {
    // Người dùng chuyển trang giữa chừng hoặc liên kết hóa ra là tệp tải về: không phải lỗi.
    if (const {
      'WebErrorStatusOperationCanceled',
      'WebErrorStatusConnectionAborted',
      'WebErrorStatusUnknown',
    }.contains(e.description)) {
      return;
    }
    onWebResourceError(
      WebResourceError(
        errorCode: e.errorCode,
        description: switch (e.errorType) {
          w.WebResourceErrorType.hostLookup => 'Không tìm thấy trang này',
          w.WebResourceErrorType.timeout => 'Trang phản hồi quá lâu',
          w.WebResourceErrorType.connect || w.WebResourceErrorType.io => 'Không kết nối được',
          w.WebResourceErrorType.failedSslHandshake => 'Chứng chỉ bảo mật của trang không hợp lệ',
          _ => e.description,
        },
        isForMainFrame: e.isForMainFrame,
        url: e.url,
      ),
    );
  });
}

class _Widget extends PlatformWebViewWidget {
  _Widget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => WindowsWebViewWidget(
    WindowsWebViewWidgetCreationParams(controller: (params.controller as WindowsWebController)._c),
  ).build(context);
}

/// Mở Explorer và chọn sẵn tệp. Không chạy thẳng tệp: tệp nhận từ máy khác có thể là chương trình.
Future<bool> showInExplorer(String path) async {
  if (!File(path).existsSync()) return false;
  await Process.start('explorer.exe', ['/select,', path.replaceAll('/', '\\')]);
  return true;
}
