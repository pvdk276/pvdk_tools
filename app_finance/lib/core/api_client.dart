import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.errors = const {}});

  final String message;
  final int? statusCode;
  final Map<String, List<String>> errors;

  /// Thông báo đầy đủ (gộp lỗi validate).
  String get detail {
    if (errors.isEmpty) return message;
    return errors.values.expand((e) => e).join('\n');
  }

  @override
  String toString() => detail;
}

/// Client gọi API backend_tools. Đường dẫn finance được scope theo family.
class ApiClient {
  ApiClient({required this.baseUrl, this.token});

  String baseUrl;
  String? token;
  int? familyId;
  void Function()? onUnauthorized;

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final q = query?.map((k, v) => MapEntry(k, v?.toString() ?? ''))?..removeWhere((k, v) => v.isEmpty);
    return Uri.parse('$base/$path').replace(queryParameters: (q == null || q.isEmpty) ? null : q);
  }

  /// Đường dẫn trong phạm vi gia đình hiện tại.
  String f(String path) => 'finance/families/$familyId${path.isEmpty ? '' : '/$path'}';

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => http.get(_uri(path, query), headers: _headers));

  /// [timeout]: thao tác chạy lâu (VD trợ lý AI) cần chờ lâu hơn mặc định 30 giây.
  Future<dynamic> post(String path, [Map<String, dynamic>? body, Duration? timeout]) =>
      _send(() => http.post(_uri(path), headers: _headers, body: jsonEncode(body ?? {})), timeout);

  Future<dynamic> put(String path, [Map<String, dynamic>? body]) =>
      _send(() => http.put(_uri(path), headers: _headers, body: jsonEncode(body ?? {})));

  Future<dynamic> delete(String path, {Map<String, dynamic>? query}) =>
      _send(() => http.delete(_uri(path, query), headers: _headers));

  Future<dynamic> _send(Future<http.Response> Function() call, [Duration? timeout]) async {
    http.Response res;
    try {
      res = await call().timeout(timeout ?? const Duration(seconds: 30));
    } catch (e) {
      throw ApiException('Không kết nối được máy chủ ($baseUrl).');
    }
    final body = res.body.isEmpty ? null : _decode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) return body;

    if (res.statusCode == 401) onUnauthorized?.call();
    final msg = (body is Map && body['message'] is String) ? body['message'] as String : 'Lỗi ${res.statusCode}';
    final errors = <String, List<String>>{};
    if (body is Map && body['errors'] is Map) {
      (body['errors'] as Map).forEach((k, v) => errors[k.toString()] = List<String>.from(v as List));
    }
    throw ApiException(msg, statusCode: res.statusCode, errors: errors);
  }

  dynamic _decode(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
}
