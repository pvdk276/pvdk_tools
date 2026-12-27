import Cocoa
import FlutterMacOS
import WebKit

/// Cửa sổ riêng tư: một engine Flutter khác chạy main() với tham số --private.
class PrivateWindow: NSObject, NSWindowDelegate {
  private static var windows: [PrivateWindow] = []

  /// Kho cookie / dữ liệu chỉ nằm trong RAM, chung cho các cửa sổ riêng tư đang mở; đóng hết là mất.
  private static var store: WKWebsiteDataStore?

  private let window: NSWindow
  private let controller: FlutterViewController
  private let tools: WebTools

  static func show() {
    hook()
    windows.append(PrivateWindow())
  }

  /// Gọi trước khi tạo tab đầu tiên của cửa sổ chính (space cũng dùng).
  static func hook() { _ = hookDataStore }

  private override init() {
    let project = FlutterDartProject()
    project.dartEntrypointArguments = ["--private"]
    controller = FlutterViewController(project: project)
    window = NSWindow(contentViewController: controller)
    window.title = "KP Browser – Riêng tư"
    WindowChrome.hideTitleBar(window)
    window.isReleasedWhenClosed = false
    // Không để macOS nhớ và mở lại cửa sổ này ở lần chạy sau.
    window.isRestorable = false
    window.contentMinSize = NSSize(width: 420, height: 560)
    window.setContentSize(NSSize(width: 1100, height: 720))
    window.center()
    RegisterGeneratedPlugins(registry: controller)
    tools = WebTools(controller, window)
    super.init()
    window.delegate = self
    tools.onClose = { [weak self] in self?.window.close() }
    window.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    tools.stopPages()
    // Đợi lượt sau: lệnh đóng có thể đang được gọi từ chính engine này.
    DispatchQueue.main.async {
      self.controller.engine.shutDownEngine()
      PrivateWindow.windows.removeAll { $0 === self }
      if PrivateWindow.windows.isEmpty { PrivateWindow.store = nil }
    }
  }

  /// webview_flutter không cho chọn kho dữ liệu. App không dùng tính năng "app-bound domains" nên mượn công tắc đó làm
  /// dấu hiệu: phía Dart bật nó cho tab riêng tư, ở đây đổi thành gắn kho trong RAM. WebTools.attach kiểm tra lại, kho
  /// chưa tách được thì trang không được tải.
  private static let hookDataStore: Void = {
    let setter = #selector(setter: WKWebViewConfiguration.limitsNavigationsToAppBoundDomains)
    guard let method = class_getInstanceMethod(WKWebViewConfiguration.self, setter) else { return }
    let replacement: @convention(block) (WKWebViewConfiguration, Bool) -> Void = { config, on in
      guard on else { return }
      if let space = SpaceStore.take() {
        config.websiteDataStore = space
        return
      }
      let store = PrivateWindow.store ?? WKWebsiteDataStore.nonPersistent()
      PrivateWindow.store = store
      config.websiteDataStore = store
    }
    method_setImplementation(method, imp_implementationWithBlock(replacement))
  }()
}
