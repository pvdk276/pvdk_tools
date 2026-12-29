import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:webview_platform_interface/webview_platform_interface.dart' as w;
import 'package:window_manager/window_manager.dart';

import '../core/files.dart';
import '../core/native.dart';
import '../core/urls.dart';
import '../widgets/common.dart';
import '../widgets/window_frame.dart';
import 'private_mode.dart';

/// Video toàn màn hình: cả cửa sổ phủ kín màn hình.
Future<void> setWindowFullscreen(bool on) {
  windowFullscreen.value = on;
  return windowManager.setFullScreen(on);
}

/// Phần chung của Windows và Linux: nối API của webview_flutter sang bộ webview_all, kèm cửa sổ đăng nhập, tải tệp và
/// toàn màn hình.
class DesktopWebController extends PlatformWebViewController {
  DesktopWebController(this.c, {this.private = false})
    : super.implementation(const PlatformWebViewControllerCreationParams());

  final w.PlatformWebViewController c;
  final bool private;

  /// Phần webview_flutter không có; gọi trước khi tải trang đầu tiên.
  Future<void> setup({
    required void Function(String url) onNewWindow,
    required void Function(Future<void> Function()? exit) onFullscreen,
  }) async {
    await c.setNewWindowDelegate((r) async {
      final url = r.url?.toString() ?? '';
      // Cửa sổ trang tự bật (không do người dùng bấm) thì bỏ qua.
      if (r.isUserGesture == false) return r.reject();
      // Có trang mở cửa sổ trống trước, địa chỉ đăng nhập điền sau.
      if (url.isEmpty || url == 'about:blank' || isLogin(url)) return _openPopup(r);
      onNewWindow(url);
      await r.reject();
    });
    await c.setFullscreenDelegate(
      w.WebViewFullscreenDelegate(onEnter: (r) => onFullscreen(r.exit), onExit: () => onFullscreen(null)),
    );
    await c.setDownloadDelegate(_downloads());
  }

  Future<void> close() => c.closeWebViewSession();

  /// Cửa sổ đăng nhập: vẫn nối với trang gốc (window.opener) và chung cookie với nó thì mới trả được kết quả về.
  static Future<void> _openPopup(w.WebViewNewWindowRequest<w.PlatformWebViewController> r) async {
    final nav = navigatorKey.currentState;
    final child = nav == null ? null : await r.createController();
    if (nav == null || child is! w.PlatformWebViewController) return r.reject();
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
              Expanded(
                child: w.PlatformWebViewWidget(w.PlatformWebViewWidgetCreationParams(controller: child)).build(c),
              ),
            ],
          ),
        ),
      ),
    );
    try {
      final delegate = w.PlatformNavigationDelegate(const w.PlatformNavigationDelegateCreationParams());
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
      debugPrint('DesktopWeb: $e');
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
        final file = freeFile(dir, name);
        final path = Platform.isWindows ? file.path.replaceAll('/', '\\') : file.path;
        final saved = file.path.split('/').last;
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

  // ---- API của webview_flutter ----

  @override
  Future<void> loadRequest(LoadRequestParams params) =>
      c.loadRequest(w.LoadRequestParams(uri: params.uri, headers: params.headers));
  @override
  Future<String?> currentUrl() => c.currentUrl();
  @override
  Future<bool> canGoBack() => c.canGoBack();
  @override
  Future<bool> canGoForward() => c.canGoForward();
  @override
  Future<void> goBack() => c.goBack();
  @override
  Future<void> goForward() => c.goForward();
  @override
  Future<void> reload() => c.reload();
  @override
  Future<String?> getTitle() => c.getTitle();
  @override
  Future<void> runJavaScript(String javaScript) => c.runJavaScript(javaScript);
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) => c.runJavaScriptReturningResult(javaScript);
  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) => c.setJavaScriptMode(
    javaScriptMode == JavaScriptMode.disabled ? w.JavaScriptMode.disabled : w.JavaScriptMode.unrestricted,
  );

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) => c.addJavaScriptChannel(
    w.JavaScriptChannelParams(
      name: javaScriptChannelParams.name,
      onMessageReceived: (m) => javaScriptChannelParams.onMessageReceived(JavaScriptMessage(message: m.message)),
    ),
  );

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate handler) =>
      c.setPlatformNavigationDelegate((handler as DesktopNavigationDelegate)._d);

  @override
  Future<void> setOnScrollPositionChange(void Function(ScrollPositionChange change)? onScrollPositionChange) =>
      c.setOnScrollPositionChange(
        onScrollPositionChange == null ? null : (p) => onScrollPositionChange(ScrollPositionChange(p.x, p.y)),
      );

  @override
  Future<void> setOnJavaScriptAlertDialog(
    Future<void> Function(JavaScriptAlertDialogRequest request) onJavaScriptAlertDialog,
  ) => c.setOnJavaScriptAlertDialog(
    (r) => onJavaScriptAlertDialog(JavaScriptAlertDialogRequest(message: r.message, url: r.url)),
  );

  @override
  Future<void> setOnJavaScriptConfirmDialog(
    Future<bool> Function(JavaScriptConfirmDialogRequest request) onJavaScriptConfirmDialog,
  ) => c.setOnJavaScriptConfirmDialog(
    (r) => onJavaScriptConfirmDialog(JavaScriptConfirmDialogRequest(message: r.message, url: r.url)),
  );

  @override
  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(JavaScriptTextInputDialogRequest request) onJavaScriptTextInputDialog,
  ) => c.setOnJavaScriptTextInputDialog(
    (r) => onJavaScriptTextInputDialog(
      JavaScriptTextInputDialogRequest(message: r.message, url: r.url, defaultText: r.defaultText),
    ),
  );
}

class DesktopNavigationDelegate extends PlatformNavigationDelegate {
  DesktopNavigationDelegate(super.params) : super.implementation();

  final _d = w.PlatformNavigationDelegate(const w.PlatformNavigationDelegateCreationParams());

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
