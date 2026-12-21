import '../data/draw.dart';
import '../data/games.dart';

/// Kết quả dò một vé với một kỳ quay.
class PrizeResult {
  const PrizeResult({required this.hits, required this.specialHit, this.name, this.amount});

  /// Số lượng số chính trùng.
  final int hits;

  /// Trùng số đặc biệt (Lotto 5/35: số ĐB; Power 6/55: số Power nằm trong dãy của vé).
  final bool specialHit;

  /// Tên giải nếu chắc chắn trúng.
  final String? name;

  /// Tiền thưởng cố định (null với Jackpot — giá trị thay đổi theo kỳ).
  final int? amount;

  bool get won => name != null;
}

PrizeResult checkTicket(Game g, List<int> numbers, int? special, Draw d) {
  final hits = d.main.where(numbers.contains).length;
  switch (g.id) {
    case GameId.mega645:
      final (name, amount) = switch (hits) {
        6 => ('Jackpot', null),
        5 => ('Giải Nhất', 10000000),
        4 => ('Giải Nhì', 300000),
        3 => ('Giải Ba', 30000),
        _ => (null, null),
      };
      return PrizeResult(hits: hits, specialHit: false, name: name, amount: amount);
    case GameId.power655:
      final powerHit = d.special != null && numbers.contains(d.special);
      final (name, amount) = switch (hits) {
        6 => ('Jackpot 1', null),
        5 when powerHit => ('Jackpot 2', null),
        5 => ('Giải Nhất', 40000000),
        4 => ('Giải Nhì', 500000),
        3 => ('Giải Ba', 50000),
        _ => (null, null),
      };
      return PrizeResult(hits: hits, specialHit: powerHit, name: name, amount: amount);
    case GameId.lotto535:
      final spHit = special != null && special == d.special;
      // Cơ cấu giải Lotto 5/35 (vietlott.vn).
      final (name, amount) = switch ((hits, spHit)) {
        (5, true) => ('Độc Đắc', null),
        (5, false) => ('Giải Nhất', 10000000),
        (4, true) => ('Giải Nhì', 5000000),
        (4, false) => ('Giải Ba', 500000),
        (3, true) => ('Giải Tư', 100000),
        (3, false) => ('Giải Năm', 30000),
        (1 || 2, true) => ('Khuyến Khích', 10000),
        _ => (null, null),
      };
      return PrizeResult(hits: hits, specialHit: spHit, name: name, amount: amount);
  }
}
