import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'api.dart';
import 'driving_mode.dart';
import 'location.dart';
import 'models.dart';

/// Theo dõi vị trí khi app đang mở và cập nhật thông tin đoạn đường (tên đường, biển tốc độ, dừng đỗ).
/// Dừng khi app xuống nền (không dùng vị trí chạy nền).
class RoadTracker extends ChangeNotifier with WidgetsBindingObserver {
  RoadTracker._();

  static final instance = RoadTracker._();

  /// Gọi máy chủ khi đi thêm ≥ 50 m hoặc sau 20 giây.
  static const _minMove = 50.0;
  static const _maxAge = Duration(seconds: 20);

  RoadInfo? info;
  Position? position;

  /// Tốc độ hiện tại (km/h), null khi GPS chưa có.
  double? get speedKmh {
    final s = position?.speed;
    if (s == null || s < 0) return null;
    // Đứng yên GPS vẫn trôi vài km/h: dưới 3 km/h coi như 0.
    return s * 3.6 < 3 ? 0 : s * 3.6;
  }

  bool get exceeding => info?.maxSpeed != null && (speedKmh ?? 0) > info!.maxSpeed! + 2;

  StreamSubscription<Position>? _sub;
  Position? _queriedAt;
  DateTime? _queriedTime;
  DateTime? _attemptTime;
  bool _busy = false;
  bool _started = false;

  /// Bắt đầu khi đã có quyền vị trí (gọi lại nhiều lần không sao).
  Future<void> start() async {
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addObserver(this);
    }
    if (_sub != null) return;
    final p = await Geolocator.checkPermission();
    if (p != LocationPermission.always && p != LocationPermission.whileInUse) return;
    _sub = LocationService.stream().listen(_onPosition, onError: (_) => _stop());
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      start();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _stop();
    }
  }

  void _onPosition(Position p) {
    position = p;
    notifyListeners();
    final last = _queriedAt;
    final moved = last == null ? double.infinity : LocationService.distance(last.latitude, last.longitude, p.latitude, p.longitude);
    final old = _queriedTime == null || DateTime.now().difference(_queriedTime!) > _maxAge;
    // Chế độ lái xe: cập nhật dày hơn để biển đổi kịp khi rẽ sang đường khác.
    final minMove = DrivingMode.instance.active ? 30.0 : _minMove;
    // Chưa có dữ liệu (vd mất mạng): thử lại cách nhau ≥ 5 giây, không phải mỗi giây theo GPS.
    final retry = info == null && (_attemptTime == null || DateTime.now().difference(_attemptTime!) > const Duration(seconds: 5));
    if (moved >= minMove || (old && moved >= 10) || retry) _query(p);
  }

  Future<void> _query(Position p) async {
    if (_busy) return;
    _busy = true;
    _attemptTime = DateTime.now();
    try {
      // Hướng chỉ tin được khi xe đang chạy (đứng yên GPS trả hướng ngẫu nhiên).
      final heading = p.speed > 2 && p.heading >= 0 ? p.heading : null;
      info = await NavApi.instance.road(lat: p.latitude, lng: p.longitude, heading: heading);
      _queriedAt = p;
      _queriedTime = DateTime.now();
      notifyListeners();
    } catch (_) {
      // Mất mạng: giữ thông tin cũ, lần cập nhật vị trí sau thử lại.
    } finally {
      _busy = false;
    }
  }
}
