/// Băm FNV-1a 31 bit: ổn định giữa các lần chạy (khác String.hashCode).
int stableId(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

/// Sự kiện người dùng thêm vào lịch (vd lịch mua vé), có thể nhắc trước 1 ngày.
/// Lưu trên máy, đồng bộ lên tài khoản khi đăng nhập.
class CalendarEvent {
  CalendarEvent({
    required this.id,
    required this.date,
    required this.title,
    this.time,
    this.note = '',
    this.remind = true,
    DateTime? updatedAt,
    this.deleted = false,
  }) : updatedAt = updatedAt ?? DateTime.now().toUtc();

  /// uid đồng bộ.
  final String id;

  /// Ngày (00:00 giờ máy).
  final DateTime date;
  final String title;

  /// Giờ trong ngày (phút từ 0h); null = cả ngày.
  final int? time;
  final String note;

  /// Thông báo trước 1 ngày.
  final bool remind;

  /// Lần sửa cuối (UTC) — bản mới hơn thắng khi đồng bộ.
  final DateTime updatedAt;

  /// Đã xóa (giữ lại để báo máy khác xóa theo).
  final bool deleted;

  /// Thời điểm sự kiện (cả ngày → 8:00).
  DateTime get at => DateTime(date.year, date.month, date.day).add(Duration(minutes: time ?? 8 * 60));

  /// Thời điểm nhắc: trước sự kiện đúng 1 ngày.
  DateTime get remindAt => at.subtract(const Duration(days: 1));

  /// Id số cho thông báo hệ thống (ổn định theo id sự kiện, giữ nguyên giữa các lần mở app).
  int get notificationId => stableId('event:$id');

  /// Bản đánh dấu đã xóa (cập nhật thời điểm sửa).
  CalendarEvent tombstone() =>
      CalendarEvent(id: id, date: date, title: title, time: time, note: note, remind: remind, deleted: true);

  String get _ymd => '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': _ymd,
    'title': title,
    'time': time,
    'note': note,
    'remind': remind,
    'updated': updatedAt.millisecondsSinceEpoch,
    'deleted': deleted,
  };

  static CalendarEvent? fromJson(Map<String, dynamic> j) {
    final p = '${j['date']}'.split('-').map(int.tryParse).toList();
    if (p.length != 3 || p.contains(null) || j['title'] is! String) return null;
    return CalendarEvent(
      id: '${j['id']}',
      date: DateTime(p[0]!, p[1]!, p[2]!),
      title: j['title'] as String,
      time: (j['time'] as num?)?.toInt(),
      note: '${j['note'] ?? ''}',
      remind: j['remind'] != false,
      updatedAt: j['updated'] is num ? DateTime.fromMillisecondsSinceEpoch((j['updated'] as num).toInt(), isUtc: true) : null,
      deleted: j['deleted'] == true,
    );
  }

  /// Dạng gửi / nhận API đồng bộ (/vietlott/sync).
  Map<String, dynamic> toSync() => {
    'uid': id,
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'deleted': deleted,
    if (!deleted) ...{'date': _ymd, 'title': title, 'time': time, 'note': note, 'remind': remind},
  };

  static CalendarEvent? fromSync(Map<String, dynamic> j) {
    final updated = DateTime.tryParse('${j['updated_at']}')?.toUtc();
    final d = DateTime.tryParse('${j['date']}');
    final deleted = j['deleted'] == true;
    if (updated == null || (!deleted && (d == null || j['title'] is! String))) return null;
    return CalendarEvent(
      id: '${j['uid']}',
      date: d == null ? DateTime(2000) : DateTime(d.year, d.month, d.day),
      title: '${j['title'] ?? ''}',
      time: (j['time'] as num?)?.toInt(),
      note: '${j['note'] ?? ''}',
      remind: j['remind'] != false,
      updatedAt: updated,
      deleted: deleted,
    );
  }
}
