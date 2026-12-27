import Cocoa
import FlutterMacOS
import WebKit
import webview_flutter_wkwebview

/// Những việc webview_flutter chưa làm trên macOS: tải tệp, chọn tệp tải lên, video toàn màn hình, mở tab mới,
/// chặn quảng cáo. Phía Dart: lib/browser/mac_web.dart.
class WebTools: NSObject {
  private let channel: FlutterMethodChannel
  private weak var controller: FlutterViewController?
  private let downloads: Downloads
  /// WKWebView chỉ giữ yếu delegate nên phải giữ hộ ở đây.
  private let proxies = NSMapTable<WKWebView, WebProxy>.weakToStrongObjects()
  private var script = ""
  private var rules: WKContentRuleList?
  var onClose: (() -> Void)?

  private let chrome: WindowChrome

  init(_ controller: FlutterViewController, _ window: NSWindow) {
    self.controller = controller
    channel = FlutterMethodChannel(
      name: "vn.pvdk.browser/mac", binaryMessenger: controller.engine.binaryMessenger)
    downloads = Downloads(channel)
    chrome = WindowChrome(window, channel)
    super.init()
    SpaceStore.listen(controller.engine.binaryMessenger) { [weak controller] id in
      controller.flatMap {
        FWFWebViewFlutterWKWebViewExternalAPI.webView(forIdentifier: id, withPluginRegistry: $0)
      }
    }
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "attach":
        let args = call.arguments as? [String: Any]
        result(
          self?.attach(
            (args?["id"] as? NSNumber)?.int64Value ?? -1, privateFolder: args?["privateFolder"] as? String)
            ?? false)
      case "move":
        self?.chrome.move()
        result(nil)
      case "zoom":
        self?.chrome.zoom()
        result(nil)
      case "openPrivate":
        result(nil)
        DispatchQueue.main.async { PrivateWindow.show() }
      case "close":
        result(nil)
        DispatchQueue.main.async { self?.onClose?() }
      case "ads":
        let args = call.arguments as? [String: Any]
        self?.setAds(
          script: args?["script"] as? String ?? "", rules: args?["rules"] as? String ?? "", result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Gọi sau khi plugin đã gắn delegate của nó, trước khi tải trang đầu tiên.
  /// `privateFolder`: tab riêng tư, tệp tải về nằm ở đây. Trả false nếu kho dữ liệu chưa tách khỏi tab thường.
  private func attach(_ id: Int64, privateFolder: String?) -> Bool {
    guard let controller = controller,
      let web = FWFWebViewFlutterWKWebViewExternalAPI.webView(
        forIdentifier: id, withPluginRegistry: controller)
    else { return false }
    if let folder = privateFolder {
      if web.configuration.websiteDataStore.isPersistent { return false }
      downloads.folder = URL(fileURLWithPath: folder, isDirectory: true)
    }
    if proxies.object(forKey: web) != nil { return true }
    if #available(macOS 12.3, *) {
      web.configuration.preferences.isElementFullscreenEnabled = true
    }
    let proxy = WebProxy(
      navigation: web.navigationDelegate, ui: web.uiDelegate, downloads: downloads, channel: channel)
    proxies.setObject(proxy, forKey: web)
    web.navigationDelegate = proxy
    web.uiDelegate = proxy
    applyAds(web.configuration.userContentController, old: nil)
    return true
  }

  func pauseMedia() {
    for case let web as WKWebView in proxies.keyEnumerator().allObjects {
      web.pauseAllMediaPlayback {}
    }
  }

  /// Đóng các cửa sổ đăng nhập do trang trong cửa sổ này mở.
  func closePopups() {
    PopupWindow.close(openedBy: proxies.keyEnumerator().allObjects.compactMap { $0 as? WKWebView })
  }

  /// Đóng cửa sổ: dừng tiếng và mạng ngay, không đợi bộ nhớ được thu hồi.
  func stopPages() {
    closePopups()
    for case let web as WKWebView in proxies.keyEnumerator().allObjects {
      web.stopLoading()
      web.navigationDelegate = nil
      web.uiDelegate = nil
      web.loadHTMLString("", baseURL: nil)
    }
  }

  /// `rules`: danh sách chặn của WebKit (JSON), rỗng = không chặn. Trả lời khi danh sách đã sẵn sàng.
  private func setAds(script: String, rules json: String, _ result: @escaping FlutterResult) {
    let finish = { (list: WKContentRuleList?) in
      let old = self.rules
      self.script = script
      self.rules = list
      for case let web as WKWebView in self.proxies.keyEnumerator().allObjects {
        self.applyAds(web.configuration.userContentController, old: old)
      }
    }
    guard !json.isEmpty, let store = WKContentRuleListStore.default() else {
      finish(nil)
      result(nil)
      return
    }
    store.compileContentRuleList(forIdentifier: "ads", encodedContentRuleList: json) { list, error in
      DispatchQueue.main.async {
        finish(list)
        if let error = error {
          result(FlutterError(code: "rules", message: error.localizedDescription, details: nil))
        } else {
          result(nil)
        }
      }
    }
  }

  private static let mark = "/*KP-ads*/"

  /// Passkey trong WKWebView cần quyền com.apple.developer.web-browser.public-key-credential do Apple cấp, app chưa có:
  /// trang (vd Google) thấy có hỗ trợ thì gọi rồi báo lỗi. Ẩn đi để trang chuyển sang hỏi mật khẩu. Có quyền thì bỏ đoạn này.
  private static let noPasskey =
    mark
    + "try{Object.defineProperty(window,'PublicKeyCredential',{value:undefined,configurable:true})}catch(e){}"

  private func applyAds(_ content: WKUserContentController, old: WKContentRuleList?) {
    if let old = old { content.remove(old) }
    if let rules = rules { content.add(rules) }
    // WebKit chỉ cho xóa hết mã đã gắn: gắn lại phần của plugin.
    let others = content.userScripts.filter { !$0.source.hasPrefix(WebTools.mark) }
    content.removeAllUserScripts()
    others.forEach { content.addUserScript($0) }
    content.addUserScript(
      WKUserScript(
        source: WebTools.noPasskey, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    if !script.isEmpty {
      content.addUserScript(
        WKUserScript(
          source: WebTools.mark + script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }
  }
}

/// Đứng trước delegate của plugin: tự lo vài việc, còn lại chuyển nguyên cho plugin.
class WebProxy: NSObject, WKNavigationDelegate, WKUIDelegate {
  private let navigation: WKNavigationDelegate?
  private let downloads: Downloads
  private let channel: FlutterMethodChannel
  nonisolated(unsafe) private let inner: [NSObjectProtocol]

  init(
    navigation: WKNavigationDelegate?, ui: WKUIDelegate?, downloads: Downloads,
    channel: FlutterMethodChannel
  ) {
    self.navigation = navigation
    self.downloads = downloads
    self.channel = channel
    var inner: [NSObjectProtocol] = []
    if let navigation = navigation { inner.append(navigation) }
    if let ui = ui { inner.append(ui) }
    self.inner = inner
    super.init()
  }

  override func responds(to aSelector: Selector!) -> Bool {
    super.responds(to: aSelector) || inner.contains { $0.responds(to: aSelector) }
  }

  override func forwardingTarget(for aSelector: Selector!) -> Any? {
    inner.first { $0.responds(to: aSelector) }
  }

  // MARK: Tải tệp

  func webView(
    _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
  ) {
    if navigationAction.shouldPerformDownload {
      decisionHandler(.download)
    } else if let navigation = navigation {
      navigation.webView?(
        webView, decidePolicyFor: navigationAction, decisionHandler: decisionHandler)
    } else {
      decisionHandler(.allow)
    }
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
    decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
  ) {
    let disposition = (navigationResponse.response as? HTTPURLResponse)?
      .value(forHTTPHeaderField: "Content-Disposition")?.lowercased()
    if !navigationResponse.canShowMIMEType || disposition?.hasPrefix("attachment") == true {
      decisionHandler(.download)
    } else if let navigation = navigation {
      navigation.webView?(
        webView, decidePolicyFor: navigationResponse, decisionHandler: decisionHandler)
    } else {
      decisionHandler(.allow)
    }
  }

  func webView(
    _ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload
  ) {
    download.delegate = downloads
  }

  func webView(
    _ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload
  ) {
    download.delegate = downloads
  }

  // MARK: Chọn tệp, tab mới

  func webView(
    _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
    initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping @MainActor ([URL]?) -> Void
  ) {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = parameters.allowsDirectories
    panel.allowsMultipleSelection = parameters.allowsMultipleSelection
    panel.begin { response in
      completionHandler(response == .OK ? panel.urls : nil)
    }
  }

  func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    // Cửa sổ nhỏ có kích thước riêng, thường là đăng nhập (Google, Facebook…): phải giữ liên kết với trang gốc
    // (window.opener) thì mới trả được kết quả về. Còn lại mở thành tab mới.
    if windowFeatures.width != nil || windowFeatures.height != nil
      || PopupWindow.isLogin(navigationAction.request.url)
    {
      return PopupWindow.show(configuration, windowFeatures, from: webView)
    }
    if let url = navigationAction.request.url?.absoluteString {
      channel.invokeMethod("newWindow", arguments: url)
    }
    return nil
  }
}

/// Cửa sổ nhỏ do trang web mở. Tiêu đề luôn là tên miền thật để người dùng biết đang nhập mật khẩu ở đâu.
class PopupWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
  private static var windows: [PopupWindow] = []

  private let window: NSWindow
  private let web: WKWebView
  private weak var parent: WKWebView?

  /// Địa chỉ đăng nhập, giống lib/core/urls.dart. Có trang mở cửa sổ trống trước, địa chỉ điền sau.
  static func isLogin(_ url: URL?) -> Bool {
    let url = url?.absoluteString ?? ""
    return url.isEmpty || url == "about:blank"
      || url.range(
        of: "^https://[^?#]*/(gsi/|__/auth/|[^/?#]*(oauth|authorize))",
        options: [.regularExpression, .caseInsensitive]) != nil
  }

  /// Đóng cả cửa sổ mà trang gốc không còn: để lại thì phiên riêng tư vẫn sống.
  static func close(openedBy parents: [WKWebView]) {
    for popup in windows where popup.parent.map({ parents.contains($0) }) ?? true {
      popup.window.close()
    }
  }

  /// `configuration` phải đúng là bản WebKit đưa cho: nhờ nó mà cửa sổ dùng chung cookie với trang gốc.
  static func show(
    _ configuration: WKWebViewConfiguration, _ features: WKWindowFeatures, from parent: WKWebView
  ) -> WKWebView {
    let popup = PopupWindow(configuration, features, parent)
    windows.append(popup)
    return popup.web
  }

  private init(
    _ configuration: WKWebViewConfiguration, _ features: WKWindowFeatures, _ parent: WKWebView
  ) {
    let width = min(max(features.width?.doubleValue ?? 500, 400), 1000)
    let height = min(max(features.height?.doubleValue ?? 640, 480), 800)
    let frame = NSRect(x: 0, y: 0, width: width, height: height)
    web = WKWebView(frame: frame, configuration: configuration)
    window = NSWindow(
      contentRect: frame, styleMask: [.titled, .closable, .resizable], backing: .buffered,
      defer: false)
    super.init()
    self.parent = parent
    web.customUserAgent = parent.customUserAgent
    web.navigationDelegate = self
    web.uiDelegate = self
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.title = ""
    window.contentView = web
    window.delegate = self
    window.center()
    window.makeKeyAndOrderFront(nil)
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    window.title = webView.url?.host ?? ""
  }

  /// Trang tự đóng sau khi đăng nhập xong.
  func webViewDidClose(_ webView: WKWebView) {
    window.close()
  }

  func webView(
    _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    webView.load(navigationAction.request)
    return nil
  }

  func windowWillClose(_ notification: Notification) {
    web.stopLoading()
    // Đợi lượt sau: lệnh đóng có thể đang được gọi từ chính trang này.
    DispatchQueue.main.async {
      PopupWindow.windows.removeAll { $0 === self }
    }
  }
}

/// Lưu tệp vào thư mục Tải về. Tách khỏi tab để đóng tab không làm hỏng tệp đang tải.
class Downloads: NSObject, WKDownloadDelegate {
  private let channel: FlutterMethodChannel
  private var names: [ObjectIdentifier: String] = [:]
  /// Nơi lưu; nil = thư mục Tải về.
  var folder: URL?

  init(_ channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
  }

  func download(
    _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
    completionHandler: @escaping @MainActor (URL?) -> Void
  ) {
    guard let target = free(suggestedFilename) else {
      channel.invokeMethod("failed", arguments: nil)
      completionHandler(nil)
      return
    }
    names[ObjectIdentifier(download)] = target.lastPathComponent
    channel.invokeMethod("download", arguments: target.lastPathComponent)
    completionHandler(target)
  }

  func downloadDidFinish(_ download: WKDownload) {
    channel.invokeMethod(
      "downloaded", arguments: names.removeValue(forKey: ObjectIdentifier(download)))
  }

  func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
    // Không có tên: đã báo lỗi lúc chọn chỗ lưu.
    if let name = names.removeValue(forKey: ObjectIdentifier(download)) {
      channel.invokeMethod("failed", arguments: name)
    }
  }

  /// Trùng tên thì thêm (1), (2)… WebKit không ghi đè tệp đã có.
  private func free(_ suggested: String) -> URL? {
    let files = FileManager.default
    guard
      let folder = folder ?? files.urls(for: .downloadsDirectory, in: .userDomainMask).first
    else { return nil }
    var name = suggested.replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: ":", with: "_")
    while name.hasPrefix(".") { name.removeFirst() }
    if name.isEmpty { name = "tep" }
    let base = (name as NSString).deletingPathExtension
    let ext = (name as NSString).pathExtension
    let used = Set(names.values)
    var target = folder.appendingPathComponent(name)
    var i = 1
    while files.fileExists(atPath: target.path) || used.contains(target.lastPathComponent) {
      target = folder.appendingPathComponent(ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)")
      i += 1
    }
    return target
  }
}
