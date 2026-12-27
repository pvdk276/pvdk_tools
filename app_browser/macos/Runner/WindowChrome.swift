import Cocoa
import FlutterMacOS

/// Cửa sổ không thanh tiêu đề: nội dung app chạy lên tận mép trên, ba nút cửa sổ nằm giữa hàng tab.
/// Phía Dart: lib/widgets/window_frame.dart.
class WindowChrome: NSObject {
  /// Bằng windowBarHeight ở phía Dart.
  private static let height: CGFloat = 40
  private static let left: CGFloat = 14

  private weak var window: NSWindow?
  private let channel: FlutterMethodChannel

  init(_ window: NSWindow, _ channel: FlutterMethodChannel) {
    self.window = window
    self.channel = channel
    super.init()
    let center = NotificationCenter.default
    // macOS tự xếp lại các nút ở những lúc này.
    for name in [
      NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification,
      NSWindow.didResignKeyNotification, NSWindow.didExitFullScreenNotification,
    ] {
      center.addObserver(self, selector: #selector(placeButtons), name: name, object: window)
    }
    center.addObserver(
      self, selector: #selector(enterFullScreen), name: NSWindow.willEnterFullScreenNotification,
      object: window)
    center.addObserver(
      self, selector: #selector(exitFullScreen), name: NSWindow.willExitFullScreenNotification,
      object: window)
    placeButtons()
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  /// Gọi trước khi đặt cỡ cửa sổ.
  static func hideTitleBar(_ window: NSWindow) {
    window.styleMask.insert(.fullSizeContentView)
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
  }

  func move() {
    if let event = NSApp.currentEvent { window?.performDrag(with: event) }
  }

  /// Theo lựa chọn "Bấm đúp vào thanh tiêu đề" trong Cài đặt hệ thống.
  func zoom() {
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "None": break
    case "Minimize": window?.performMiniaturize(nil)
    default: window?.performZoom(nil)
    }
  }

  @objc private func enterFullScreen() {
    channel.invokeMethod("fullscreen", arguments: true)
  }

  @objc private func exitFullScreen() {
    channel.invokeMethod("fullscreen", arguments: false)
  }

  @objc private func placeButtons() {
    guard let window = window, !window.styleMask.contains(.fullScreen),
      let close = window.standardWindowButton(.closeButton),
      let mini = window.standardWindowButton(.miniaturizeButton),
      let zoom = window.standardWindowButton(.zoomButton),
      let bar = close.superview?.superview
    else { return }
    let height = WindowChrome.height
    bar.frame = NSRect(
      x: bar.frame.minX, y: window.frame.height - height, width: bar.frame.width, height: height)
    let step = mini.frame.minX - close.frame.minX
    for (i, button) in [close, mini, zoom].enumerated() {
      button.setFrameOrigin(
        NSPoint(
          x: WindowChrome.left + CGFloat(i) * step, y: (height - button.frame.height) / 2))
    }
  }
}
