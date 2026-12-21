import '../core/format.dart';
import '../core/lunar.dart';
import '../data/games.dart';
import '../state/account_state.dart';

/// Lập lịch mua vé trên máy từ hồ sơ tử vi: chỉ lấy kỳ quay rơi vào ngày tốt với tuổi
/// (hoàng đạo, không xung, không Tam nương / Nguyệt kỵ), giờ mua là giờ hoàng đạo muộn nhất
/// trước giờ quay ít nhất 1 tiếng.
///
/// [includeNormal] thêm cả ngày bình thường (rating 1). Mỗi loại vé mua tối đa 1 lần / ngày.
List<ScheduleItem> planBuys({
  required int ageChi,
  required String menh,
  required int days,
  required Set<GameId> games,
  bool includeNormal = false,
  DateTime? from,
}) {
  final now = from ?? DateTime.now();
  final minRating = includeNormal ? 1 : 2;
  final out = <ScheduleItem>[];
  for (var d = 0; d < days; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    final info = DayInfo(day);
    final rating = info.rating(ageChi);
    if (rating < minRating) continue;
    final rel = info.relationTo(ageChi);
    for (final g in Game.all.where((g) => games.contains(g.id))) {
      // Lotto quay 2 lần / ngày: chọn kỳ có giờ hoàng đạo phù hợp, ưu tiên kỳ sớm.
      for (final slot in g.slotsOn(day)) {
        final buyHour = _buyHour(info, slot.hour);
        if (buyHour == null) continue;
        final buyAt = DateTime(day.year, day.month, day.day, buyHour);
        if (!buyAt.isAfter(now)) continue;
        final chi = kChi[((buyHour + 1) % 24) ~/ 2];
        out.add(
          ScheduleItem(
            date: day,
            time: '${two(buyHour)}:00',
            game: g.id.name,
            drawTime: '${two(slot.hour)}:00',
            reason: [
              'Ngày ${info.canChi}',
              info.hoangDao ? 'hoàng đạo (${info.star.$1})' : 'hắc đạo (${info.star.$1})',
              if (rel != null) '$rel tuổi',
              'giờ $chi hoàng đạo',
              'mệnh $menh',
            ].join(' · '),
          ),
        );
        break;
      }
    }
  }
  return out;
}

/// Giờ hoàng đạo muộn nhất (từ 6h) bắt đầu trước giờ quay ít nhất 1 tiếng; null nếu không có.
int? _buyHour(DayInfo info, int drawHour) {
  int? best;
  for (final (_, from) in info.goodHours) {
    if (from < 6 || from > drawHour - 1) continue;
    if (best == null || from > best) best = from;
  }
  return best;
}
