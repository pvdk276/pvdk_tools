import 'games.dart';

/// Giá trị Jackpot của một kỳ đã quay (từ trang kết quả vietlott.vn, qua backend).
class JackpotPoint {
  JackpotPoint.fromJson(Map<String, dynamic> j)
    : drawId = (j['draw_id'] as num).toInt(),
      date = DateTime.parse('${j['date']}'),
      jackpot = (j['jackpot'] as num).toInt(),
      jackpot2 = (j['jackpot2'] as num?)?.toInt(),
      winners = (j['winners'] as num?)?.toInt(),
      winners2 = (j['winners2'] as num?)?.toInt();

  final int drawId;
  final DateTime date;

  /// Jackpot / Jackpot 1 / Độc Đắc (đồng).
  final int jackpot;

  /// Jackpot 2 (Power 6/55).
  final int? jackpot2;

  /// Số người trúng giải lớn nhất; 0 = kỳ sau tiếp tục tích lũy.
  final int? winners;
  final int? winners2;

  bool get rolling => winners == 0;

  Map<String, dynamic> toJson() => {
    'draw_id': drawId,
    'date': '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
    'jackpot': jackpot,
    'jackpot2': jackpot2,
    'winners': winners,
    'winners2': winners2,
  };
}

/// Lịch sử Jackpot của một loại hình (cũ → mới).
class JackpotSeries {
  JackpotSeries(this.history);
  final List<JackpotPoint> history;

  JackpotPoint? get latest => history.isEmpty ? null : history.last;

  /// Mức khởi điểm sau khi có người trúng (null nếu không chắc).
  static int? startValue(GameId g) => switch (g) {
    GameId.mega645 => 12000000000,
    GameId.power655 => 30000000000,
    GameId.lotto535 => null,
  };

  /// Ước tính Jackpot kỳ tới: không ai trúng → ít nhất bằng kỳ trước; có người trúng → mức khởi điểm.
  int? estimateNext(GameId g) {
    final l = latest;
    if (l == null) return null;
    return l.rolling ? l.jackpot : startValue(g);
  }

  int? estimateNext2() {
    final l = latest;
    if (l?.jackpot2 == null) return null;
    return l!.winners2 == 0 ? l.jackpot2 : 3000000000;
  }

  static JackpotSeries fromJson(Map<String, dynamic>? j) => JackpotSeries([
    for (final x in (j?['history'] as List? ?? const []))
      if (x is Map) JackpotPoint.fromJson(x.cast<String, dynamic>()),
  ]);
}
