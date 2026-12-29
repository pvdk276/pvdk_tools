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
import 'desktop_web.dart';
import 'linux_web.dart';
import 'mac_web.dart';
import 'password_filler.dart';
import 'private_mode.dart';
import 'space_store.dart';
import 'windows_web.dart';

/// Một tab trình duyệt. Android / Android TV chạy Chromium (Android System WebView);
/// Windows chạy WebView2 (cũng là Chromium); iOS, macOS, Linux chạy WebKit (trên iOS Apple không cho app dùng nhân Chromium).
class WebTab extends ChangeNotifier {
  WebTab({String? url, this.title = '', this.desktop = false, this.profile, this.space = '', this.embedded = false})
    : _pendingUrl = url,
      url = url ?? '',
      home = url == null;

  static int _nextId = 0;
  final int id = _nextId++;

  /// Kho dữ liệu riêng của tab riêng tư; null = tab thường.
  final String? profile;
  bool get private => profile != null;

  /// Space chứa tab này, xem Spaces; rỗng = space Chung.
  final String space;

  /// Trang trong widget ở trang bắt đầu, không phải tab: không ghi lịch sử, không đổi giao diện cả cửa sổ.
  final bool embedded;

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

  /// Màu nền ở đáy trang đang xem; vùng quanh thanh công cụ tô theo màu này để liền với trang.
  Color? pageColor;
  Timer? _colorTimer;

  /// Video đang toàn màn hình.
  Widget? fullscreen;
  VoidCallback? _exitFullscreen;

  /// Windows, Linux: trang tự vẽ toàn màn hình, app chỉ cần ẩn thanh công cụ.
  bool immersive = false;

  /// Trang muốn mở cửa sổ mới (máy tính).
  static void Function(String url, bool private)? onNewTab;

