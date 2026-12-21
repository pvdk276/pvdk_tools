import 'analyzer.dart';

/// Nhận diện các dấu hiệu khiến một dãy số dễ được nhiều người cùng chọn.
/// Không ảnh hưởng xác suất trúng, nhưng nếu trúng Jackpot thì càng nhiều người cùng dãy càng phải chia giải.
///
/// Trả về danh sách lý do (rỗng = dãy ít phổ biến).
List<String> popularityFlags(List<int> numbers, Analysis a) {
  final g = a.game;
  final t = [...numbers]..sort();
  final flags = <String>[];

  // 1. Ngày sinh / ngày kỷ niệm: số 1–31.
  final above31 = t.where((n) => n > 31).length;
  final minAbove = g.maxNumber >= 45 ? 2 : 1;
  if (above31 < minAbove) flags.add('Hầu hết là số ngày sinh (≤31)');

  // 2. Dãy liên tiếp: 3 số liền nhau trở lên.
  var run = 1;
  var maxRun = 1;
  for (var i = 1; i < t.length; i++) {
    run = t[i] == t[i - 1] + 1 ? run + 1 : 1;
    if (run > maxRun) maxRun = run;
  }
  if (maxRun >= 3) flags.add('Có $maxRun số liên tiếp');

  // 3. Mẫu hình cách đều (vd 5-10-15-20).
  if (_longestProgression(t) >= 4) flags.add('Có mẫu hình cách đều');

  // 4. Cùng đuôi (cùng cột trên phiếu, vd 7-17-27-37) hoặc dồn một chục (vd 20–29).
  final byDigit = <int, int>{};
  final byTen = <int, int>{};
  for (final n in t) {
    byDigit[n % 10] = (byDigit[n % 10] ?? 0) + 1;
    byTen[n ~/ 10] = (byTen[n ~/ 10] ?? 0) + 1;
  }
  if (byDigit.values.any((c) => c >= 4)) flags.add('Nhiều số cùng đuôi');
  if (byTen.values.any((c) => c >= 4)) flags.add('Dồn vào một chục');

  // 5. Số "đẹp" đuôi 6, 8, 9.
  if (t.where((n) => const {6, 8, 9}.contains(n % 10)).length >= t.length - 1) {
    flags.add('Hầu hết là số đẹp (đuôi 6, 8, 9)');
  }

  // 6. Chép kỳ trước.
  if (a.history.isNotEmpty) {
    final last = a.history.last.main;
    if (t.where(last.contains).length >= 3) flags.add('Lặp nhiều số của kỳ trước');
  }

  // 7. Toàn số nóng — đúng thứ mà nhiều app/website "soi cầu" gợi ý.
  final hot = a.hottest.take(10).map((s) => s.n).toSet();
  if (t.where(hot.contains).length >= g.mainCount - 2) flags.add('Nhiều số nóng (app khác hay gợi ý)');

  // 8. Trùng nguyên một kết quả đã quay.
  if (a.pastKeys.contains(t.join('-'))) flags.add('Trùng kết quả một kỳ đã quay');

  return flags;
}

int _longestProgression(List<int> t) {
  final set = t.toSet();
  var best = t.isEmpty ? 0 : 1;
  for (var i = 0; i < t.length; i++) {
    for (var j = i + 1; j < t.length; j++) {
      final d = t[j] - t[i];
      var len = 2;
      var next = t[j] + d;
      while (set.contains(next)) {
        len++;
        next += d;
      }
      if (len > best) best = len;
    }
  }
  return best;
}
