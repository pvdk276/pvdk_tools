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

  /// Đóng cửa sổ: dừng tiếng và mạng ngay, không đợi bộ nhớ được thu hồi.
  func stopPages() {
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

  private func applyAds(_ content: WKUserContentController, old: WKContentRuleList?) {
    if let old = old { content.remove(old) }
    if let rules = rules { content.add(rules) }
    // WebKit chỉ cho xóa hết mã đã gắn: gắn lại phần của plugin.
    let others = content.userScripts.filter { !$0.source.hasPrefix(WebTools.mark) }
    content.removeAllUserScripts()
    others.forEach { content.addUserScript($0) }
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
    if let url = navigationAction.request.url?.absoluteString {
      channel.invokeMethod("newWindow", arguments: url)
    }
    return nil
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
