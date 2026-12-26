import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'store.dart';

class ApiException implements Exception {
  ApiException(this.message, [this.status]);

  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Client gọi API backend_tools.
class Api {
  Api._();

  static final instance = Api._();

  String? token;

  /// Token bị thu hồi / hết hạn.
  void Function()? onUnauthorized;

  String get baseUrl => prefs.getString('api_url') ?? AppConfig.apiUrl;

  Future<void> setBaseUrl(String v) async {
    final s = v.trim().replaceFirst(RegExp(r'/+$'), '');
    if (s.isEmpty || s == AppConfig.apiUrl) {
      await prefs.remove('api_url');
    } else {
      if (Uri.tryParse(s)?.host.isEmpty ?? true) {
        throw ApiException('Địa chỉ máy chủ không hợp lệ.');
      }
      await prefs.setString('api_url', s);
    }
  }

  Future<Map<String, dynamic>> get(String path) => _send('GET', path);
  Future<Map<String, dynamic>> post(String path, [Map<String, Object?> body = const {}]) => _send('POST', path, body);
  Future<Map<String, dynamic>> put(String path, Map<String, Object?> body) => _send('PUT', path, body);
  Future<Map<String, dynamic>> delete(String path, [Map<String, Object?> body = const {}]) =>
      _send('DELETE', path, body);

  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, Object?>? body]) async {
    final sentToken = token;
    final req = http.Request(method, Uri.parse('$baseUrl/$path'))
      ..headers.addAll({
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        if (sentToken != null) 'Authorization': 'Bearer $sentToken',
      });
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(await req.send()).timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw ApiException('Máy chủ không phản hồi, thử lại sau.');
    } on Exception {
      throw ApiException('Không kết nối được máy chủ. Kiểm tra mạng.');
    }
    Object? data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      data = null;
    }
    final map = data is Map<String, dynamic> ? data : <String, dynamic>{};
    if (res.statusCode >= 200 && res.statusCode < 300) return map;
    if (res.statusCode == 401 && sentToken != null && sentToken == token) {
      onUnauthorized?.call();
    }
    final errors = map['errors'];
    throw ApiException(
      errors is Map && errors.isNotEmpty
          ? errors.values.expand((e) => e is List ? e : [e]).join('\n')
          : (map['message'] as String?) ?? 'Máy chủ gặp lỗi (${res.statusCode}).',
      res.statusCode,
    );
  }
}
