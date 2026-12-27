import Flutter
import UIKit
import WebKit
import webview_flutter_wkwebview

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    AppDelegate.hookDataStore()
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    SpaceStore.listen(engineBridge.applicationRegistrar.messenger()) { id in
      FWFWebViewFlutterWKWebViewExternalAPI.webView(forIdentifier: id, withPluginRegistry: registry)
    }
    Popups.listen(engineBridge.applicationRegistrar.messenger()) { id in
      FWFWebViewFlutterWKWebViewExternalAPI.webView(forIdentifier: id, withPluginRegistry: registry)
    }
  }

  private static func hookDataStore() {
    let setter = #selector(setter: WKWebViewConfiguration.limitsNavigationsToAppBoundDomains)
    guard let method = class_getInstanceMethod(WKWebViewConfiguration.self, setter) else { return }
    let replacement: @convention(block) (WKWebViewConfiguration, Bool) -> Void = { config, on in
      if on, let store = SpaceStore.take() { config.websiteDataStore = store }
    }
    method_setImplementation(method, imp_implementationWithBlock(replacement))
  }
}

/// Cửa sổ nhỏ do trang web mở, thường là đăng nhập (Google, Facebook…). webview_flutter mở nó đè lên trang gốc nên trang
/// gốc mất, không còn nơi nhận kết quả. Phía Dart: Native.attachPopups.
enum Popups {
  /// WKWebView chỉ giữ yếu delegate nên phải giữ hộ ở đây.
  private static let proxies = NSMapTable<WKWebView, PopupProxy>.weakToStrongObjects()

  /// Passkey trong WKWebView cần quyền do Apple cấp, app chưa có: trang (vd Google) thấy có hỗ trợ thì gọi rồi báo lỗi.
  /// Ẩn đi để trang chuyển sang hỏi mật khẩu. Có quyền thì bỏ đoạn này.
  private static let noPasskey =
    "try{Object.defineProperty(window,'PublicKeyCredential',{value:undefined,configurable:true})}catch(e){}"

  private static let mark = "/*KP-desktop*/"

  /// Bản máy tính: WebKit tự lo bề ngang trang; trang còn nhận ra iPad qua số điểm chạm nên sửa thêm chỗ đó.
  private static func desktop(_ web: WKWebView, _ on: Bool) {
    web.configuration.defaultWebpagePreferences.preferredContentMode = on ? .desktop : .recommended
    let content = web.configuration.userContentController
    // WebKit chỉ cho xóa hết mã đã gắn: gắn lại phần còn lại.
    let others = content.userScripts.filter { !$0.source.hasPrefix(mark) }
    if !on && others.count == content.userScripts.count { return }
    content.removeAllUserScripts()
    others.forEach { content.addUserScript($0) }
    guard on else { return }
    let script =
      "try{Object.defineProperty(Navigator.prototype,'maxTouchPoints',{get:function(){return 0},configurable:true})}catch(e){}"
    content.addUserScript(
      WKUserScript(source: mark + script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
  }

  static func listen(_ messenger: FlutterBinaryMessenger, _ web: @escaping (Int64) -> WKWebView?) {
    let channel = FlutterMethodChannel(name: "vn.pvdk.browser/popups", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      if call.method == "desktopSite" {
        let args = call.arguments as? [String: Any]
        if let web = web((args?["id"] as? NSNumber)?.int64Value ?? -1) {
          desktop(web, args?["on"] as? Bool ?? false)
        }
        return result(nil)
      }
      guard call.method == "attach" else { return result(FlutterMethodNotImplemented) }
      if let web = web((call.arguments as? NSNumber)?.int64Value ?? -1), proxies.object(forKey: web) == nil {
        let proxy = PopupProxy(web.uiDelegate)
        proxies.setObject(proxy, forKey: web)
        web.uiDelegate = proxy
        web.configuration.userContentController.addUserScript(
          WKUserScript(source: noPasskey, injectionTime: .atDocumentStart, forMainFrameOnly: false))
      }
      result(nil)
    }
  }

  /// Địa chỉ đăng nhập, giống lib/core/urls.dart. Có trang mở cửa sổ trống trước, địa chỉ điền sau.
  static func isLogin(_ url: URL?) -> Bool {
    let url = url?.absoluteString ?? ""
    return url.isEmpty || url == "about:blank"
      || url.range(
        of: "^https://[^?#]*/(gsi/|__/auth/|[^/?#]*(oauth|authorize))",
        options: [.regularExpression, .caseInsensitive]) != nil
  }
}

/// Đứng trước delegate của plugin: chỉ tự lo việc mở cửa sổ mới, còn lại chuyển nguyên cho plugin.
class PopupProxy: NSObject, WKUIDelegate {
  nonisolated(unsafe) private let inner: WKUIDelegate?

  init(_ inner: WKUIDelegate?) {
    self.inner = inner
    super.init()
  }

  override func responds(to aSelector: Selector!) -> Bool {
    super.responds(to: aSelector) || inner?.responds(to: aSelector) == true
  }

  override func forwardingTarget(for aSelector: Selector!) -> Any? {
    inner?.responds(to: aSelector) == true ? inner : nil
  }

  func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    if windowFeatures.width != nil || windowFeatures.height != nil
      || Popups.isLogin(navigationAction.request.url),
      var top = webView.window?.rootViewController
    {
      while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
      let popup = PopupController(configuration, webView.customUserAgent)
      let nav = UINavigationController(rootViewController: popup)
      // Vuốt nhầm không làm mất phần đang nhập; đóng bằng nút.
      nav.isModalInPresentation = true
      top.present(nav, animated: true)
      return popup.web
    }
    return inner?.webView?(
      webView, createWebViewWith: configuration, for: navigationAction, windowFeatures: windowFeatures)
  }
}

/// Tiêu đề luôn là tên miền thật để người dùng biết đang nhập mật khẩu ở đâu.
class PopupController: UIViewController, WKNavigationDelegate, WKUIDelegate {
  let web: WKWebView

