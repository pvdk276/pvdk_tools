import 'dart:math';

/// Âm lịch Việt Nam (thuật toán Hồ Ngọc Đức, múi giờ +7) và các quy tắc ngày tốt / xấu dân gian.
/// Cùng thuật toán với backend_tools/app/Services/Vietlott/LunarCalendar.php để lịch và AI khớp nhau.

const kCan = ['Giáp', 'Ất', 'Bính', 'Đinh', 'Mậu', 'Kỷ', 'Canh', 'Tân', 'Nhâm', 'Quý'];
const kChi = ['Tý', 'Sửu', 'Dần', 'Mão', 'Thìn', 'Tỵ', 'Ngọ', 'Mùi', 'Thân', 'Dậu', 'Tuất', 'Hợi'];

/// 12 sao trực (true = hoàng đạo), bắt đầu từ Thanh Long.
const kStars = <(String, bool)>[
  ('Thanh Long', true), ('Minh Đường', true), ('Thiên Hình', false), ('Chu Tước', false),
  ('Kim Quỹ', true), ('Kim Đường', true), ('Bạch Hổ', false), ('Ngọc Đường', true),
  ('Thiên Lao', false), ('Huyền Vũ', false), ('Tư Mệnh', true), ('Câu Trận', false),
];

const _napAm = [
  'Hải Trung Kim', 'Lư Trung Hỏa', 'Đại Lâm Mộc', 'Lộ Bàng Thổ', 'Kiếm Phong Kim',
  'Sơn Đầu Hỏa', 'Giản Hạ Thủy', 'Thành Đầu Thổ', 'Bạch Lạp Kim', 'Dương Liễu Mộc',
  'Tuyền Trung Thủy', 'Ốc Thượng Thổ', 'Thích Lịch Hỏa', 'Tùng Bách Mộc', 'Trường Lưu Thủy',
  'Sa Trung Kim', 'Sơn Hạ Hỏa', 'Bình Địa Mộc', 'Bích Thượng Thổ', 'Kim Bạch Kim',
  'Phú Đăng Hỏa', 'Thiên Hà Thủy', 'Đại Trạch Thổ', 'Thoa Xuyến Kim', 'Tang Đố Mộc',
  'Đại Khê Thủy', 'Sa Trung Thổ', 'Thiên Thượng Hỏa', 'Thạch Lựu Mộc', 'Đại Hải Thủy',
];

class LunarDate {
  const LunarDate(this.day, this.month, this.year, this.leap);
  final int day;
  final int month;
  final int year;
  final bool leap;

  String get short => '$day/$month${leap ? 'N' : ''}';
}

String yearCanChi(int year) => '${kCan[(year + 6) % 10]} ${kChi[(year + 8) % 12]}';
int yearChi(int year) => (year + 8) % 12;
String napAm(int year) => _napAm[(((year - 4) % 60 + 60) % 60) ~/ 2];
String monthCanChi(int lunarMonth, int lunarYear) =>
    '${kCan[(lunarYear * 12 + lunarMonth + 3) % 10]} ${kChi[(lunarMonth + 1) % 12]}';

/// Tên canh giờ của giờ 0–23 (23h–1h là giờ Tý).
String hourChi(int hour) => kChi[((hour + 1) ~/ 2) % 12];

int julianDay(int y, int m, int d) {
  final a = (14 - m) ~/ 12;
  final yy = y + 4800 - a;
  final mm = m + 12 * a - 3;
  return d + (153 * mm + 2) ~/ 5 + 365 * yy + yy ~/ 4 - yy ~/ 100 + yy ~/ 400 - 32045;
}

int _newMoonDay(int k, double tz) {
  final t = k / 1236.85;
  final t2 = t * t;
  final t3 = t2 * t;
  const dr = pi / 180;
  var jd1 = 2415020.75933 + 29.53058868 * k + 0.0001178 * t2 - 0.000000155 * t3;
  jd1 += 0.00033 * sin((166.56 + 132.87 * t - 0.009173 * t2) * dr);
  final m = 359.2242 + 29.10535608 * k - 0.0000333 * t2 - 0.00000347 * t3;
  final mpr = 306.0253 + 385.81691806 * k + 0.0107306 * t2 + 0.00001236 * t3;
  final f = 21.2964 + 390.67050646 * k - 0.0016528 * t2 - 0.00000239 * t3;
  var c1 = (0.1734 - 0.000393 * t) * sin(m * dr) + 0.0021 * sin(2 * dr * m);
  c1 = c1 - 0.4068 * sin(mpr * dr) + 0.0161 * sin(dr * 2 * mpr);
  c1 = c1 - 0.0004 * sin(dr * 3 * mpr);
  c1 = c1 + 0.0104 * sin(dr * 2 * f) - 0.0051 * sin(dr * (m + mpr));
  c1 = c1 - 0.0074 * sin(dr * (m - mpr)) + 0.0004 * sin(dr * (2 * f + m));
  c1 = c1 - 0.0004 * sin(dr * (2 * f - m)) - 0.0006 * sin(dr * (2 * f + mpr));
  c1 = c1 + 0.0010 * sin(dr * (2 * f - mpr)) + 0.0005 * sin(dr * (2 * mpr + m));
  final deltaT = t < -11
      ? 0.001 + 0.000839 * t + 0.0002261 * t2 - 0.00000845 * t3 - 0.000000081 * t * t3
      : -0.000278 + 0.000265 * t + 0.000262 * t2;
  return (jd1 + c1 - deltaT + 0.5 + tz / 24).floor();
}

