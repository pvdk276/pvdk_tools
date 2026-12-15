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
  const Place({required this.id, required this.name, required this.address, this.lat, this.lng, this.distanceM});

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
  const RoadInfo({this.street, this.ref, this.maxSpeed, this.minSpeed, this.stopping, this.signs = const [], this.source = 'none'});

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

  /// osm | saved (dữ liệu đường đã lưu: máy chủ khi Overpass lỗi, hoặc tra ngay trên máy) | none |
  /// unavailable (máy chủ dữ liệu đường đang lỗi, chưa lưu đoạn này) | offline (mất mạng, tra từ dữ liệu đã tải trước).
  final String source;

  bool get hasSigns => maxSpeed != null || minSpeed != null || stopping != null || signs.isNotEmpty;

  RoadInfo copyWith({String? source}) => RoadInfo(
    street: street,
    ref: ref,
    maxSpeed: maxSpeed,
    minSpeed: minSpeed,
    stopping: stopping,
    signs: signs,
    source: source ?? this.source,
  );
}

class RoadSign {
  const RoadSign({required this.code, this.value, required this.label});

  factory RoadSign.fromJson(Map<String, dynamic> j) =>
      RoadSign(code: '${j['code'] ?? ''}', value: j['value'] as String?, label: '${j['label'] ?? ''}');

  /// no_overtaking | no_left_turn | no_right_turn | no_u_turn | one_way | no_cars | no_trucks | no_motorcycles | no_motor_vehicles
  /// | max_weight | max_height | max_width | toll | speed_camera | lanes | reserved_lane | reserved_lane_end
  final String code;

  /// vd "10 t", "4,5 m", "06:00–21:00", "350 m".
  final String? value;
  final String label;
}

/// Vùng bản đồ đã chọn lưu: máy chủ tải sẵn dữ liệu đường, app tải về máy để dùng khi mất mạng.
class RoadRegion {
  const RoadRegion({
    required this.id,
    required this.name,
    required this.south,
    required this.west,
    required this.north,
    required this.east,
    required this.tilesTotal,
    required this.tilesDone,
    required this.status,
    this.error,
    this.finishedAt,
  });

  factory RoadRegion.fromJson(Map<String, dynamic> j) => RoadRegion(
    id: (j['id'] as num).toInt(),
    name: '${j['name'] ?? ''}',
    south: (j['south'] as num).toDouble(),
    west: (j['west'] as num).toDouble(),
    north: (j['north'] as num).toDouble(),
    east: (j['east'] as num).toDouble(),
    tilesTotal: (j['tiles_total'] as num?)?.toInt() ?? 0,
    tilesDone: (j['tiles_done'] as num?)?.toInt() ?? 0,
    status: '${j['status'] ?? 'pending'}',
    error: j['error'] as String?,
    finishedAt: DateTime.tryParse('${j['finished_at'] ?? ''}')?.toLocal(),
  );

  final int id;
  final String name;
  final double south, west, north, east;
  final int tilesTotal, tilesDone;

  /// pending | running | done
  final String status;
  final String? error;
  final DateTime? finishedAt;

  bool get done => status == 'done';
  double get progress => tilesTotal == 0 ? 0 : tilesDone / tilesTotal;
}

/// Một điểm biển báo trên bản đồ: biển của một đoạn đường (đặt ở giữa đoạn), lấy từ dữ liệu OSM máy chủ đã lưu.
class RoadMapMarker {
  const RoadMapMarker({
    required this.lat,
    required this.lng,
    this.bearing,
    this.street,
    this.highway,
    this.maxSpeed,
    this.minSpeed,
    this.stopping,
    this.signs = const [],
  });

  factory RoadMapMarker.fromJson(Map<String, dynamic> j) => RoadMapMarker(
    lat: (j['lat'] as num).toDouble(),
    lng: (j['lng'] as num).toDouble(),
    bearing: (j['bearing'] as num?)?.toDouble(),
    street: j['street'] as String?,
    highway: j['highway'] as String?,
    maxSpeed: (j['max_speed'] as num?)?.toInt(),
    minSpeed: (j['min_speed'] as num?)?.toInt(),
    stopping: j['stopping'] as String?,
    signs: [for (final s in (j['signs'] as List? ?? const [])) RoadSign.fromJson(Map<String, dynamic>.from(s as Map))],
  );

  final double lat;
  final double lng;

  /// Hướng đi (độ) khi biển chỉ áp một chiều; null = cả hai chiều.
  final double? bearing;
  final String? street;
  final String? highway;
  final int? maxSpeed;
  final int? minSpeed;
  final String? stopping;
  final List<RoadSign> signs;
}

/// Biển báo + camera trong một khung bản đồ.
class RoadMapData {
  const RoadMapData({
    required this.markers,
    required this.cameras,
    required this.tilesTotal,
    required this.tilesSaved,
    this.truncated = false,
  });

  factory RoadMapData.fromJson(Map<String, dynamic> j) => RoadMapData(
    markers: [for (final m in (j['markers'] as List? ?? const [])) RoadMapMarker.fromJson(Map<String, dynamic>.from(m as Map))],
    cameras: [
      for (final c in (j['cameras'] as List? ?? const []))
        (lat: ((c as Map)['lat'] as num).toDouble(), lng: (c['lng'] as num).toDouble(), maxSpeed: (c['max_speed'] as num?)?.toInt()),
    ],
    tilesTotal: (j['tiles_total'] as num?)?.toInt() ?? 0,
    tilesSaved: (j['tiles_saved'] as num?)?.toInt() ?? 0,
    truncated: j['truncated'] == true,
  );

  final List<RoadMapMarker> markers;
  final List<({double lat, double lng, int? maxSpeed})> cameras;
  final int tilesTotal;
  final int tilesSaved;
  final bool truncated;
}