  /// Lưu và tự điền mật khẩu.
  late final passwords = PasswordFiller(this);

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
    if (Platform.isWindows) {
      final c = WebViewController.fromPlatform(
        WindowsWebController(private: private, profile: space.isEmpty ? null : SpaceStore.profile(space)),
      );
      unawaited(_setup(c));
      return c;
    }
    if (Platform.isLinux) {
      final c = WebViewController.fromPlatform(LinuxWebController());
      unawaited(_setup(c));
      return c;
    }
    // Phải ngay trước khi tạo tab, xem SpaceStore.swift.
    if (space.isNotEmpty && SpaceStore.isWebKit) SpaceStore.prepare(space);
    final c = WebViewController.fromPlatformCreationParams(
      Platform.isIOS || Platform.isMacOS
          ? WebKitWebViewControllerCreationParams(
              allowsInlineMediaPlayback: true,
              mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
              // macOS mặc định cho trang tự bật cửa sổ; chỉ cho khi người dùng bấm.
              javaScriptCanOpenWindowsAutomatically: Platform.isMacOS ? false : null,
              // Dấu hiệu để gắn kho dữ liệu riêng của tab riêng tư (PrivateWindow.swift) hoặc của space.
              limitsNavigationsToAppBoundDomains: Platform.isMacOS && private || space.isNotEmpty,
            )
          : const PlatformWebViewControllerCreationParams(),
    );
    unawaited(_setup(c));
    return c;
  }

  Future<void> _setup(WebViewController c) async {
    // Phải tách kho dữ liệu trước mọi thao tác khác; không tách được thì không tải gì, tránh dùng cookie của tab thường.
    final p = c.platform;
    if (private && p is AndroidWebViewController && !await Native.usePrivate(p.webViewIdentifier, profile!)) {
      return _setupFailed();
    }
    // Linux: chưa tách kho dữ liệu cho tab riêng tư.
    if (private && p is LinuxWebController) return _setupFailed();
    if (space.isNotEmpty && !await _useSpace(p)) return _setupFailed();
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
          passwords.onStarted();
          _setUrl(u);
        },
        onProgress: (p) {
          progress = p;
          loading = p < 100;
          _notify();
          _sampleColor();
        },
        onPageFinished: (u) {
          loading = false;
          _setUrl(u);
          onLoaded?.call();
          _watchPage();
        },
        onUrlChange: (u) {
          if (u.url != null) _setUrl(u.url!);
        },
        onWebResourceError: (e) {
          // -999: iOS báo hủy khi chuyển trang giữa chừng.
          if (e.isForMainFrame != true || e.errorCode == -999) return;
          loading = false;
          // 102: WebKit dừng tải trang vì liên kết hóa ra là tệp tải về.
          if (Platform.isMacOS && e.errorCode == 102) return _notify();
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
    if (!Native.isDesktop) {
      await c.setOnScrollPositionChange(_onScroll);
    } else if (!embedded) {
      await c.addJavaScriptChannel('KPScroll', onMessageReceived: (m) => _onPageScroll(m.message));
    }
    if (onInput != null) {
      await c.addJavaScriptChannel('KPInput', onMessageReceived: (m) => onInput?.call(m.message));
    }
    if (PasswordFiller.enabled) {
      await c.addJavaScriptChannel(PasswordFiller.channel, onMessageReceived: (m) => passwords.onMessage(m.message));
    }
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
      if (Platform.isMacOS) {
        final folder = private ? (await PrivateFiles.folder()).path : null;
        if (!await MacWeb.attach(p.webViewIdentifier, privateFolder: folder) && private) return _setupFailed();
      } else {
        await Native.attachPopups(p.webViewIdentifier);
      }
    }
    if (p is AndroidWebViewController) {
      await Native.attachMedia(p.webViewIdentifier, tvMediaScript);
    }
    if (p is DesktopWebController) {
      await p.setup(onNewWindow: (u) => isWeb(u) ? onNewTab?.call(u, private) : null, onFullscreen: _onImmersive);
    }
    await _applyUserAgent(c);
    final first = _pendingUrl;
    _pendingUrl = null;
    _ready = true;
    if (first != null && !_disposed) await c.loadRequest(Uri.parse(first));
  }

  /// Tab trong space phải có kho cookie riêng; không được thì không tải gì.
  Future<bool> _useSpace(Object p) async => switch (p) {
    AndroidWebViewController() => await Native.usePrivate(p.webViewIdentifier, SpaceStore.profile(space)),
    WebKitWebViewController() => await SpaceStore.check(p.webViewIdentifier, space),
    _ => await SpaceStore.supported(),
  };

  bool _broken = false;

  void _setupFailed() {
    _broken = true;
    loading = false;
    error = private ? 'WebView trên máy này không hỗ trợ chế độ riêng tư' : SpaceStore.requirement;
    _notify();
  }

  void _onScroll(ScrollPositionChange p) {
    final d = p.y - _lastY;
    if (d.abs() < 12) return;
    _lastY = p.y;
    _scrolled(p.y, d);
  }

  /// [y]: vị trí hiện tại, [d]: vừa cuộn bao nhiêu (dương = xuống).
  void _scrolled(double y, double d) {
    _sampleColor();
    // Đổi cỡ thanh làm đổi chiều cao trang, ở cuối trang vị trí cuộn bị kéo lại: không coi là người dùng cuộn.
    if (DateTime.now().difference(_barChanged) < const Duration(milliseconds: 400)) return;
    final r = d > 0 && y > 80;
    if (r == reading) return;
    // Đang gõ địa chỉ mà cuộn trang: thu gọn sẽ mất ô đang gõ.
    if (r && Native.isDesktop && FocusManager.instance.primaryFocus?.context?.widget is EditableText) return;
    reading = r;
    _barChanged = DateTime.now();
    _notify();
  }

  /// Hiện lại đầy đủ thanh công cụ đang thu gọn.
  void expandBar() {
    if (!reading) return;
    reading = false;
    _barChanged = DateTime.now();
    _notify();
  }

  /// Máy tính: trang tự báo khi cuộn, dạng "vị trí,độ dời". macOS không có cách nào khác, và nhiều trang (thư, chat AI)
  /// cuộn trong khung bên trong chứ không cuộn cả trang.
  void _onPageScroll(String message) {
    final v = message.split(',').map(double.tryParse).toList();
    if (v case [final double y, final double d] when !home) _scrolled(y, d);
  }

  /// Bỏ qua khung nhỏ (menu, danh sách bên cạnh) và trang quá ngắn. Giới hạn vị trí để đoạn nảy lại ở cuối trang trên macOS
  /// không bị coi là cuộn lên.
  static const _scrollJs = '''
(function(){if(window!==window.top||window.__kpScroll||!window.KPScroll)return;window.__kpScroll=true;
var last=new WeakMap();
addEventListener('scroll',function(e){
var root=document.scrollingElement,t=e.target===document?root:e.target;
if(!t||!t.clientHeight||(t!==root&&(t.clientHeight<innerHeight*.6||t.clientWidth<innerWidth*.5)))return;
var max=t.scrollHeight-t.clientHeight,y=Math.max(0,Math.min(max,t.scrollTop)),p=last.get(t);
if(p===undefined){last.set(t,y);return}
var d=y-p;if(Math.abs(d)<12)return;
last.set(t,y);
if(d>0&&max<200)return;
KPScroll.postMessage(y+','+d)},{capture:true,passive:true})})()''';

  /// Gắn mã theo dõi vào trang; chạy lại nhiều lần không sao.
  void _watchPage() {
    passwords.attach();
    if (Native.isDesktop && !embedded && !home) unawaited(runJs(_scrollJs));
  }

  void _onImmersive(Future<void> Function()? exit) {
    immersive = exit != null;
    _exitFullscreen = exit;
    if (embedded) return;
    unawaited(setWindowFullscreen(immersive));
    _notify();
  }

  bool _ready = false;

  /// Bỏ dấu hiệu "WebView nhúng" (một số trang chặn đăng nhập hoặc trả bản rút gọn); chế độ máy tính dùng UA desktop.
  Future<void> _applyUserAgent(WebViewController c) async {
    await _setUserAgent(c);
    if (Native.isDesktop || Native.isTv) return;
    final id = switch (c.platform) {
      AndroidWebViewController p => p.webViewIdentifier,
      WebKitWebViewController p => p.webViewIdentifier,
      _ => null,
    };
    if (id != null) await Native.desktopSite(id, desktop);
  }

  Future<void> _setUserAgent(WebViewController c) async {
    // WebView2 đã nhận là Edge, WebKitGTK là Safari trên máy tính.
    if (Platform.isWindows || Platform.isLinux) return;
    if (Platform.isIOS || Platform.isMacOS) {
      // Tên mặc định thiếu phần Safari, một số trang (đăng nhập Google) coi là trình duyệt lạ.
      const mac =
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';
      if (desktop || Platform.isMacOS) return c.setUserAgent(mac);
      await c.setUserAgent(null);
      final ua = await c.getUserAgent() ?? '';
      final v = RegExp(r' OS (\d+)_(\d+)').firstMatch(ua);
      // iPad tự nhận là máy Mac.
      if (v == null || !ua.contains(' Mobile/')) return c.setUserAgent(ua.contains('Macintosh') ? mac : null);
      if (ua.contains('Safari/')) return;
      return c.setUserAgent('${ua.replaceFirst(' Mobile/', ' Version/${v[1]}.${v[2]} Mobile/')} Safari/604.1');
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

  /// Gộp nhiều lần gọi (đang cuộn, đang tải) thành tối đa 4 lần mỗi giây.
  void _sampleColor() {
    if (Native.isTv || embedded || home || _disposed || (_colorTimer?.isActive ?? false)) return;
    _colorTimer = Timer(const Duration(milliseconds: 250), _readColor);
  }

  /// Nền đặc gần nhất tại mép dưới bên trái trang (tránh nút ở giữa). Vẽ thử lên canvas để đọc được mọi kiểu màu CSS.
  static const _colorJs = '''
(function(){try{
var g=document.createElement('canvas');g.width=g.height=1;g=g.getContext('2d',{willReadFrequently:true});
var e=document.elementFromPoint(3,innerHeight-3)||document.body;
for(;e;e=e.parentElement||(e.getRootNode()||{}).host){
g.clearRect(0,0,1,1);g.fillStyle=getComputedStyle(e).backgroundColor;g.fillRect(0,0,1,1);
var d=g.getImageData(0,0,1,1).data;if(d[3]>229)return d[0]*65536+d[1]*256+d[2]}
var b=document.body&&getComputedStyle(document.body).backgroundColor;
g.fillStyle='#fff';g.fillRect(0,0,1,1);if(b){g.fillStyle=b;g.fillRect(0,0,1,1)}
d=g.getImageData(0,0,1,1).data;return d[0]*65536+d[1]*256+d[2]
}catch(x){return -1}})()''';

  Future<void> _readColor() async {
    final c = _controller;
    if (c == null || _disposed || home) return;
    try {
      final v = await c.runJavaScriptReturningResult(_colorJs);
      final rgb = v is num ? v.toInt() : int.tryParse('$v') ?? -1;
      if (rgb < 0 || _disposed || home) return;
      final color = Color(0xFF000000 | rgb);
      if (color == pageColor) return;
      pageColor = color;
      _notify();
    } catch (_) {
      // Trang đang chuyển: giữ màu cũ.
    }
  }

  Future<void> _refreshInfo() async {
    _sampleColor();
    // Trang tải chậm: theo dõi ngay, không đợi tải xong.
    _watchPage();
    final c = _controller;
    if (c == null || _disposed) return;
    title = await c.getTitle() ?? '';
    canBack = await c.canGoBack();
    canForward = await c.canGoForward();
    if (_disposed || home) return;
    if (!private && !embedded && !loading && error == null) History.of(space).add(url, title);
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
    if (_broken) return _setupFailed();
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
    if (fullscreen != null || immersive) {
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
    pageColor = null;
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
    _colorTimer?.cancel();
    passwords.dispose();
    if (immersive && !embedded) unawaited(setWindowFullscreen(false));
    if (_controller?.platform case final DesktopWebController p) {
      unawaited(p.close());
      super.dispose();
      return;
    }
    // Ngừng tiếng / tải mạng ngay, không đợi bộ nhớ được thu hồi.
    if (_ready) unawaited(_controller?.loadRequest(Uri.parse('about:blank')));
    super.dispose();
  }
}
