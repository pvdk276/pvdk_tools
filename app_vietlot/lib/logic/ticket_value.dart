import '../data/games.dart';

/// Giá trị kỳ vọng của một vé 10.000đ theo cơ cấu giải chính thức và xác suất thật,
/// sau thuế TNCN (10% phần vượt 10 triệu của mỗi giải), CHƯA tính khả năng phải chia Jackpot.
const kTicketPrice = 10000;

double _c(int n, int k) {
  if (k < 0 || k > n) return 0;
  var r = 1.0;
  for (var i = 1; i <= k; i++) {
    r = r * (n - k + i) / i;
  }
  return r;
}

double _net(double prize) => prize > 10000000 ? prize - .1 * (prize - 10000000) : prize;

/// (xác suất, giá trị giải) của các giải cố định; giải Jackpot tính riêng.
List<(double, double)> _fixed(Game g, {int? jackpot2}) {
  switch (g.id) {
    case GameId.mega645:
      final t = _c(45, 6);
      double p(int k) => _c(6, k) * _c(39, 6 - k) / t;
      return [(p(3), 30000), (p(4), 300000), (p(5), 10000000)];
    case GameId.power655:
      final t = _c(55, 6);
      double p(int k) => _c(6, k) * _c(49, 6 - k) / t;
      // Trùng 5 số: số Power (quay từ 49 số còn lại) trùng số thứ 6 của vé → Jackpot 2 (xác suất 1/49).
      return [(p(3), 50000), (p(4), 500000), (p(5) * 48 / 49, 40000000), (p(5) / 49, (jackpot2 ?? 3000000000).toDouble())];
    case GameId.lotto535:
      final t = _c(35, 5);
      double p(int k) => _c(5, k) * _c(30, 5 - k) / t;
      const sp = 1 / 12;
      const no = 11 / 12;
      return [
        (p(5) * no, 10000000),
        (p(4) * sp, 5000000),
        (p(4) * no, 500000),
        (p(3) * sp, 100000),
        (p(3) * no, 30000),
        ((p(2) + p(1)) * sp, 10000),
      ];
  }
}

double _pJackpot(Game g) => switch (g.id) {
  GameId.mega645 => 1 / _c(45, 6),
  GameId.power655 => 1 / _c(55, 6),
  GameId.lotto535 => 1 / _c(35, 5) / 12,
};

/// Giá trị kỳ vọng (đồng) của một vé với Jackpot [jackpot].
double expectedValue(Game g, {required int jackpot, int? jackpot2}) {
  final fixed = _fixed(g, jackpot2: jackpot2).fold(0.0, (a, x) => a + x.$1 * _net(x.$2));
  return fixed + _pJackpot(g) * _net(jackpot.toDouble());
}

/// Jackpot tối thiểu để giá trị kỳ vọng của vé bằng giá vé (hòa vốn về lý thuyết).
int breakevenJackpot(Game g, {int? jackpot2}) {
  final fixed = _fixed(g, jackpot2: jackpot2).fold(0.0, (a, x) => a + x.$1 * _net(x.$2));
  final netNeeded = (kTicketPrice - fixed) / _pJackpot(g);
  // net = 0.9·x + 1 triệu với x > 10 triệu.
  return ((netNeeded - 1000000) / .9).round();
}

/// 17162110000 → "17,16 tỷ"
String fmtBillion(num v) => '${(v / 1e9).toStringAsFixed(2).replaceAll('.', ',')} tỷ';
