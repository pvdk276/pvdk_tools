import 'package:flutter/material.dart';

/// Nhóm địa điểm cố định (mã khớp VietmapService::CATEGORIES trên máy chủ), và tab "Yêu thích" (chỉ trên máy).
class PlaceCategory {
  const PlaceCategory(this.code, this.label, this.icon, this.color, {String? short, this.radius = 3000}) : short = short ?? label;

  final String code;
  final String label;

  /// Nhãn ngắn trên nút (thanh nhóm cuộn ngang).
  final String short;
  final IconData icon;
  final Color color;

  /// Bán kính tìm mặc định (m).
  final int radius;

  bool get isFavorites => code == favorites.code;

  bool get isNotes => code == notes.code;

  /// Tab chỉ dùng dữ liệu trên máy (không gọi tìm kiếm).
  bool get isLocal => isFavorites || isNotes;

  static const favorites = PlaceCategory('favorites', 'Yêu thích', Icons.star_rounded, Color(0xFFFFB300));

  /// Ghi chú đoạn đường (ổ gà, đường hẹp...) của người dùng.
  static const notes = PlaceCategory('notes', 'Ghi chú', Icons.sticky_note_2_rounded, Color(0xFFE6A700));

  /// Nhóm tìm quanh đây qua máy chủ.
  static const all = [
    PlaceCategory('fuel', 'Cây xăng', Icons.local_gas_station_rounded, Color(0xFFFF9500)),
    PlaceCategory('parking', 'Bãi đỗ xe', Icons.local_parking_rounded, Color(0xFF007AFF)),
    PlaceCategory('restaurant', 'Nhà hàng', Icons.restaurant_rounded, Color(0xFFFF3B30)),
    PlaceCategory('store', 'Cửa hàng', Icons.storefront_rounded, Color(0xFF34C759)),
    // Trạm dừng nghỉ trên quốc lộ / cao tốc cách nhau xa: tìm rộng hơn.
    PlaceCategory('rest_stop', 'Trạm dừng nghỉ', Icons.local_cafe_rounded, Color(0xFF8E5CD9), short: 'Dừng nghỉ', radius: 20000),
  ];

  /// Các tab trên màn hình chính: Yêu thích đứng đầu, rồi Ghi chú.
  static const tabs = [favorites, notes, ...all];
}

double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
int? _i(dynamic v) => v is num ? v.round() : int.tryParse('$v');

class Place {
  const Place({
    required this.id,
    required this.name,
    required this.address,
    this.lat,
    this.lng,
    this.distanceM,
  });

  factory Place.fromJson(Map<String, dynamic> j) => Place(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    address: '${j['address'] ?? ''}',
    lat: j['lat'] == null ? null : _d(j['lat']),
    lng: j['lng'] == null ? null : _d(j['lng']),
    distanceM: _i(j['distance_m']),
  );

  final String id;
  final String name;
  final String address;

  /// Gợi ý autocomplete chưa có tọa độ: tra qua /navigation/place khi được chọn.
  final double? lat;
  final double? lng;
  final int? distanceM;

  bool get hasLocation => lat != null && lng != null;

  Place copyWith({double? lat, double? lng}) =>
      Place(id: id, name: name, address: address, lat: lat ?? this.lat, lng: lng ?? this.lng, distanceM: distanceM);
}

class ChatMessage {
  ChatMessage(this.role, this.content, {this.places = const [], this.note, this.byKeyword = false});

  final String role; // user | assistant
  final String content;
  final List<Place> places;

  /// Trợ lý nhận ra lệnh ghi chú: nội dung cần lưu kèm vị trí hiện tại.
  final String? note;

  /// Trả lời theo từ khóa (AI đang tắt / lỗi, hoặc mất mạng dùng dữ liệu trên máy).
  final bool byKeyword;

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

/// Thông tin đoạn đường đang đi (OpenStreetMap). null = chưa có dữ liệu — KHÔNG có nghĩa là không có biển.
class RoadInfo {
  const RoadInfo({
    this.street,
    this.ref,
    this.maxSpeed,
    this.minSpeed,
    this.stopping,
    this.signs = const [],
    this.source = 'none',
  });

  factory RoadInfo.fromJson(Map<String, dynamic> j) => RoadInfo(
    street: j['street'] as String?,
    ref: j['ref'] as String?,
    maxSpeed: _i(j['max_speed']),
    minSpeed: _i(j['min_speed']),
    stopping: j['stopping'] as String?,
    signs: [for (final s in (j['signs'] as List? ?? const [])) RoadSign.fromJson(Map<String, dynamic>.from(s as Map))],
    source: '${j['source'] ?? 'none'}',
  );

  final String? street;

  /// Số hiệu đường, vd "QL1A".
  final String? ref;
  final int? maxSpeed;
  final int? minSpeed;

  /// no_stopping (cấm dừng và đỗ) | no_parking (cấm đỗ) | allowed (được đỗ) | null (chưa có dữ liệu).
  final String? stopping;

  /// Biển khác: cấm vượt, cấm xe tải, hạn chế tải trọng, một chiều, camera tốc độ phía trước...
  final List<RoadSign> signs;

  /// osm | none | unavailable (máy chủ dữ liệu đường đang lỗi) | offline (mất mạng, tra từ dữ liệu đã tải trước).
  final String source;

  bool get hasSigns => maxSpeed != null || minSpeed != null || stopping != null || signs.isNotEmpty;
}

class RoadSign {
  const RoadSign({required this.code, this.value, required this.label});

  factory RoadSign.fromJson(Map<String, dynamic> j) =>
      RoadSign(code: '${j['code'] ?? ''}', value: j['value'] as String?, label: '${j['label'] ?? ''}');

  /// no_overtaking | one_way | no_cars | no_trucks | no_motorcycles | no_motor_vehicles
  /// | max_weight | max_height | max_width | toll | speed_camera
  final String code;

  /// vd "10 t", "4,5 m", "06:00–21:00", "350 m".
  final String? value;
  final String label;
}
