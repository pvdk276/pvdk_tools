import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var webTools: WebTools?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "KP Browser"
    WindowChrome.hideTitleBar(self)
    self.contentMinSize = NSSize(width: 420, height: 560)
    self.setContentSize(NSSize(width: 1280, height: 800))
    self.center()
    // Lần sau mở lại đúng cỡ và vị trí người dùng đã chỉnh.
    self.setFrameAutosaveName("KPBrowser")

    PrivateWindow.hook()
    RegisterGeneratedPlugins(registry: flutterViewController)
    webTools = WebTools(flutterViewController, self)

    super.awakeFromNib()
  }

  /// Cửa sổ riêng tư còn mở thì app vẫn chạy: không để video ở cửa sổ đã đóng phát tiếp.
  override func close() {
    webTools?.pauseMedia()
    webTools?.closePopups()
    super.close()
  }
}
