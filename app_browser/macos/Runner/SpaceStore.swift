import Cocoa
import FlutterMacOS
import WebKit

/// Kho cookie / dữ liệu riêng của từng space. webview_flutter không cho chọn kho dữ liệu: phía Dart gọi "use" ngay trước khi
/// tạo tab rồi bật limitsNavigationsToAppBoundDomains (app không dùng tính năng này) làm dấu hiệu để gắn kho vào đây.
/// Phía Dart: lib/browser/space_store.dart.
enum SpaceStore {
  private static var next: String?

  static var supported: Bool {
    if #available(macOS 14.0, *) { return true }
    return false
  }

  /// Kho cho tab sắp tạo; nil: tab đó không thuộc space nào, hoặc máy không hỗ trợ.
  static func take() -> WKWebsiteDataStore? {
    guard let id = next else { return nil }
    next = nil
    guard #available(macOS 14.0, *), let uuid = UUID(uuidString: id) else { return nil }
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
    guard #available(macOS 14.0, *), let web = web, let uuid = UUID(uuidString: id) else { return false }
    return web.configuration.websiteDataStore.identifier == uuid
  }

  private static func clear(_ id: String, _ done: @escaping () -> Void) {
    guard #available(macOS 14.0, *), let uuid = UUID(uuidString: id) else { return done() }
    WKWebsiteDataStore(forIdentifier: uuid).removeData(
      ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
    ) { done() }
  }

  /// Bỏ kho của các space đã xóa. Gọi lúc mở app: WebKit không cho bỏ kho đang dùng.
  private static func sweep(_ keep: [String]) {
    guard #available(macOS 14.0, *) else { return }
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
