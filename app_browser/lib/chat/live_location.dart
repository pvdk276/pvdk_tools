import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/native.dart';
import '../core/store.dart';
import 'chat_models.dart';

/// Lấy vị trí và chia sẻ trực tiếp có thời hạn (15 / 60 phút).
///
/// Android giữ dịch vụ nền kèm thông báo "Đang chia sẻ vị trí" để vẫn gửi khi tắt màn hình. Máy chủ tự chặn khi hết giờ,
/// kể cả khi app không kịp dừng.
class LiveLocation extends ChangeNotifier {
  LiveLocation._();

  static final instance = LiveLocation._();

  static const _gap = Duration(seconds: 10);

  /// Đứng yên thì chỉ báo mỗi phút để người xem biết vẫn đang chia sẻ.
  static const _still = Duration(seconds: 60);
  static const _moved = 8.0;

  /// Tin đang chia sẻ từ máy này: mã tin → thời điểm hết hạn.
  final _active = <int, DateTime>{};
  StreamSubscription<Position>? _sub;
  Timer? _expire;
  Position? _lastSent;
  DateTime _lastAt = DateTime(2000);
  bool _sending = false;

  bool sharing(int id) => _active.containsKey(id);

  /// Mở lại app khi chưa hết giờ thì chia sẻ tiếp.
  void start() {
    Account.instance.addListener(() {
      if (!Account.instance.loggedIn && _active.isNotEmpty) {
        _active.clear();
        _changed();
      }
    });
    if (Native.isTv || !Account.instance.loggedIn) return;
    final saved = jsonDecode(prefs.getString('live_location') ?? '{}') as Map<String, dynamic>;
    for (final e in saved.entries) {
      _active[int.parse(e.key)] = DateTime.fromMillisecondsSinceEpoch(e.value as int);
    }
    if (_active.isNotEmpty) _changed();
  }

  /// Hỏi quyền nếu cần. Ném [ApiException] với lý do dễ hiểu.
  static Future<Position> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) throw ApiException('Hãy bật Vị trí (GPS) trên điện thoại.');
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied) throw ApiException('Chưa cho phép dùng vị trí.');
    if (p == LocationPermission.deniedForever) {
      throw ApiException('Vị trí đang bị chặn. Hãy cho phép trong Cài đặt của điện thoại.');
    }
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
    } catch (_) {
      // Trong nhà có thể không bắt được GPS: chỉ dùng vị trí cũ nếu còn mới, tránh gửi nhầm chỗ.
      final last = await Geolocator.getLastKnownPosition();
      if (last != null && DateTime.now().difference(last.timestamp) < const Duration(minutes: 5)) return last;
      throw ApiException('Chưa xác định được vị trí, thử lại ở nơi thoáng hơn.');
    }
  }

  static Map<String, Object?> json(Position p) => {'lat': p.latitude, 'lng': p.longitude, 'accuracy': p.accuracy};

  void track(ChatMessage m) {
    final until = m.location?.liveUntil;
    if (until == null) return;
    _active[m.id] = until;
    _changed();
  }

  /// Dừng trước hạn.
  Future<void> stop(int id) async {
    try {
      await Api.instance.delete('browser/chat/messages/$id/location');
    } on ApiException catch (e) {
      // 404 / 410: tin đã bị thu hồi hoặc đã hết giờ.
      if (e.status != 404 && e.status != 410) rethrow;
    }
    drop(id);
  }

  /// Ngừng gửi từ máy này (tin bị thu hồi, hết giờ).
  void drop(int id) {
    if (_active.remove(id) != null) _changed();
  }

  void _changed() {
    final now = DateTime.now();
    _active.removeWhere((_, until) => !until.isAfter(now));
    unawaited(
      _active.isEmpty
          ? prefs.remove('live_location')
          : prefs.setString(
              'live_location',
              jsonEncode({for (final e in _active.entries) '${e.key}': e.value.millisecondsSinceEpoch}),
            ),
    );
    _expire?.cancel();
    if (_active.isEmpty) {
      unawaited(_sub?.cancel());
      _sub = null;
      _lastSent = null;
    } else {
      final next = _active.values.reduce((a, b) => a.isBefore(b) ? a : b);
      _expire = Timer(next.difference(now) + const Duration(milliseconds: 200), _changed);
      _sub ??= Geolocator.getPositionStream(locationSettings: _settings())
          .listen(_onPosition, onError: (Object e) => debugPrint('LiveLocation: $e'));
    }
    notifyListeners();
  }

  static LocationSettings _settings() => Platform.isAndroid
      ? AndroidSettings(
          accuracy: LocationAccuracy.high,
          intervalDuration: _gap,
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Đang chia sẻ vị trí',
            notificationText: 'Gia đình đang thấy vị trí của bạn. Mở KP Browser để dừng.',
            notificationChannelName: 'Chia sẻ vị trí',
            notificationIcon: AndroidResource(name: 'launcher_icon', defType: 'mipmap'),
            enableWakeLock: true,
            setOngoing: true,
          ),
        )
      : Platform.isWindows
      ? const LocationSettings(accuracy: LocationAccuracy.high)
      : AppleSettings(
          accuracy: LocationAccuracy.high,
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
          pauseLocationUpdatesAutomatically: false,
        );

  Future<void> _onPosition(Position p) async {
    final now = DateTime.now();
    if (_active.values.any((until) => !until.isAfter(now))) _changed();
    final since = now.difference(_lastAt);
    final last = _lastSent;
    final far =
        last == null || Geolocator.distanceBetween(last.latitude, last.longitude, p.latitude, p.longitude) >= _moved;
    // iOS báo vị trí mỗi giây: tự giãn ra 10 giây. Trừ hao nửa giây vì nhịp của hệ thống không đều.
    if (_sending || since < _gap - const Duration(milliseconds: 500) || (!far && since < _still)) return;
    _sending = true;
    try {
      for (final id in _active.keys.toList()) {
        try {
          await Api.instance.put('browser/chat/messages/$id/location', json(p));
          _lastSent = p;
          _lastAt = now;
        } on ApiException catch (e) {
          if (const {403, 404, 410}.contains(e.status)) drop(id);
        }
      }
    } finally {
      _sending = false;
    }
  }
}
