/// Cấu hình build. Ghi đè khi build:
/// flutter build appbundle --dart-define=API_URL=https://host/api
class AppConfig {
  /// API backend_tools (máy chủ gọi Vietmap + trợ lý AI thay app).
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://163.223.211.117:8010/api');
}
