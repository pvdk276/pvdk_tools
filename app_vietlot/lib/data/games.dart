import 'package:flutter/material.dart';

enum GameId { mega645, power655, lotto535 }

/// Định nghĩa một loại hình xổ số Vietlott.
class Game {
  const Game({
    required this.id,
    required this.name,
    required this.file,
    required this.mainCount,
    required this.maxNumber,
    required this.color,
    required this.weekdays,
    required this.hours,
    required this.scheduleText,
    this.specialMax,
    this.specialLabel,
    this.specialFromMain = false,
  });

  final GameId id;
  final String name;

  /// Tên file dữ liệu trong kho vietvudanh/vietlott-data.
  final String file;

  /// Số lượng số chính trong một kỳ quay (6 với 6/45, 6/55; 5 với 5/35).
  final int mainCount;

  /// Số lớn nhất (45, 55, 35).
  final int maxNumber;

  /// Số đặc biệt: Power 6/55 có số Power (1–55, khác 6 số chính), Lotto 5/35 có số đặc biệt 1–12.
  final int? specialMax;
  final String? specialLabel;
  final bool specialFromMain;

  final Color color;

  /// Ngày quay (DateTime.monday..sunday). Rỗng = quay mỗi ngày.
  final List<int> weekdays;

  /// Giờ quay trong ngày.
  final List<int> hours;
  final String scheduleText;

  bool get hasSpecial => specialMax != null;

  /// Người chơi có tự chọn số đặc biệt không. Lotto 5/35: có (1–12).
  /// Power 6/55: không — số Power do máy quay, chỉ dùng để xét Jackpot 2.
  bool get playerPicksSpecial => hasSpecial && !specialFromMain;

  /// Ngưỡng số nhỏ: số ≤ halfPoint là "nhỏ", còn lại là "lớn".
  int get halfPoint => maxNumber ~/ 2;

  /// Xác suất một số cụ thể xuất hiện trong một kỳ.
  double get pNumber => mainCount / maxNumber;

  String get dataUrl => 'https://raw.githubusercontent.com/vietvudanh/vietlott-data/master/data/$file.jsonl';

  /// Kỳ quay tiếp theo sau thời điểm [now] (theo giờ thiết bị).
  DateTime nextDraw(DateTime now) {
    for (var d = 0; d < 8; d++) {
      final day = DateTime(now.year, now.month, now.day + d);
      if (weekdays.isNotEmpty && !weekdays.contains(day.weekday)) continue;
      for (final h in hours) {
        final t = DateTime(day.year, day.month, day.day, h);
        if (t.isAfter(now)) return t;
      }
    }
    return now;
  }

  /// Các giờ quay trong ngày [d] (rỗng nếu không quay).
  List<DateTime> slotsOn(DateTime d) => weekdays.isNotEmpty && !weekdays.contains(d.weekday)
      ? const []
      : [for (final h in hours) DateTime(d.year, d.month, d.day, h)];

  /// Ước tính giờ quay của kỳ gần nhất trong dữ liệu: giờ quay cuối cùng của ngày [lastDate] mà đã qua.
  DateTime _lastSlot(DateTime lastDate, DateTime now) {
    final slots = slotsOn(lastDate).where((s) => !s.isAfter(now)).toList();
    return slots.isEmpty ? DateTime(lastDate.year, lastDate.month, lastDate.day, hours.last) : slots.last;
  }

  /// Mã kỳ của lần quay lúc [slot], tính từ kỳ gần nhất ([lastId] quay ngày [lastDate]).
  /// Đếm số giờ quay theo lịch; null nếu [slot] không phải giờ quay hoặc không sau kỳ gần nhất.
  int? drawIdAt(DateTime slot, int lastId, DateTime lastDate) {
    final last = _lastSlot(lastDate, DateTime.now());
    if (!slot.isAfter(last) || !slotsOn(slot).contains(slot)) return null;
    var id = lastId;
    for (var d = DateTime(last.year, last.month, last.day); !d.isAfter(slot); d = DateTime(d.year, d.month, d.day + 1)) {
      for (final s in slotsOn(d)) {
        if (s.isAfter(last) && !s.isAfter(slot)) id++;
      }
    }
    return id;
  }

  /// Giờ quay (ước tính) của kỳ [drawId] trong tương lai; null nếu kỳ đã quay.
  DateTime? slotOf(int drawId, int lastId, DateTime lastDate) {
    if (drawId <= lastId) return null;
    final last = _lastSlot(lastDate, DateTime.now());
    var id = lastId;
    for (var d = DateTime(last.year, last.month, last.day); id < drawId + 1; d = DateTime(d.year, d.month, d.day + 1)) {
      for (final s in slotsOn(d)) {
        if (s.isAfter(last) && ++id == drawId) return s;
      }
      if (d.difference(last).inDays > 400) return null;
    }
    return null;
  }

  static Game of(GameId id) => all.firstWhere((g) => g.id == id);

  static Game? byCode(String code) => all.where((g) => g.id.name == code).firstOrNull;

  static const all = <Game>[
    Game(
      id: GameId.mega645,
      name: 'Mega 6/45',
      file: 'power645',
      mainCount: 6,
      maxNumber: 45,
      color: Color(0xFFE5484D),
      weekdays: [DateTime.wednesday, DateTime.friday, DateTime.sunday],
      hours: [18],
      scheduleText: 'Thứ 4, 6, CN · 18:00',
    ),
    Game(
      id: GameId.power655,
      name: 'Power 6/55',
      file: 'power655',
      mainCount: 6,
      maxNumber: 55,
      specialMax: 55,
      specialLabel: 'Power',
      specialFromMain: true,
      color: Color(0xFFFF9500),
      weekdays: [DateTime.tuesday, DateTime.thursday, DateTime.saturday],
      hours: [18],
      scheduleText: 'Thứ 3, 5, 7 · 18:00',
    ),
    Game(
      id: GameId.lotto535,
      name: 'Lotto 5/35',
      file: 'power535',
      mainCount: 5,
      maxNumber: 35,
      specialMax: 12,
      specialLabel: 'ĐB',
      color: Color(0xFF30A46C),
      weekdays: [],
      hours: [13, 21],
      scheduleText: 'Hằng ngày · 13:00 & 21:00',
    ),
  ];
}
