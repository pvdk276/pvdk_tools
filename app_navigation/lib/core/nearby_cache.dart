import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'location.dart';
import 'models.dart';

/// Kết quả tìm quanh đây lưu lại trên máy theo nhóm, để khi mất mạng vẫn xem được (khoảng cách tính lại
/// theo vị trí hiện tại). Khi lái xe, cây xăng và trạm dừng nghỉ được tải sẵn định kỳ.
class NearbyCache {
  NearbyCache._();

  static final instance = NearbyCache._();

  static String _key(String code) => 'nearby_cache_$code';

  Future<void> save(String code, double lat, double lng, List<Place> items) async {
    await (await SharedPreferences.getInstance()).setString(
      _key(code),
      jsonEncode({
        'lat': lat,
        'lng': lng,
        'at': DateTime.now().toIso8601String(),
        'items': [
          for (final p in items)
            if (p.hasLocation) {'id': p.id, 'name': p.name, 'address': p.address, 'lat': p.lat, 'lng': p.lng},
        ],
      }),
    );
  }

  /// Kết quả đã lưu của nhóm [code], sắp theo khoảng cách tới (lat, lng); null nếu chưa có.
  Future<({List<Place> items, DateTime savedAt})?> load(String code, double lat, double lng) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(code));
    if (raw == null) return null;
    try {
      final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final items = [
        for (final m in j['items'] as List)
          () {
            final p = Place.fromJson(Map<String, dynamic>.from(m as Map));
            return Place(
              id: p.id,
              name: p.name,
              address: p.address,
              lat: p.lat,
              lng: p.lng,
              distanceM: LocationService.distance(lat, lng, p.lat!, p.lng!).round(),
            );
          }(),
      ]..sort((a, b) => a.distanceM!.compareTo(b.distanceM!));
      return (items: items, savedAt: DateTime.parse(j['at'] as String));
    } catch (_) {
      return null;
    }
  }

  double? _lastLat, _lastLng;
  bool _busy = false;

  /// Lần tải sẵn gần nhất bị lỗi: chờ [_retryAfter] mới thử lại, không gọi dồn theo từng nhịp GPS.
  DateTime? _failedAt;
  static const _retryAfter = Duration(minutes: 1);

  /// Lái xe: cứ đi thêm ~10 km thì tải sẵn cây xăng (5 km) và trạm dừng nghỉ (50 km) quanh xe.
  Future<void> prefetchWhileDriving(double lat, double lng) async {
    if (_busy) return;
    if (_failedAt != null && DateTime.now().difference(_failedAt!) < _retryAfter) return;
    if (_lastLat != null && LocationService.distance(_lastLat!, _lastLng!, lat, lng) < 10000) return;
    _busy = true;
    try {
      for (final (code, radius) in [('fuel', 5000), ('rest_stop', 50000)]) {
        final items = await NavApi.instance.nearby(category: code, lat: lat, lng: lng, radius: radius);
        await save(code, lat, lng, items);
      }
      _lastLat = lat;
      _lastLng = lng;
      _failedAt = null;
    } catch (_) {
      // Mất mạng / máy chủ lỗi: thử lại sau.
      _failedAt = DateTime.now();
    } finally {
      _busy = false;
    }
  }
}
