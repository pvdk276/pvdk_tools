import 'dart:math';

import '../data/draw.dart';
import '../data/games.dart';
import 'menh.dart';
import 'popularity.dart';

/// Chiến lược chấm điểm số (tham khảo, ở tab Thống kê): trọng số cho (tần suất gần đây, tần suất cả cửa sổ, độ gan).
enum Strategy {
  balanced('Cân bằng', 'Kết hợp số hay về gần đây, tần suất và số lâu chưa về.', .40, .30, .30),
  hot('Nóng', 'Ưu tiên số về nhiều, đặc biệt trong các kỳ gần đây.', .60, .35, .05),
  cold('Gan', 'Ưu tiên số lâu chưa về (theo thuyết "đến lượt").', .10, .10, .80);

  const Strategy(this.label, this.description, this.wRecent, this.wFreq, this.wOverdue);
  final String label;
  final String description;
  final double wRecent;
  final double wFreq;
  final double wOverdue;
}

/// Cách chọn số ở tab Chọn số. Cả hai đều loại dãy dễ bị nhiều người cùng chọn.
enum PickMode {
  random(
    'Ít trùng',
    'Ngẫu nhiên hoàn toàn (mọi dãy có cùng xác suất trúng), loại các dãy nhiều người hay chọn '
        'như ngày sinh, mẫu hình, số đẹp, số nóng, chép kỳ trước. Nếu trúng Jackpot sẽ ít phải chia giải.',
  ),
  menh(
    'Hợp mệnh',
    'Ưu tiên số có đuôi hợp mệnh của bạn (theo Hà Đồ), vẫn loại các dãy nhiều người hay chọn. '
        'Mang tính phong thủy, không làm thay đổi xác suất trúng.',
  );

  const PickMode(this.label, this.description);
  final String label;
  final String description;
}

class NumberStat {
  NumberStat(this.n);
  final int n;

  /// Số lần về trong cửa sổ phân tích.
  int freq = 0;

  /// Tần suất có trọng số thời gian (kỳ gần nặng hơn).
  double ewma = 0;

  /// Số kỳ liên tiếp chưa về tính đến kỳ mới nhất (trên toàn lịch sử).
  int gap = 0;

  /// Chuỗi gan dài nhất trong cửa sổ.
  int maxGap = 0;

  /// Độ lệch chuẩn hóa so với kỳ vọng ngẫu nhiên (>0: về nhiều hơn kỳ vọng).
  double z = 0;

  /// Điểm tổng hợp 0..1 theo chiến lược.
  double score = 0;
}

class PairStat {
  const PairStat(this.a, this.b, this.count);
  final int a;
  final int b;
  final int count;
}

/// Phân bố một đại lượng rời rạc (số số lẻ, số số nhỏ…) trong cửa sổ.
class Distribution {
  Distribution(this.counts, this.total);
  final Map<int, int> counts;
  final int total;

  /// Các giá trị phổ biến nhất, cộng dồn đủ [coverage] tỉ lệ các kỳ.
  Set<int> common([double coverage = .8]) {
    final e = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final out = <int>{};
    var acc = 0;
    for (final x in e) {
      out.add(x.key);
      acc += x.value;
      if (acc >= total * coverage) break;
    }
    return out;
  }
}

class Analysis {
  Analysis._({
    required this.game,
    required this.history,
    required this.window,
    required this.strategy,
    required this.stats,
    required this.specialStats,
    required this.pairs,
    required this.sums,
    required this.odd,
    required this.low,
  });

  final Game game;

  /// Toàn bộ lịch sử (cũ → mới).
  final List<Draw> history;

  /// Các kỳ nằm trong cửa sổ phân tích.
  final List<Draw> window;
  final Strategy strategy;

  /// stats[n - 1] là thống kê của số n.
  final List<NumberStat> stats;

  /// Thống kê số đặc biệt (Power / ĐB), rỗng nếu loại hình không có.
  final List<NumberStat> specialStats;

  /// Các cặp số hay về cùng nhau, giảm dần.
  final List<PairStat> pairs;

  /// Tổng các số chính của từng kỳ, đã sắp xếp.
  final List<int> sums;
  final Distribution odd;
  final Distribution low;

  late final Map<int, int> _pairMap = {for (final p in pairs) _pk(p.a, p.b): p.count};
  late final int maxPair = pairs.isEmpty ? 1 : pairs.first.count;
  late final Set<String> pastKeys = {for (final d in history) d.key};

  static int _pk(int a, int b) => a < b ? a * 100 + b : b * 100 + a;

  int pairCount(int a, int b) => _pairMap[_pk(a, b)] ?? 0;

  double get sumMean => sums.isEmpty ? 0 : sums.reduce((a, b) => a + b) / sums.length;
  int sumQuantile(double q) => sums.isEmpty ? 0 : sums[((sums.length - 1) * q).round()];

