import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/notifications.dart';
import '../data/events.dart';

/// Sự kiện trên lịch (lưu trên máy, đồng bộ khi đăng nhập) + thông báo nhắc trước 1 ngày.
class EventsState extends ChangeNotifier {
  /// Mọi sự kiện kể cả đã xóa (tombstone, để đồng bộ việc xóa sang máy khác).
  List<CalendarEvent> _all = [];

  /// Gọi sau mỗi thay đổi cục bộ (AppState dùng để hẹn đồng bộ).
  VoidCallback? onLocalChange;

  /// Sự kiện đang hiển thị (chưa xóa), theo thời gian.
  List<CalendarEvent> get events => _all.where((e) => !e.deleted).toList();

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    try {
      final raw = p.getString('events');
      if (raw != null) {
        _all = [
          for (final j in jsonDecode(raw) as List)
            if (j is Map<String, dynamic>) ?CalendarEvent.fromJson(j),
        ];
      }
    } catch (_) {
      _all = [];
    }
    _sort();
    // Đặt lại lời nhắc (phòng khi máy xóa lịch hẹn, vd sau khi cài lại app).
    for (final e in events) {
      Notifications.instance.schedule(e);
    }
    notifyListeners();
  }

  List<CalendarEvent> on(DateTime d) =>
      events.where((e) => e.date.year == d.year && e.date.month == d.month && e.date.day == d.day).toList();

  /// Thêm hoặc cập nhật (theo id). Trả về false nếu lời nhắc không bật được vì thiếu quyền thông báo.
  Future<bool> save(CalendarEvent e) async {
    _all.removeWhere((x) => x.id == e.id);
    _all.add(e);
    _sort();
    await _persist(local: true);
    var granted = true;
    if (e.remind && Notifications.instance.supported) granted = await Notifications.instance.requestPermission();
    await Notifications.instance.schedule(e);
    return granted;
  }

  Future<void> remove(CalendarEvent e) async {
    final i = _all.indexWhere((x) => x.id == e.id);
    if (i < 0) return;
    _all[i] = e.tombstone();
    await _persist(local: true);
    await Notifications.instance.cancel(e);
  }

  /// Các mục (kể cả đã xóa) sửa sau [since] — để gửi lên máy chủ.
  List<CalendarEvent> changedSince(DateTime? since) =>
      _all.where((e) => since == null || e.updatedAt.isAfter(since)).toList();

  /// Gộp bản từ máy chủ: bản mới hơn thắng; đặt / hủy lời nhắc trên máy này cho phù hợp.
  Future<void> merge(List<CalendarEvent> remote) async {
    if (remote.isEmpty) return;
    for (final r in remote) {
      final i = _all.indexWhere((x) => x.id == r.id);
      if (i >= 0 && !r.updatedAt.isAfter(_all[i].updatedAt)) continue;
      if (i >= 0) {
        _all[i] = r;
      } else {
        _all.add(r);
      }
      r.deleted ? await Notifications.instance.cancel(r) : await Notifications.instance.schedule(r);
    }
    _sort();
    await _persist();
  }

  /// Bỏ các tombstone đã đồng bộ xong từ lâu.
  Future<void> pruneTombstones(DateTime syncedBefore) async {
    final cutoff = syncedBefore.subtract(const Duration(days: 30));
    final before = _all.length;
    _all.removeWhere((e) => e.deleted && e.updatedAt.isBefore(cutoff));
    if (_all.length != before) await _persist();
  }

  void _sort() => _all.sort((a, b) => a.at.compareTo(b.at));

  Future<void> _persist({bool local = false}) async {
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('events', jsonEncode([for (final e in _all) e.toJson()]));
    if (local) onLocalChange?.call();
  }
}
