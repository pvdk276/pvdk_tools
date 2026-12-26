/// Cấu hình build. Ghi đè khi build:
/// flutter build apk --dart-define=API_URL=https://host/api
class AppConfig {
  static const appName = 'KP Browser';

  /// API backend_tools (tài khoản dùng chung, danh sách TV, trang yêu thích, ký kênh Pusher).
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://163.223.211.117:8010/api');
}
