import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

class ApiException implements Exception {
  ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Gọi /api/navigation trên backend_tools (không cần đăng nhập).
class NavApi {
  NavApi._();

  static final instance = NavApi._();

  Uri _uri(String path, [Map<String, Object?>? query]) {
    final base = AppConfig.apiUrl.endsWith('/') ? AppConfig.apiUrl : '${AppConfig.apiUrl}/';
    final q = <String, String>{
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value != null) e.key: '${e.value}',
    };
    return Uri.parse('${base}navigation/$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<dynamic> _send(Future<http.Response> Function() call, {Duration timeout = const Duration(seconds: 30)}) async {
    http.Response res;
    try {
      res = await call().timeout(timeout);
    } catch (_) {
      throw ApiException('Không kết nối được máy chủ. Kiểm tra mạng và thử lại.');
    }
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    if (res.statusCode == 429) throw ApiException('Bạn thao tác hơi nhanh, đợi vài giây rồi thử lại nhé.');
    final msg = body is Map && body['message'] is String ? body['message'] as String : 'Lỗi máy chủ (${res.statusCode}).';
    throw ApiException(msg);
  }

  static const _json = {'Accept': 'application/json', 'Content-Type': 'application/json'};

  Future<dynamic> _get(String path, [Map<String, Object?>? query]) =>
      _send(() => http.get(_uri(path, query), headers: _json));

  List<Place> _places(dynamic body) => [
    for (final p in ((body is Map ? body['items'] : body) as List? ?? const []))
      Place.fromJson(Map<String, dynamic>.from(p as Map)),
  ];

  Future<List<Place>> nearby({String? category, String? query, required double lat, required double lng, int? radius}) async =>
      _places(await _get('nearby', {'category': category, 'q': query, 'lat': lat, 'lng': lng, 'radius': radius}));

  Future<List<Place>> search(String q, {double? lat, double? lng}) async =>
      _places(await _get('search', {'q': q, 'lat': lat, 'lng': lng}));

  /// Bổ sung tọa độ cho gợi ý autocomplete.
  Future<Place> resolve(Place p) async {
    if (p.hasLocation) return p;
    final d = Map<String, dynamic>.from(await _get('place', {'id': p.id}) as Map);
    return p.copyWith(lat: (d['lat'] as num).toDouble(), lng: (d['lng'] as num).toDouble());
  }

  Future<RoadInfo> road({required double lat, required double lng, double? heading}) async {
    final body = await _get('road', {'lat': lat, 'lng': lng, 'heading': heading});
    return RoadInfo.fromJson(Map<String, dynamic>.from(body as Map));
  }

  Future<bool> aiOnline() async {
    try {
      final body = await _get('ai/health');
      return body is Map && body['online'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Trả lời của trợ lý kèm địa điểm (nếu câu hỏi là tìm kiếm).
  Future<ChatMessage> chat(List<ChatMessage> history, {double? lat, double? lng}) async {
    final body = await _send(
      () => http.post(
        _uri('ai/chat'),
        headers: _json,
        body: jsonEncode({'messages': [for (final m in history) m.toJson()], 'lat': lat, 'lng': lng}),
      ),
      // Model chạy trên máy chủ riêng: lần đầu nạp model có thể mất cả phút.
      timeout: const Duration(seconds: 150),
    );
    final m = Map<String, dynamic>.from(body as Map);
    return ChatMessage('assistant', '${m['reply'] ?? ''}', places: _places(m['places'] ?? const []));
  }
}
