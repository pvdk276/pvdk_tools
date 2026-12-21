import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/events.dart';
import 'format.dart';

/// Thông báo nhắc sự kiện trước 1 ngày (thông báo cục bộ, chạy cả khi app đã đóng).
/// Hỗ trợ Android, iOS, macOS; nền tảng khác bỏ qua.
class Notifications {
  Notifications._();
  static final instance = Notifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  bool get supported =>
      !kIsWeb &&
      const {TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS}.contains(defaultTargetPlatform);

  Future<void> init() async {
    if (!supported || _ready) return;
    tzdata.initializeTimeZones();
    // Lịch quay Vietlott theo giờ Việt Nam.
    tz.setLocalLocation(tz.getLocation('Asia/Ho_Chi_Minh'));
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/launcher_icon'),
        iOS: darwin,
        macOS: darwin,
      ),
    );
    _ready = true;
  }

  /// Xin quyền hiển thị thông báo (Android 13+, iOS, macOS). Trả về false nếu bị từ chối.
  Future<bool> requestPermission() async {
    if (!supported) return false;
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) return await mac.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    return false;
  }

  /// Đặt (hoặc đặt lại) lời nhắc cho sự kiện. Bỏ qua nếu thời điểm nhắc đã qua.
  Future<void> schedule(CalendarEvent e) async {
    await cancelId(e.notificationId);
    if (!e.remind) return;
    final when = e.time == null ? 'Ngày mai' : 'Ngày mai lúc ${two(e.time! ~/ 60)}:${two(e.time! % 60)}';
    await _zoned(e.notificationId, e.title, [when, if (e.note.isNotEmpty) e.note].join(' · '), e.remindAt);
  }

  /// Nhắc dò vé: sau giờ quay khoảng 90 phút (lúc kho dữ liệu đã cập nhật kết quả).
  Future<void> remindResult({required String ticketId, required String title, required DateTime drawAt}) =>
      _zoned(resultId(ticketId), title, 'Đã có kết quả — mở app để dò vé trong Ví vé', drawAt.add(const Duration(minutes: 90)));

  static int resultId(String ticketId) => stableId('result:$ticketId');

  Future<void> _zoned(int id, String title, String body, DateTime at) async {
    if (!supported || !at.isAfter(DateTime.now())) return;
    await init();
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'calendar_reminders',
          'Nhắc lịch',
          channelDescription: 'Nhắc sự kiện trên lịch trước 1 ngày và nhắc dò vé',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
      // Không cần quyền báo thức chính xác; hệ thống có thể trễ vài phút.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  Future<void> cancelId(int id) async {
    if (!supported) return;
    await init();
    await _plugin.cancel(id: id);
  }

  Future<void> cancel(CalendarEvent e) => cancelId(e.notificationId);
}
