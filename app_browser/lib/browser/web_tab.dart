import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../core/files.dart';
import '../core/native.dart';
import '../core/urls.dart';
import '../remote/tv_media_script.dart';
import '../widgets/common.dart';
import 'bookmarks.dart';
import 'private_mode.dart';

/// Một tab trình duyệt. Android / Android TV chạy Chromium (Android System WebView);
/// iOS chạy WebKit vì Apple không cho app dùng nhân Chromium.
class WebTab extends ChangeNotifier {
  WebTab({String? url, this.title = '', this.desktop = false, this.profile})
    : _pendingUrl = url,
      url = url ?? '',
      home = url == null;

  static int _nextId = 0;
  final int id = _nextId++;

  /// Kho dữ liệu riêng của tab riêng tư; null = tab thường.
  final String? profile;
  bool get private => profile != null;

  String url;
  String title;

  /// Đang hiện trang bắt đầu của app thay vì trang web.
  bool home;
  bool desktop;
  bool loading = false;
  int progress = 0;
  String? error;
  bool canBack = false;
  bool canForward = false;

  /// Người dùng đang cuộn xuống đọc: thu gọn thanh công cụ.
  bool reading = false;

  /// Video đang toàn màn hình.
  Widget? fullscreen;
  VoidCallback? _exitFullscreen;

  /// TV: ô nhập đang được chọn trên trang (JSON), null khi rời ô.
  void Function(String json)? onInput;
  VoidCallback? onLoaded;
  VoidCallback? onStarted;

  /// TV: có cho trang tự chuyển sang địa chỉ này không.
  Future<bool> Function(String url)? guard;
  DateTime _asked = DateTime(2000);

  String? _pendingUrl;
  WebViewController? _controller;
  Timer? _refresh;
  double _lastY = 0;
  DateTime _barChanged = DateTime(2000);
  bool _disposed = false;

  String get label => home ? 'Trang bắt đầu' : (title.isEmpty ? hostOf(url) : title);

  /// Tạo khi tab được mở lần đầu: khôi phục nhiều tab cũ không tải hết cùng lúc.
  WebViewController get controller => _controller ??= _create();

  int? get nativeId {
    final p = _controller?.platform;
    return p is AndroidWebViewController ? p.webViewIdentifier : null;
  }