  /// `configuration` phải đúng là bản WebKit đưa cho: nhờ nó mà cửa sổ dùng chung cookie với trang gốc.
  init(_ configuration: WKWebViewConfiguration, _ userAgent: String?) {
    web = WKWebView(frame: .zero, configuration: configuration)
    super.init(nibName: nil, bundle: nil)
    web.customUserAgent = userAgent
    web.navigationDelegate = self
    web.uiDelegate = self
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "Đóng", style: .plain, target: self, action: #selector(close))
  }

  required init?(coder: NSCoder) { fatalError("init(coder:)") }

  override func loadView() { view = web }

  @objc private func close() {
    web.stopLoading()
    dismiss(animated: true)
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    title = webView.url?.host
  }

  /// Trang tự đóng sau khi đăng nhập xong.
  func webViewDidClose(_ webView: WKWebView) { close() }

  func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    webView.load(navigationAction.request)
    return nil
  }
}

/// Kho cookie / dữ liệu riêng của từng space. webview_flutter không cho chọn kho dữ liệu: phía Dart gọi "use" ngay trước khi
/// tạo tab rồi bật limitsNavigationsToAppBoundDomains (app không dùng tính năng này) làm dấu hiệu để gắn kho vào đây.
/// Phía Dart: lib/browser/space_store.dart.
enum SpaceStore {
  private static var next: String?

  static var supported: Bool {
    if #available(iOS 17.0, *) { return true }
    return false
  }

  /// Kho cho tab sắp tạo; nil: tab đó không thuộc space nào, hoặc máy không hỗ trợ.
  static func take() -> WKWebsiteDataStore? {
    guard let id = next else { return nil }
    next = nil
    guard #available(iOS 17.0, *), let uuid = UUID(uuidString: id) else { return nil }
    return WKWebsiteDataStore(forIdentifier: uuid)
  }

  static func listen(_ messenger: FlutterBinaryMessenger, _ web: @escaping (Int64) -> WKWebView?) {
    let channel = FlutterMethodChannel(name: "vn.pvdk.browser/spaces", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "supported":
        result(supported)
      case "use":
        next = call.arguments as? String
        result(nil)
      case "check":
        let args = call.arguments as? [String: Any]
        let id = (args?["id"] as? NSNumber)?.int64Value ?? -1
        result(check(web(id), args?["space"] as? String ?? ""))
      case "clear":
        clear(call.arguments as? String ?? "") { result(nil) }
      case "sweep":
        sweep(call.arguments as? [String] ?? [])
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Tab đã thật sự dùng đúng kho chưa; chưa thì không được tải trang.
  private static func check(_ web: WKWebView?, _ id: String) -> Bool {
    guard #available(iOS 17.0, *), let web = web, let uuid = UUID(uuidString: id) else { return false }
    return web.configuration.websiteDataStore.identifier == uuid
  }

  private static func clear(_ id: String, _ done: @escaping () -> Void) {
    guard #available(iOS 17.0, *), let uuid = UUID(uuidString: id) else { return done() }
    WKWebsiteDataStore(forIdentifier: uuid).removeData(
      ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
    ) { done() }
  }

  /// Bỏ kho của các space đã xóa. Gọi lúc mở app: WebKit không cho bỏ kho đang dùng.
  private static func sweep(_ keep: [String]) {
    guard #available(iOS 17.0, *) else { return }
    let keep = Set(keep.compactMap { UUID(uuidString: $0) })
    // Hàm bên dưới không tự khởi động WebKit: gọi khi app chưa tạo trang web nào thì luồng nền của nó dùng con trỏ rỗng
    // và app bị tắt. Tạo kho mặc định trước để WebKit khởi động xong.
    _ = WKWebsiteDataStore.default()
    WKWebsiteDataStore.fetchAllDataStoreIdentifiers { ids in
      for id in ids where !keep.contains(id) {
        WKWebsiteDataStore.remove(forIdentifier: id) { _ in }
      }
    }
  }
}
