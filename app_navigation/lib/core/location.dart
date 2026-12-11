import 'dart:io';

import 'package:geolocator/geolocator.dart';

class LocationException implements Exception {
  LocationException(this.message, {this.openSettings = false});

  final String message;

  /// true: người dùng đã từ chối hẳn → phải mở Cài đặt để cấp quyền.
  final bool openSettings;

  @override
  String toString() => message;
}

/// Vị trí khi đang mở app (không xin quyền chạy nền).
class LocationService {
  static Position? last;

  static Future<void> ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationException('Định vị (GPS) đang tắt. Bật định vị để tìm địa điểm gần bạn.');
    }
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied) {
      throw LocationException('Cần quyền vị trí để tìm địa điểm gần bạn và chỉ đường.');
    }
    if (p == LocationPermission.deniedForever) {
      throw LocationException('Quyền vị trí đã bị tắt. Mở Cài đặt để cấp lại.', openSettings: true);
    }
  }

  static Future<Position> current() async {
    await ensurePermission();
    try {
      last = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
      );
    } catch (_) {
      // Trong nhà / hầm xe GPS chậm: dùng vị trí gần nhất hệ điều hành còn nhớ.
      last = await Geolocator.getLastKnownPosition() ?? last;
      if (last == null) throw LocationException('Chưa lấy được vị trí. Thử lại ở nơi thoáng hơn.');
    }
    return last!;
  }

  /// Cập nhật mỗi giây (không lọc theo quãng đường): xe dừng đèn đỏ thì tốc độ về 0 ngay,
  /// thay vì giữ số cũ do không có điểm mới.
  static Stream<Position> stream() => Geolocator.getPositionStream(
    locationSettings: Platform.isAndroid
        ? AndroidSettings(accuracy: LocationAccuracy.bestForNavigation, intervalDuration: const Duration(seconds: 1))
        : const LocationSettings(accuracy: LocationAccuracy.bestForNavigation),
  ).map((p) => last = p);

  static double distance(double lat1, double lng1, double lat2, double lng2) =>
      Geolocator.distanceBetween(lat1, lng1, lat2, lng2);
}