int _sunLongitude(int jdn, double tz) {
  final t = (jdn - 2451545.5 - tz / 24) / 36525;
  final t2 = t * t;
  const dr = pi / 180;
  final m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2;
  final l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2;
  var dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * sin(dr * m);
  dl = dl + (0.019993 - 0.000101 * t) * sin(dr * 2 * m) + 0.000290 * sin(dr * 3 * m);
  var l = (l0 + dl) * dr;
  l = l - pi * 2 * (l / (pi * 2)).floor();
  return (l / pi * 6).floor();
}

int _lunarMonth11(int y, double tz) {
  final off = julianDay(y, 12, 31) - 2415021;
  final k = (off / 29.530588853).floor();
  var nm = _newMoonDay(k, tz);
  if (_sunLongitude(nm, tz) >= 9) nm = _newMoonDay(k - 1, tz);
  return nm;
}

int _leapMonthOffset(int a11, double tz) {
  final k = ((a11 - 2415021.076998695) / 29.530588853 + 0.5).floor();
  var i = 1;
  var arc = _sunLongitude(_newMoonDay(k + i, tz), tz);
  int last;
  do {
    last = arc;
    i++;
    arc = _sunLongitude(_newMoonDay(k + i, tz), tz);
  } while (arc != last && i < 14);
  return i - 1;
}

final _cache = <int, LunarDate>{};

LunarDate toLunar(DateTime date) {
  final dayNumber = julianDay(date.year, date.month, date.day);
  return _cache.putIfAbsent(dayNumber, () {
    const tz = 7.0;
    final y = date.year;
    final k = ((dayNumber - 2415021.076998695) / 29.530588853).floor();
    var monthStart = _newMoonDay(k + 1, tz);
    if (monthStart > dayNumber) monthStart = _newMoonDay(k, tz);
    var a11 = _lunarMonth11(y, tz);
    var b11 = a11;
    int lunarYear;
    if (a11 >= monthStart) {
      lunarYear = y;
      a11 = _lunarMonth11(y - 1, tz);
    } else {
      lunarYear = y + 1;
      b11 = _lunarMonth11(y + 1, tz);
    }
    final lunarDay = dayNumber - monthStart + 1;
    final diff = ((monthStart - a11) / 29).floor();
    var leap = false;
    var lunarMonth = diff + 11;
    if (b11 - a11 > 365) {
      final leapDiff = _leapMonthOffset(a11, tz);
      if (diff >= leapDiff) {
        lunarMonth = diff + 10;
        leap = diff == leapDiff;
      }
    }
    if (lunarMonth > 12) lunarMonth -= 12;
    if (lunarMonth >= 11 && diff < 4) lunarYear--;
    return LunarDate(lunarDay, lunarMonth, lunarYear, leap);
  });
}

/// Thông tin tốt / xấu của một ngày dương lịch.
class DayInfo {
  DayInfo(this.date) : lunar = toLunar(date) {
    final jd = julianDay(date.year, date.month, date.day);
    dayCan = (jd + 9) % 10;
    dayChi = (jd + 1) % 12;
    star = kStars[(dayChi - ((lunar.month - 1) % 6) * 2 + 12) % 12];
  }

  final DateTime date;
  final LunarDate lunar;
  late final int dayCan;
  late final int dayChi;
  late final (String, bool) star;

  String get canChi => '${kCan[dayCan]} ${kChi[dayChi]}';
  bool get hoangDao => star.$2;

  /// Tam nương (3, 7, 13, 18, 22, 27) hoặc Nguyệt kỵ (5, 14, 23) theo ngày âm.
  String? get badLunar => const {3, 7, 13, 18, 22, 27}.contains(lunar.day)
      ? 'Tam nương'
      : const {5, 14, 23}.contains(lunar.day)
      ? 'Nguyệt kỵ'
      : null;

  /// Giờ hoàng đạo: (chi, giờ bắt đầu) — mỗi canh giờ dài 2 tiếng.
  List<(String, int)> get goodHours {
    final start = (8 + 2 * (dayChi % 6)) % 12;
    return [
      for (var h = 0; h < 12; h++)
        if (kStars[(h - start + 12) % 12].$2) (kChi[h], (h * 2 + 23) % 24),
    ];
  }

  /// Quan hệ với tuổi (chi năm sinh): 'xung' | 'lục hợp' | 'tam hợp' | null.
  String? relationTo(int ageChi) {
    final diff = (dayChi - ageChi + 12) % 12;
    if (diff == 6) return 'xung';
    if ((dayChi + ageChi) % 12 == 1) return 'lục hợp';
    if (diff == 4 || diff == 8) return 'tam hợp';
    return null;
  }

  /// Đánh giá chung: 2 tốt, 1 bình thường, 0 xấu.
  int rating([int? ageChi]) {
    final rel = ageChi == null ? null : relationTo(ageChi);
    if (rel == 'xung') return 0;
    if (badLunar != null) return hoangDao ? 1 : 0;
    if (hoangDao) return 2;
    return rel != null ? 1 : 0;
  }
}
