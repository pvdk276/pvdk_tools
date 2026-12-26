import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var webTools: WebTools?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.title = "KP Browser"
    self.contentMinSize = NSSize(width: 420, height: 560)
    self.setContentSize(NSSize(width: 1280, height: 800))
    self.center()
    // Lần sau mở lại đúng cỡ và vị trí người dùng đã chỉnh.
    self.setFrameAutosaveName("KPBrowser")

    RegisterGeneratedPlugins(registry: flutterViewController)
    webTools = WebTools(flutterViewController)

    super.awakeFromNib()
  }
}
