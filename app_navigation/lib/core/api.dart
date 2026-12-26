import 'dart:convert';

import 'package:flutter/foundation.dart';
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

  /// Kết nối tới máy chủ theo request gần nhất: false ngay khi một request lỗi mạng, true ngay khi một request
  /// bất kỳ có trả lời — RoadTracker dựa vào đây để chuyển online / offline tức thì.
  final online = ValueNotifier<bool>(true);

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
      online.value = false;
      throw ApiException('Không kết nối được máy chủ. Kiểm tra mạng và thử lại.', network: true);
    }
    // 502–504: proxy trả lời nhưng backend không — vẫn coi như mất kết nối.
    online.value = res.statusCode < 502 || res.statusCode > 504;
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    if (res.statusCode == 429) throw ApiException('Bạn thao tác hơi nhanh, đợi vài giây rồi thử lại nhé.', status: 429);
    if (res.statusCode == 401) throw ApiException('Phiên đăng nhập đã hết hạn, hãy đăng nhập lại.', status: 401);
    // 500: lỗi ngoài dự kiến, message có thể chứa câu SQL / chi tiết nội bộ — không hiện cho người dùng.
    if (res.statusCode == 500) throw ApiException('Máy chủ đang gặp lỗi, thử lại sau ít phút.', status: 500);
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

  Future<dynamic> post(String path, Map<String, Object?> body, {Duration timeout = const Duration(seconds: 30)}) => _send(
    () => http.post(_uri(path), headers: _json, body: jsonEncode(body)),
    timeout: timeout,
  );

  Future<dynamic> _delete(String path) => _send(() => http.delete(_uri(path), headers: _json));

  List<Place> _places(dynamic body) => [
    for (final p in ((body is Map ? body['items'] : body) as List? ?? const [])) Place.fromJson(Map<String, dynamic>.from(p as Map)),
  ];

  Future<List<Place>> nearby({String? category, String? query, required double lat, required double lng, int? radius}) async =>
      _places(await _get('nearby', {'category': category, 'q': query, 'lat': lat, 'lng': lng, 'radius': radius}));

  Future<List<Place>> search(String q, {double? lat, double? lng}) async => _places(await _get('search', {'q': q, 'lat': lat, 'lng': lng}));

  /// Bổ sung tọa độ cho gợi ý autocomplete.
  Future<Place> resolve(Place p) async {
    if (p.hasLocation) return p;
    final d = Map<String, dynamic>.from(await _get('place', {'id': p.id}) as Map);
    return p.copyWith(lat: (d['lat'] as num).toDouble(), lng: (d['lng'] as num).toDouble());
  }

  /// Timeout ngắn: mất mạng (hầm, đèo) thì chuyển ngay sang dữ liệu đã tải trước (trong lúc chờ app vẫn hiện
  /// thông tin tra trên máy). Máy chủ tự giới hạn ~3 giây cho phần OpenStreetMap.
  Future<RoadInfo> road({required double lat, required double lng, double? heading}) async {
    final body = await _get('road', {'lat': lat, 'lng': lng, 'heading': heading}, const Duration(seconds: 4));
    return RoadInfo.fromJson(Map<String, dynamic>.from(body as Map));
  }

  /// Đường chính của cả ô ~2 km chứa (lat, lng) — xem RoadArea.
  Future<Map<String, dynamic>> roadArea(double lat, double lng) async =>
      Map<String, dynamic>.from(await _get('road/area', {'lat': lat, 'lng': lng}, const Duration(seconds: 45)) as Map);

  /// Vùng bản đồ đã chọn lưu (cần đăng nhập) — xem RegionsScreen.
  Future<List<RoadRegion>> regions() async => [
    for (final r in ((await _get('road/regions') as Map)['items'] as List)) RoadRegion.fromJson(Map<String, dynamic>.from(r as Map)),
  ];

  Future<RoadRegion> createRegion(
    String name, {
    required double south,
    required double west,
    required double north,
    required double east,
  }) async => RoadRegion.fromJson(
    Map<String, dynamic>.from(
      await post('road/regions', {'name': name, 'south': south, 'west': west, 'north': north, 'east': east}) as Map,
    ),
  );

  Future<RoadRegion> refreshRegion(int id) async =>
      RoadRegion.fromJson(Map<String, dynamic>.from(await post('road/regions/$id/refresh', const {}) as Map));

  Future<void> deleteRegion(int id) => _delete('road/regions/$id');

  /// Một trang (20 ô) dữ liệu đường đã lưu của vùng: {tiles, total, next}.
  Future<Map<String, dynamic>> regionTiles(int id, int offset) async =>
      Map<String, dynamic>.from(await _get('road/regions/$id/tiles', {'offset': offset}, const Duration(seconds: 60)) as Map);

  /// Thống kê dữ liệu đường máy chủ đã lưu trong vùng.
  Future<Map<String, dynamic>> regionStats(int id) async =>
      Map<String, dynamic>.from(await _get('road/regions/$id/stats', null, const Duration(seconds: 120)) as Map);

  /// Biển báo trong khung bản đồ, từ dữ liệu đường máy chủ đã lưu (lấy từ OpenStreetMap).
  Future<RoadMapData> roadMap({required double south, required double west, required double north, required double east}) async =>
      RoadMapData.fromJson(
        Map<String, dynamic>.from(
          await _get('road/map', {'south': south, 'west': west, 'north': north, 'east': east}, const Duration(seconds: 20)) as Map,
        ),
      );

  /// Gửi thay đổi yêu thích + ghi chú, nhận thay đổi từ máy chủ (cần đăng nhập).
  Future<Map<String, dynamic>> sync(Map<String, Object?> body) async => Map<String, dynamic>.from(await post('sync', body) as Map);

  /// Tình trạng dịch vụ máy chủ (lượt dùng / quota khóa Vietmap, AI, dữ liệu đường) cho màn Cài đặt.
  Future<Map<String, dynamic>> status() async => Map<String, dynamic>.from(await _get('status', null, const Duration(seconds: 10)) as Map);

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
      {
        'messages': [for (final m in history) m.toJson()],
        'lat': lat,
        'lng': lng,
      },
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