  /// Các số xếp theo điểm giảm dần.
  List<NumberStat> get ranked => [...stats]..sort((a, b) => b.score.compareTo(a.score));
  List<NumberStat> get rankedSpecial => [...specialStats]..sort((a, b) => b.score.compareTo(a.score));
  List<NumberStat> get hottest => [...stats]..sort((a, b) => b.freq != a.freq ? b.freq.compareTo(a.freq) : b.ewma.compareTo(a.ewma));
  List<NumberStat> get coldest => [...stats]..sort((a, b) => b.gap.compareTo(a.gap));

  static Analysis build(
    Game g,
    List<Draw> history, {
    required int window,
    required Strategy strategy,
    bool withPairs = true,
  }) {
    final win = window <= 0 || window >= history.length ? history : history.sublist(history.length - window);
    final stats = _numberStats(
      win.map((d) => d.main).toList(),
      history.map((d) => d.main).toList(),
      g.maxNumber,
      g.mainCount,
      strategy,
    );
    final special = g.hasSpecial
        ? _numberStats(
            [for (final d in win) if (d.special != null) [d.special!]],
            [for (final d in history) if (d.special != null) [d.special!]],
            g.specialMax!,
            1,
            strategy,
          )
        : <NumberStat>[];

    final pairs = <PairStat>[];
    if (withPairs) {
      final m = <int, int>{};
      for (final d in win) {
        final x = d.main;
        for (var i = 0; i < x.length; i++) {
          for (var j = i + 1; j < x.length; j++) {
            final k = _pk(x[i], x[j]);
            m[k] = (m[k] ?? 0) + 1;
          }
        }
      }
      m.forEach((k, v) => pairs.add(PairStat(k ~/ 100, k % 100, v)));
      pairs.sort((a, b) => b.count.compareTo(a.count));
    }

    final sums = [for (final d in win) d.main.fold<int>(0, (a, b) => a + b)]..sort();
    final odd = <int, int>{};
    final low = <int, int>{};
    for (final d in win) {
      final o = d.main.where((n) => n.isOdd).length;
      final l = d.main.where((n) => n <= g.halfPoint).length;
      odd[o] = (odd[o] ?? 0) + 1;
      low[l] = (low[l] ?? 0) + 1;
    }

    return Analysis._(
      game: g,
      history: history,
      window: win,
      strategy: strategy,
      stats: stats,
      specialStats: special,
      pairs: pairs,
      sums: sums,
      odd: Distribution(odd, win.length),
      low: Distribution(low, win.length),
    );
  }

  /// Tính thống kê cho các số 1..[maxN], mỗi kỳ có [k] số.
  static List<NumberStat> _numberStats(
    List<List<int>> win,
    List<List<int>> all,
    int maxN,
    int k,
    Strategy s,
  ) {
    final stats = List.generate(maxN, (i) => NumberStat(i + 1));
    final n = win.length;
    final halfLife = max(8.0, n / 4);
    final decay = pow(.5, 1 / halfLife).toDouble();
    final last = List.filled(maxN + 1, -1);
    for (var i = 0; i < n; i++) {
      for (final st in stats) {
        st.ewma *= decay;
      }
      for (final x in win[i]) {
        if (x < 1 || x > maxN) continue;
        final st = stats[x - 1];
        st.freq++;
        st.ewma += 1;
        st.maxGap = max(st.maxGap, i - last[x] - 1);
        last[x] = i;
      }
    }
    for (final st in stats) {
      st.maxGap = max(st.maxGap, n - 1 - last[st.n]);
    }

    // Gan hiện tại trên toàn lịch sử.
    final found = List.filled(maxN + 1, false);
    var remaining = maxN;
    for (final st in stats) {
      st.gap = all.length;
    }
    for (var i = all.length - 1; i >= 0 && remaining > 0; i--) {
      for (final x in all[i]) {
        if (x < 1 || x > maxN || found[x]) continue;
        found[x] = true;
        remaining--;
        stats[x - 1].gap = all.length - 1 - i;
      }
    }

    final p = k / maxN;
    final expected = n * p;
    final sd = sqrt(max(n * p * (1 - p), 1e-9));
    for (final st in stats) {
      st.z = (st.freq - expected) / sd;
    }

    final rec = _norm(stats.map((e) => e.ewma).toList());
    final frq = _norm(stats.map((e) => e.freq.toDouble()).toList());
    final expectedGap = 1 / p;
    final raw = <double>[];
    for (var i = 0; i < maxN; i++) {
      final overdue = min(stats[i].gap / expectedGap, 3) / 3;
      raw.add(s.wRecent * rec[i] + s.wFreq * frq[i] + s.wOverdue * overdue);
    }
    final sc = _norm(raw);
    for (var i = 0; i < maxN; i++) {
      stats[i].score = sc[i];
    }
    return stats;
  }

