import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.status, this.network = false});

  final String message;

  /// Mã HTTP (null khi không kết nối được).
  final int? status;

  /// Lỗi mạng / máy chủ không trả lời (khác với máy chủ trả lỗi).
  final bool network;

  @override
  String toString() => message;
}

/// Gọi /api/navigation trên backend_tools. Tìm kiếm / thông tin đường không cần đăng nhập;
/// đồng bộ yêu thích + ghi chú gửi kèm [token] (tài khoản dùng chung /api/auth).
class NavApi {
  NavApi._();

  static final instance = NavApi._();

  /// Token Sanctum (do Auth đặt sau khi đăng nhập).
  String? token;

  Uri _uri(String path, [Map<String, Object?>? query]) {
    final base = AppConfig.apiUrl.endsWith('/') ? AppConfig.apiUrl : '${AppConfig.apiUrl}/';
    final q = <String, String>{
      for (final e in (query ?? const <String, Object?>{}).entries)
        if (e.value != null) e.key: '${e.value}',
    };
    // "auth/..." dùng chung mọi tool; còn lại thuộc /navigation.
    final full = path.startsWith('auth/') ? path : 'navigation/$path';
    return Uri.parse('$base$full').replace(queryParameters: q.isEmpty ? null : q);
  }

  Future<dynamic> _send(Future<http.Response> Function() call, {Duration timeout = const Duration(seconds: 30)}) async {
    http.Response res;
    try {
      res = await call().timeout(timeout);
    } catch (_) {
      throw ApiException('Không kết nối được máy chủ. Kiểm tra mạng và thử lại.', network: true);
    }
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    if (res.statusCode == 429) throw ApiException('Bạn thao tác hơi nhanh, đợi vài giây rồi thử lại nhé.', status: 429);
    if (res.statusCode == 401) throw ApiException('Phiên đăng nhập đã hết hạn, hãy đăng nhập lại.', status: 401);
    var msg = body is Map && body['message'] is String ? body['message'] as String : 'Lỗi máy chủ (${res.statusCode}).';
    // Lỗi kiểm tra dữ liệu (422): lấy câu đầu tiên trong errors.
    if (body is Map && body['errors'] is Map) {
      final first = (body['errors'] as Map).values.whereType<List>().expand((e) => e).firstOrNull;
      if (first != null) msg = '$first';
    }
    throw ApiException(msg, status: res.statusCode, network: res.statusCode >= 502 && res.statusCode <= 504);
  }

  Map<String, String> get _json => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<dynamic> _get(String path, [Map<String, Object?>? query, Duration timeout = const Duration(seconds: 30)]) =>
      _send(() => http.get(_uri(path, query), headers: _json), timeout: timeout);

  Future<dynamic> post(String path, Map<String, Object?> body, {Duration timeout = const Duration(seconds: 30)}) =>
      _send(() => http.post(_uri(path), headers: _json, body: jsonEncode(body)), timeout: timeout);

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

  /// Timeout ngắn: mất mạng (hầm, đèo) thì chuyển ngay sang dữ liệu đã tải trước.
  Future<RoadInfo> road({required double lat, required double lng, double? heading}) async {
    final body = await _get('road', {'lat': lat, 'lng': lng, 'heading': heading}, const Duration(seconds: 6));
    return RoadInfo.fromJson(Map<String, dynamic>.from(body as Map));
  }

  /// Đường chính của cả ô ~2 km chứa (lat, lng) — xem RoadArea.
  Future<Map<String, dynamic>> roadArea(double lat, double lng) async =>
      Map<String, dynamic>.from(await _get('road/area', {'lat': lat, 'lng': lng}, const Duration(seconds: 45)) as Map);

  /// Gửi thay đổi yêu thích + ghi chú, nhận thay đổi từ máy chủ (cần đăng nhập).
  Future<Map<String, dynamic>> sync(Map<String, Object?> body) async =>
      Map<String, dynamic>.from(await post('sync', body) as Map);

  /// Tình trạng dịch vụ máy chủ (lượt dùng / quota khóa Vietmap, AI, dữ liệu đường) cho màn Cài đặt.
  Future<Map<String, dynamic>> status() async =>
      Map<String, dynamic>.from(await _get('status', null, const Duration(seconds: 10)) as Map);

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
    final body = await post(
      'ai/chat',
      {'messages': [for (final m in history) m.toJson()], 'lat': lat, 'lng': lng},
      // Model chạy trên máy chủ riêng: lần đầu nạp model có thể mất cả phút.
      timeout: const Duration(seconds: 150),
    );
    final m = Map<String, dynamic>.from(body as Map);
    return ChatMessage(
      'assistant',
      '${m['reply'] ?? ''}',
      places: _places(m['places'] ?? const []),
      note: m['intent'] == 'note' ? m['note'] as String? : null,
      byKeyword: m['ai'] == false,
    );
  }
}