  WebViewController _create() {
    final c = WebViewController.fromPlatformCreationParams(
      Platform.isIOS
          ? WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
              mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
            )
          : const PlatformWebViewControllerCreationParams(),
    );
    unawaited(_setup(c));
    return c;
  }

  Future<void> _setup(WebViewController c) async {
    // Phải tách kho dữ liệu trước mọi thao tác khác; không tách được thì không tải gì, tránh dùng cookie của tab thường.
    if (private && !await Native.usePrivate((c.platform as AndroidWebViewController).webViewIdentifier, profile!)) {
      loading = false;
      error = 'WebView trên máy này không hỗ trợ chế độ riêng tư';
      _notify();
      return;
    }
    await c.setJavaScriptMode(JavaScriptMode.unrestricted);
    await c.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: _onNavigate,
        onPageStarted: (u) {
          loading = true;
          error = null;
          reading = false;
          _lastY = 0;
          onStarted?.call();
          _setUrl(u);
        },
        onProgress: (p) {
          progress = p;
          loading = p < 100;
          _notify();
        },
        onPageFinished: (u) {
          loading = false;
          _setUrl(u);
          onLoaded?.call();
        },
        onUrlChange: (u) {
          if (u.url != null) _setUrl(u.url!);
        },
        onWebResourceError: (e) {
          // -999: iOS báo hủy khi chuyển trang giữa chừng.
          if (e.isForMainFrame != true || e.errorCode == -999) return;
          loading = false;
          error = e.description;
          _notify();
        },
      ),
    );
    await c.setOnJavaScriptAlertDialog((r) async => toast(clip(r.message, 500)));
    await c.setOnJavaScriptConfirmDialog((r) => confirmDialog(hostOf(r.url), clip(r.message, 1000)));
    await c.setOnJavaScriptTextInputDialog(
      (r) async => await promptDialog(clip(r.message, 500), initial: r.defaultText ?? '') ?? '',
    );
    await c.setOnScrollPositionChange((p) {
      final d = p.y - _lastY;
      if (d.abs() < 12) return;
      _lastY = p.y;
      // Đổi cỡ thanh làm đổi chiều cao trang, ở cuối trang vị trí cuộn bị kéo lại: không coi là người dùng cuộn.
      if (DateTime.now().difference(_barChanged) < const Duration(milliseconds: 400)) return;
      final r = d > 0 && p.y > 80;
      if (r == reading) return;
      reading = r;
      _barChanged = DateTime.now();
      _notify();
    });
    if (onInput != null) {
      await c.addJavaScriptChannel('KPInput', onMessageReceived: (m) => onInput?.call(m.message));
    }
    final p = c.platform;
    if (p is AndroidWebViewController) {
      await p.setMediaPlaybackRequiresUserGesture(!Native.isTv);
      await p.setOnShowFileSelector(_pickFiles);
      await p.setCustomWidgetCallbacks(
        onShowCustomWidget: (widget, onHidden) {
          fullscreen = widget;
          _exitFullscreen = onHidden;
          _notify();
        },
        onHideCustomWidget: () {
          fullscreen = null;
          _exitFullscreen = null;
          _notify();
        },
      );
      await Native.attach(p.webViewIdentifier, privateFolder: private ? (await PrivateFiles.folder()).path : null);
    } else if (p is WebKitWebViewController) {
      await p.setAllowsBackForwardNavigationGestures(true);
    }
    if (p is AndroidWebViewController) {
      await Native.attachMedia(p.webViewIdentifier, tvMediaScript);
    }
    await _applyUserAgent(c);
    final first = _pendingUrl;
    _pendingUrl = null;
    _ready = true;
    if (first != null && !_disposed) await c.loadRequest(Uri.parse(first));
  }

  bool _ready = false;

  /// Bỏ dấu hiệu "WebView nhúng" (một số trang chặn đăng nhập hoặc trả bản rút gọn); chế độ máy tính dùng UA desktop.
  Future<void> _applyUserAgent(WebViewController c) async {
    if (Platform.isIOS) {
      await c.setUserAgent(
        desktop
            ? 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15'
            : null,
      );
      return;
    }
    await c.setUserAgent(null);
    final ua = await c.getUserAgent() ?? '';
    final chrome = RegExp(r'Chrome/[\d.]+').stringMatch(ua) ?? 'Chrome/140.0.0.0';
    await c.setUserAgent(
      desktop
          ? 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) $chrome Safari/537.36'
          : ua.replaceFirst('; wv', '').replaceFirst(RegExp(r'Version/[\d.]+ '), ''),
    );
  }

  Future<NavigationDecision> _onNavigate(NavigationRequest r) async {
    final uri = Uri.tryParse(r.url);
    if (uri == null) return NavigationDecision.prevent;
    if (const {'http', 'https', 'about', 'data', 'blob'}.contains(uri.scheme)) {
      // Người dùng vừa mở địa chỉ này: để yên cho các bước chuyển hướng của nó.
      final check = guard != null && r.isMainFrame && DateTime.now().difference(_asked) > const Duration(seconds: 10);
      if (check && isWeb(r.url) && !await guard!(r.url)) return NavigationDecision.prevent;
      return NavigationDecision.navigate;
    }
    if (const {'javascript', 'file', 'content'}.contains(uri.scheme) || Native.isTv) {
      return NavigationDecision.prevent;
    }
    if (uri.scheme == 'intent') {
      final m = RegExp(r'S\.browser_fallback_url=([^;]+)').firstMatch(r.url);
      final fallback = m == null ? null : Uri.decodeComponent(m[1]!);
      if (fallback != null && isWeb(fallback)) unawaited(load(fallback));
      return NavigationDecision.prevent;
    }
    unawaited(_openExternal(uri));
    return NavigationDecision.prevent;
  }

  Future<void> _openExternal(Uri uri) async {
    if (!await confirmDialog('Mở ứng dụng khác?', '${hostOf(url)} muốn mở liên kết ${uri.scheme}:', ok: 'Mở')) {
      return;
    }
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Không có app nào nhận.
    }
    toast('Không có ứng dụng nào mở được liên kết này');
  }

  Future<List<String>> _pickFiles(FileSelectorParams p) async {
    try {
      final files = await pickFiles(
        multiple: p.mode == FileSelectorMode.openMultiple,
        mimeTypes: p.acceptTypes.where((t) => t.contains('/')).toList(),
      );
      return [for (final f in files) Uri.file(f.path!).toString()];
    } catch (_) {
      toast('Không mở được trình chọn tệp');
      return const [];
    }
  }

  void _setUrl(String u) {
    // Trang bắt đầu đang hiện: bỏ qua thông báo muộn của trang cũ.
    if (home) return;
    if (isWeb(u)) url = u;
    _notify();
    _refresh?.cancel();
    _refresh = Timer(const Duration(milliseconds: 600), _refreshInfo);
  }

  Future<void> _refreshInfo() async {
    final c = _controller;
    if (c == null || _disposed) return;
    title = await c.getTitle() ?? '';
    canBack = await c.canGoBack();
    canForward = await c.canGoForward();
    if (_disposed || home) return;
    if (!private && !loading && error == null) History.instance.add(url, title);
    _notify();
  }

  Future<void> load(String u) async {
    if (!isWeb(u)) return;
    _asked = DateTime.now();
    home = false;
    url = u;
    title = '';
    error = null;
    loading = true;
    progress = 0;
    _notify();
    if (!_ready) {
      _pendingUrl = u;
      controller;
      return;
    }
    await controller.loadRequest(Uri.parse(u));
  }

  Future<void> reload() async {
    if (home) return;
    // Lần tải đầu bị lỗi thì WebView chưa có trang để tải lại.
    if (error != null) return load(url);
    await controller.reload();
  }

  /// Lùi một bước: thoát toàn màn hình → trang trước → trang bắt đầu. Trả false nếu đã ở trang bắt đầu.
  Future<bool> back() async {
    if (fullscreen != null) {
      exitFullscreen();
      return true;
    }
    if (home) return false;
    if (await controller.canGoBack()) {
      await controller.goBack();
    } else {
      await goHome();
    }
    return true;
  }

  Future<void> forward() async {
    if (!home && await controller.canGoForward()) await controller.goForward();
  }

  Future<void> goHome() async {
    exitFullscreen();
    home = true;
    loading = false;
    error = null;
    reading = false;
    _notify();
    await pauseMedia();
  }

  void exitFullscreen() => _exitFullscreen?.call();

  Future<void> setDesktop(bool v) async {
    desktop = v;
    _notify();
    if (_controller == null || !_ready) return;
    await _applyUserAgent(controller);
    await reload();
  }

  Future<void> pauseMedia() async {
    if (_controller == null) return;
    await runJs("document.querySelectorAll('video,audio').forEach(function(m){m.pause()})");
  }

  Future<void> runJs(String js) async {
    try {
      await controller.runJavaScript(js);
    } catch (_) {
      // Trang đang chuyển hoặc chặn script.
    }
  }

  /// Chạy biểu thức JS trả về true / false.
  Future<bool> askJs(String js) async {
    try {
      final r = await controller.runJavaScriptReturningResult(js);
      return r == true || r == 1 || r == 'true';
    } catch (_) {
      return false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _refresh?.cancel();
    // Ngừng tiếng / tải mạng ngay, không đợi bộ nhớ được thu hồi.
    if (_ready) unawaited(_controller?.loadRequest(Uri.parse('about:blank')));
    super.dispose();
  }
}
