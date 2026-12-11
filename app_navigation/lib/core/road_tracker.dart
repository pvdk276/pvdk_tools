import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'api.dart';
import 'driving_mode.dart';
import 'location.dart';
import 'nearby_cache.dart';
import 'models.dart';
import 'notes.dart';
import 'road_area.dart';
import 'settings.dart';

/// Theo dõi vị trí khi app đang mở và cập nhật thông tin đoạn đường (tên đường, biển tốc độ, dừng đỗ).
/// Dừng khi app xuống nền (không dùng vị trí chạy nền).
class RoadTracker extends ChangeNotifier with WidgetsBindingObserver {
  RoadTracker._();

  static final instance = RoadTracker._();

  /// Gọi máy chủ khi đi thêm ≥ 50 m hoặc sau 20 giây.
  static const _minMove = 50.0;
  static const _maxAge = Duration(seconds: 20);

  /// Thông tin đoạn đường để hiển thị (đã bỏ các biển người dùng ẩn trong Cài đặt).
  RoadInfo? info;

  /// Dữ liệu gốc: cảnh báo vượt tốc độ vẫn dùng tốc độ tối đa kể cả khi ẩn biển này.
  RoadInfo? _raw;
  Position? position;

  /// Ghi chú của người dùng ở phía trước (≤ 200 m), cập nhật mỗi lần có vị trí mới.
  NoteAhead? noteAhead;

  /// Tốc độ hiện tại (km/h), null khi GPS chưa có.
  double? get speedKmh {
    final s = position?.speed;
    if (s == null || s < 0) return null;
    // Đứng yên GPS vẫn trôi vài km/h: dưới 3 km/h coi như 0.
    return s * 3.6 < 3 ? 0 : s * 3.6;
  }

  /// Đang mất mạng: thông tin đường lấy từ dữ liệu đã tải trước (RoadArea).
  bool get offline => _offlineUntil != null;

  bool get exceeding => AppSettings.instance.speedWarning && _raw?.maxSpeed != null && (speedKmh ?? 0) > _raw!.maxSpeed! + 2;

  StreamSubscription<Position>? _sub;
  Position? _queriedAt;
  DateTime? _queriedTime;
  DateTime? _attemptTime;

  /// Mất mạng: tra dữ liệu tải trước, thử lại mạng sau thời điểm này.
  DateTime? _offlineUntil;
  bool _busy = false;
  bool _started = false;

  /// Bắt đầu khi đã có quyền vị trí (gọi lại nhiều lần không sao).
  Future<void> start() async {
    if (!_started) {
      _started = true;
      // Đổi biển ẩn / hiện trong Cài đặt: áp dụng ngay, không chờ lần tra đường sau.
      AppSettings.instance.addListener(() {
        if (_raw != null) {
          info = _filter(_raw!);
          notifyListeners();
        }
      });
      WidgetsBinding.instance.addObserver(this);
    }
    if (_sub != null) return;
    await Notes.instance.load();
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
    noteAhead = AppSettings.instance.noteAlerts ? Notes.instance.ahead(p) : null;
    RoadArea.instance.prefetch(p);
    if (DrivingMode.instance.active && AppSettings.instance.prefetchPlaces) NearbyCache.instance.prefetchWhileDriving(p.latitude, p.longitude);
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
    // Hướng chỉ tin được khi xe đang chạy (đứng yên GPS trả hướng ngẫu nhiên).
    final heading = p.speed > 2 && p.heading >= 0 ? p.heading : null;
    try {
      // Vừa mất mạng: dùng dữ liệu tải trước ngay, không đợi timeout mỗi lần.
      if (_offlineUntil != null && DateTime.now().isBefore(_offlineUntil!)) {
        _useLocal(p, heading);
        return;
      }
      _raw = await NavApi.instance.road(lat: p.latitude, lng: p.longitude, heading: heading);
      info = _filter(_raw!);
      _offlineUntil = null;
      _queriedAt = p;
      _queriedTime = DateTime.now();
      notifyListeners();
    } on ApiException catch (e) {
      if (e.network) {
        // Mất mạng (hầm, đèo...): thử lại mạng sau 20 giây, trong lúc đó tra trên máy.
        _offlineUntil = DateTime.now().add(const Duration(seconds: 20));
        _useLocal(p, heading);
      }
    } catch (_) {
      // Lỗi khác: giữ thông tin cũ, lần cập nhật vị trí sau thử lại.
    } finally {
      _busy = false;
    }
  }

  /// Bỏ các biển người dùng đã ẩn trong Cài đặt.
  static RoadInfo _filter(RoadInfo i) {
    final s = AppSettings.instance;
    if (s.hiddenSigns.isEmpty) return i;
    return RoadInfo(
      street: i.street,
      ref: i.ref,
      maxSpeed: s.signVisible('max_speed') ? i.maxSpeed : null,
      minSpeed: s.signVisible('min_speed') ? i.minSpeed : null,
      stopping: i.stopping != null && s.signVisible(i.stopping!) ? i.stopping : null,
      signs: [for (final x in i.signs) if (s.signVisible(x.code)) x],
      source: i.source,
    );
  }

  /// Tra từ dữ liệu đã tải trước. Chưa tải ô này thì giữ thông tin cũ (vẫn hiện "mất mạng").
  void _useLocal(Position p, double? heading) {
    final local = RoadArea.instance.match(p.latitude, p.longitude, heading);
    if (local != null) {
      _raw = local;
      info = _filter(local);
      _queriedAt = p;
      _queriedTime = DateTime.now();
    }
    notifyListeners();
  }
}
