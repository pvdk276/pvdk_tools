import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'api.dart';
import 'custom_signs.dart';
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

  /// Kết quả máy chủ chỉ ưu tiên khi xe còn cách điểm hỏi ≤ 25 m và chưa quá 15 giây; ngoài ra dùng kết quả tra
  /// ngay trên máy (dữ liệu đường đã tải) để thông tin đổi tức thì, không chờ mạng.
  static const _serverMove = 25.0;
  static const _serverAge = Duration(seconds: 15);

  /// Mất mạng: thử lại mạng sau khoảng này (có request khác thành công thì chuyển online ngay).
  static const _offlineRetry = Duration(seconds: 10);

  /// Thông tin đoạn đường để hiển thị (đã bỏ các biển người dùng ẩn trong Cài đặt).
  RoadInfo? info;

  /// Dữ liệu gốc (đã áp biển tự thêm): cảnh báo vượt tốc độ vẫn dùng tốc độ tối đa kể cả khi ẩn biển này.
  RoadInfo? _raw;

  /// Biển thực sự áp dụng ở đoạn này (chưa bỏ biển ẩn trong Cài đặt) — để kiểm tra trùng khi đặt biển nhanh.
  RoadInfo? get applied => _raw;

  /// Thông tin đường gốc (máy chủ / trên máy) trước khi áp biển tự thêm.
  RoadInfo? get base => _base;

  /// Thông tin đường trước khi áp biển tự thêm (máy chủ hoặc tra trên máy).
  RoadInfo? _base;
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

  /// Kết quả máy chủ gần nhất và vị trí / thời điểm hỏi.
  RoadInfo? _server;
  Position? _serverAt;
  DateTime? _serverTime;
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
      NavApi.instance.online.addListener(_onlineChanged);
      // Thêm / sửa / xóa biển trong Cài đặt: áp dụng ngay.
      CustomSigns.instance.addListener(() {
        final p = position;
        if (p == null) return;
        _pick(p, _heading(p));
        notifyListeners();
      });
    }
    if (_sub != null) return;
    await Notes.instance.load();
    await CustomSigns.instance.load();
    final p = await Geolocator.checkPermission();
    if (p != LocationPermission.always && p != LocationPermission.whileInUse) return;
    _sub = LocationService.stream().listen(_onPosition, onError: (_) => _stop());
  }

  /// Có mạng lại (bất kỳ request nào trả lời): bỏ chế độ mất mạng và hỏi máy chủ ngay.
  void _onlineChanged() {
    if (!NavApi.instance.online.value || _offlineUntil == null) return;
    _offlineUntil = null;
    RoadArea.instance.retryFailed();
    final p = position;
    if (p != null) {
      _pick(p, _heading(p));
      notifyListeners();
      _query(p);
    }
  }

  /// Hướng chỉ tin được khi xe đang chạy (đứng yên GPS trả hướng ngẫu nhiên).
  static double? _heading(Position p) => p.speed > 2 && p.heading >= 0 ? p.heading : null;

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
    // Tra ngay trên máy ở mỗi lần có vị trí (vài ms): biển đổi tức thì khi rẽ, vào hầm, mất mạng.
    _pick(p, _heading(p));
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
    // Mất mạng: không gọi (tránh chờ timeout), thông tin đã tra trên máy ở _pick.
    if (_offlineUntil != null && DateTime.now().isBefore(_offlineUntil!)) return;
    _busy = true;
    _attemptTime = DateTime.now();
    try {
      final r = await NavApi.instance.road(lat: p.latitude, lng: p.longitude, heading: _heading(p));
      _server = r;
      _serverAt = p;
      _serverTime = DateTime.now();
      _offlineUntil = null;
      _queriedAt = p;
      _queriedTime = DateTime.now();
    } on ApiException catch (e) {
      // Mất mạng (hầm, đèo...): dùng dữ liệu trên máy, thử lại mạng sau 10 giây.
      if (e.network) _offlineUntil = DateTime.now().add(_offlineRetry);
    } catch (_) {
      // Lỗi khác: giữ thông tin cũ, lần cập nhật vị trí sau thử lại.
    } finally {
      _busy = false;
    }
    final now = position ?? p;
    _pick(now, _heading(now));
    notifyListeners();
  }

  /// Chọn thông tin hiển thị: kết quả máy chủ nếu còn đúng chỗ, không thì tra trên máy, cuối cùng giữ kết quả cũ.
  void _pick(Position p, double? heading) {
    final s = _server;
    final serverOk = s != null &&
        s.source != 'unavailable' &&
        DateTime.now().difference(_serverTime!) < _serverAge &&
        LocationService.distance(_serverAt!.latitude, _serverAt!.longitude, p.latitude, p.longitude) <= _serverMove;
    RoadInfo? pick;
    if (serverOk) {
      pick = s;
    } else {
      final local = RoadArea.instance.match(p.latitude, p.longitude, heading);
      if (local != null && local.street != null) {
        pick = local.copyWith(source: offline ? 'offline' : 'saved');
      } else if (offline) {
        pick = local ?? _base?.copyWith(source: 'offline');
      } else {
        pick = s;
      }
    }
    if (pick != null) _base = pick;
    final applied = CustomSigns.instance.apply(_base, p, heading);
    if (applied != null) {
      _raw = applied;
      info = _filter(applied);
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
}
