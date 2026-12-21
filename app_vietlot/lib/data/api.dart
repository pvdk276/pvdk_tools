import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.errors = const {}});

  final String message;
  final int? statusCode;
  final Map<String, List<String>> errors;

  String get detail => errors.isEmpty ? message : errors.values.expand((e) => e).join('\n');

  @override
  String toString() => detail;
}

/// Client gọi backend_tools (tài khoản dùng chung /auth, tool /vietlott).
class ApiClient {
  ApiClient({required this.baseUrl, this.token});

  /// Ghi đè khi build: flutter run --dart-define=API_URL=http://host:port/api
  static const defaultBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://163.223.211.117:8010/api');

  String baseUrl;
  String? token;
  void Function()? onUnauthorized;

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Uri _uri(String path) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return Uri.parse('$base/$path');
  }

  Future<dynamic> get(String path) => _send(() => http.get(_uri(path), headers: _headers));

  /// [timeout]: gọi AI (Ollama) cần chờ lâu hơn mặc định.
  Future<dynamic> post(String path, [Map<String, dynamic>? body, Duration? timeout]) =>
      _send(() => http.post(_uri(path), headers: _headers, body: jsonEncode(body ?? {})), timeout);

  Future<dynamic> put(String path, [Map<String, dynamic>? body]) =>
      _send(() => http.put(_uri(path), headers: _headers, body: jsonEncode(body ?? {})));

  Future<dynamic> _send(Future<http.Response> Function() call, [Duration? timeout]) async {
    http.Response res;
    try {
      res = await call().timeout(timeout ?? const Duration(seconds: 30));
    } catch (e) {
      throw ApiException('Không kết nối được máy chủ ($baseUrl).');
    }
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    if (res.statusCode == 401) onUnauthorized?.call();
    final msg = (body is Map && body['message'] is String) ? body['message'] as String : 'Lỗi ${res.statusCode}';
    final errors = <String, List<String>>{};
    if (body is Map && body['errors'] is Map) {
      (body['errors'] as Map).forEach((k, v) => errors['$k'] = [for (final x in v as List) '$x']);
    }
    throw ApiException(msg, statusCode: res.statusCode, errors: errors);
  }
}