  static List<double> _norm(List<double> v) {
    if (v.isEmpty) return v;
    final lo = v.reduce(min);
    final hi = v.reduce(max);
    if (hi - lo < 1e-12) return List.filled(v.length, .5);
    return [for (final x in v) (x - lo) / (hi - lo)];
  }
}

class Ticket {
  const Ticket(this.numbers, this.special, this.flags, {this.lucky = 0});
  final List<int> numbers;

  /// Số đặc biệt người chơi tự chọn (chỉ Lotto 5/35).
  final int? special;

  /// Số lượng số hợp mệnh trong vé (chế độ Hợp mệnh).
  final int lucky;

  /// Các dấu hiệu khiến dãy dễ bị nhiều người cùng chọn (rỗng = ít trùng).
  final List<String> flags;

  int get sum => numbers.fold(0, (a, b) => a + b);
  int get odd => numbers.where((n) => n.isOdd).length;
}

/// Sinh các bộ số gợi ý: lấy mẫu (đều, hoặc ưu tiên số hợp mệnh), chỉ giữ dãy ít người chọn,
/// rồi giữ các vé đủ khác nhau.
List<Ticket> generateTickets(
  Analysis a, {
  PickMode mode = PickMode.random,
  LuckyDigits? lucky,
  int count = 5,
  Random? random,
}) {
  final g = a.game;
  final rnd = random ?? Random.secure();
  final menh = mode == PickMode.menh && lucky != null;
  final weights = [for (var n = 1; n <= g.maxNumber; n++) menh ? lucky.weight(n) : 1.0];
  int luckyCount(List<int> t) => menh ? t.where(lucky.isLucky).length : 0;

  bool valid(List<int> t) {
    if (popularityFlags(t, a).isNotEmpty) return false;
    return !menh || luckyCount(t) >= g.mainCount - 2;
  }

  List<int> sample() {
    final pool = List.generate(g.maxNumber, (i) => i + 1);
    final w = [...weights];
    final out = <int>[];
    for (var k = 0; k < g.mainCount; k++) {
      final total = w.fold(0.0, (x, y) => x + y);
      var r = rnd.nextDouble() * total;
      var idx = 0;
      while (idx < w.length - 1 && r >= w[idx]) {
        r -= w[idx];
        idx++;
      }
      out.add(pool.removeAt(idx));
      w.removeAt(idx);
    }
    return out..sort();
  }

  final seen = <String>{};
  final good = <List<int>>[];
  final any = <List<int>>[];
  for (var i = 0; i < 2000; i++) {
    final t = sample();
    if (!seen.add(t.join('-'))) continue;
    (valid(t) ? good : any).add(t);
  }
  // Nếu bộ lọc quá chặt (dữ liệu ít) thì nới ra.
  final cands = good.length >= count * 4 ? good : [...good, ...any];

  final maxOverlap = g.mainCount ~/ 2;
  final picked = <List<int>>[];
  for (final c in cands) {
    if (picked.length >= count) break;
    if (picked.every((p) => p.where(c.contains).length <= maxOverlap)) picked.add(c);
  }

  int? special() {
    if (!g.playerPicksSpecial) return null;
    final all = List.generate(g.specialMax!, (i) => i + 1);
    final pool = menh ? all.where(lucky.isLucky).toList() : all;
    return (pool.isEmpty ? all : pool)[rnd.nextInt((pool.isEmpty ? all : pool).length)];
  }

  return [for (final t in picked) Ticket(t, special(), popularityFlags(t, a), lucky: luckyCount(t))];
}

class Backtest {
  const Backtest(this.tests, this.avgHits, this.expected, this.hitDist);
  final int tests;

  /// Số trúng trung bình mỗi kỳ của top-K số do mô hình chọn.
  final double avgHits;

  /// Kỳ vọng nếu chọn ngẫu nhiên K số.
  final double expected;
  final Map<int, int> hitDist;

  double get lift => expected == 0 ? 0 : avgHits / expected;
}

/// Kiểm chứng ngược: với từng kỳ trong [tests] kỳ gần nhất, chỉ dùng dữ liệu trước kỳ đó
/// để chọn top-K số, rồi đếm số trúng thực tế.
Backtest runBacktest(Game g, List<Draw> history, {required int window, required Strategy strategy, int tests = 100}) {
  final k = g.mainCount;
  final start = max(30, history.length - tests);
  var total = 0;
  var n = 0;
  final dist = <int, int>{};
  for (var t = start; t < history.length; t++) {
    final a = Analysis.build(g, history.sublist(0, t), window: window, strategy: strategy, withPairs: false);
    final top = a.ranked.take(k).map((s) => s.n).toSet();
    final hits = history[t].main.where(top.contains).length;
    total += hits;
    n++;
    dist[hits] = (dist[hits] ?? 0) + 1;
  }
  return Backtest(n, n == 0 ? 0 : total / n, k * k / g.maxNumber, dist);
}
