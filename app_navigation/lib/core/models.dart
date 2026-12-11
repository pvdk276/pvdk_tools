import 'package:flutter/material.dart';

/// Nhóm địa điểm cố định (mã khớp VietmapService::CATEGORIES trên máy chủ).
class PlaceCategory {
  const PlaceCategory(this.code, this.label, this.icon, this.color);

  final String code;
  final String label;
  final IconData icon;
  final Color color;

  static const all = [
    PlaceCategory('fuel', 'Cây xăng', Icons.local_gas_station_rounded, Color(0xFFFF9500)),
    PlaceCategory('parking', 'Bãi đỗ xe', Icons.local_parking_rounded, Color(0xFF007AFF)),
    PlaceCategory('restaurant', 'Nhà hàng', Icons.restaurant_rounded, Color(0xFFFF3B30)),
    PlaceCategory('store', 'Cửa hàng', Icons.storefront_rounded, Color(0xFF34C759)),
  ];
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
  ChatMessage(this.role, this.content, {this.places = const []});

  final String role; // user | assistant
  final String content;
  final List<Place> places;

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

/// Thông tin đoạn đường đang đi (OpenStreetMap). null = chưa có dữ liệu — KHÔNG có nghĩa là không có biển.
class RoadInfo {
  const RoadInfo({this.street, this.ref, this.maxSpeed, this.minSpeed, this.stopping, this.source = 'none'});

  factory RoadInfo.fromJson(Map<String, dynamic> j) => RoadInfo(
    street: j['street'] as String?,
    ref: j['ref'] as String?,
    maxSpeed: _i(j['max_speed']),
    minSpeed: _i(j['min_speed']),
    stopping: j['stopping'] as String?,
    source: '${j['source'] ?? 'none'}',
  );

  final String? street;

  /// Số hiệu đường, vd "QL1A".
  final String? ref;
  final int? maxSpeed;
  final int? minSpeed;

  /// no_stopping (cấm dừng và đỗ) | no_parking (cấm đỗ) | allowed (được đỗ) | null (chưa có dữ liệu).
  final String? stopping;

  /// osm | none | unavailable (máy chủ dữ liệu đường đang lỗi).
  final String source;
}
