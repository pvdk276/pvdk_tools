import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../logic/analyzer.dart';
import '../widgets/common.dart';
import '../widgets/jackpot_widgets.dart';
import '../widgets/score_widgets.dart';
import 'history_screen.dart';

enum _HeatMode { freq, gap }

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  _HeatMode mode = _HeatMode.freq;

  @override
  Widget build(BuildContext context) {
    return TabPage(
      title: 'Thống kê',
      builder: (context, a) {
        final cs = Theme.of(context).colorScheme;
        final w = a.window;
        final s = AppScope.of(context);
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${w.length} kỳ: ${fmtDrawId(w.first.id)} (${fmtDate(w.first.date)}) → ${fmtDrawId(w.last.id)} (${fmtDate(w.last.date)})',
                    style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.history_rounded, size: 18),
                  label: const Text('Lịch sử'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(appBar: AppBar(), body: const HistoryScreen()),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SectionHeader(
            'Dự đoán số khả năng về',
            trailing: Text('chạm số để xem', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
          const ScoreControls(),
          TopNumbers(a: a),
          const SectionHeader('Dự đoán có trúng hơn chọn ngẫu nhiên?'),
          BacktestCard(bts: s.backtests, a: a),
          SectionHeader('Jackpot ${a.game.name}'),
          JackpotSection(game: a.game),
          SectionHeader(
            'Bản đồ nhiệt',
            trailing: SegmentedButton<_HeatMode>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: _HeatMode.freq, label: Text('Số lần về')),
                ButtonSegment(value: _HeatMode.gap, label: Text('Số kỳ gan')),
              ],
              selected: {mode},
              onSelectionChanged: (v) => setState(() => mode = v.first),
            ),
          ),
          _HeatGrid(a: a, mode: mode),
          const SectionHeader('Top số nóng (về nhiều nhất)'),
          _RankList(a: a, items: a.hottest.take(10).toList(), hot: true),
          const SectionHeader('Top số gan (lâu chưa về)'),
          _RankList(a: a, items: a.coldest.take(10).toList(), hot: false),
          const SectionHeader('Cặp số hay về cùng nhau'),
          _Pairs(a: a),
          const SectionHeader('Đặc điểm dãy số trúng'),
          _Shape(a: a),
          if (a.specialStats.isNotEmpty) ...[
            SectionHeader('Số ${a.game.specialLabel}'),
            _SpecialStats(a: a),
          ],
          const Disclaimer(),
        ];
      },
    );
  }
}

class _HeatGrid extends StatelessWidget {
  const _HeatGrid({required this.a, required this.mode});
  final Analysis a;
  final _HeatMode mode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final freq = mode == _HeatMode.freq;
    final vals = [for (final s in a.stats) freq ? s.freq : s.gap];
    final lo = vals.reduce((x, y) => x < y ? x : y);
    final hi = vals.reduce((x, y) => x > y ? x : y);
    double t(int v) => hi == lo ? .5 : (v - lo) / (hi - lo);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, c) {
              const cols = 7;
              final cell = c.maxWidth / cols;
              return Wrap(
                children: [
                  for (final s in a.stats)
                    SizedBox(
                      width: cell,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          children: [
                            Ball(
                              s.n,
                              size: (cell - 10).clamp(28.0, 44.0),
                              // Gan: càng lâu chưa về càng "lạnh".
                              color: heatColor(freq ? t(s.freq) : 1 - t(s.gap)),
                              onTap: () => showNumberSheet(context, a, s.n),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              freq ? '${s.freq}' : '${s.gap}',
                              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          Row(
            children: [
              Text(freq ? 'Ít' : 'Lâu', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    gradient: LinearGradient(colors: [heatColor(0), heatColor(.5), heatColor(1)]),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(freq ? 'Nhiều' : 'Mới về', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }
}

class _RankList extends StatelessWidget {
  const _RankList({required this.a, required this.items, required this.hot});
  final Analysis a;
  final List<NumberStat> items;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxV = items.isEmpty ? 1 : (hot ? items.first.freq : items.first.gap).clamp(1, 1 << 30);
    final expected = a.window.length * a.game.pNumber;
    final expGap = (1 / a.game.pNumber).toStringAsFixed(1);
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        children: [
          for (final s in items)
            InkWell(
              onTap: () => showNumberSheet(context, a, s.n),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Ball(s.n, size: 32, color: hot ? AppColors.hot : AppColors.cold),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Bar(value: (hot ? s.freq : s.gap) / maxV, color: hot ? AppColors.hot : AppColors.cold),
                    ),
                    SizedBox(
                      width: 70,
                      child: Text(
                        hot ? '${s.freq} lần' : '${s.gap} kỳ',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            hot
                ? 'Kỳ vọng ngẫu nhiên: ${expected.toStringAsFixed(1)} lần/số trong ${a.window.length} kỳ'
                : 'Trung bình một số về sau mỗi ~$expGap kỳ',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Pairs extends StatelessWidget {
  const _Pairs({required this.a});
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final top = a.pairs.take(8).toList();
    if (top.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        children: [
          for (final p in top)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Ball(p.a, size: 30),
                  const SizedBox(width: 4),
                  Ball(p.b, size: 30),
                  const SizedBox(width: 12),
                  Expanded(child: Bar(value: p.count / top.first.count, color: cs.primary)),
                  SizedBox(
                    width: 56,
                    child: Text('${p.count} lần', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Shape extends StatelessWidget {
  const _Shape({required this.a});
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final g = a.game;
    Widget dist(String title, Distribution d, String Function(int) label) {
      final keys = d.counts.keys.toList()..sort();
      final maxC = d.counts.values.fold(1, (x, y) => x > y ? x : y);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          for (final k in keys)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(width: 96, child: Text(label(k), style: const TextStyle(fontSize: 13))),
                  Expanded(child: Bar(value: d.counts[k]! / maxC, color: cs.primary)),
                  SizedBox(
                    width: 48,
                    child: Text(
                      pct(d.counts[k]! / d.total),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tổng các số', style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            'Trung bình ${a.sumMean.toStringAsFixed(0)} · 80% số kỳ nằm trong khoảng ${a.sumQuantile(.1)}–${a.sumQuantile(.9)} '
            '(nhỏ nhất ${a.sums.first}, lớn nhất ${a.sums.last})',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          dist('Số lẻ / chẵn', a.odd, (k) => '$k lẻ · ${g.mainCount - k} chẵn'),
          const SizedBox(height: 16),
          dist('Số nhỏ (≤${g.halfPoint}) / lớn', a.low, (k) => '$k nhỏ · ${g.mainCount - k} lớn'),
          const SizedBox(height: 10),
          Text(
            'Bộ số gợi ý được lọc theo các khoảng phổ biến này.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _SpecialStats extends StatelessWidget {
  const _SpecialStats({required this.a});
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hot = [...a.specialStats]..sort((x, y) => y.freq.compareTo(x.freq));
    final cold = [...a.specialStats]..sort((x, y) => y.gap.compareTo(x.gap));
    Widget row(String title, List<NumberStat> items, String Function(NumberStat) sub) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final s in items)
              Column(
                children: [
                  Ball(s.n, size: 36, special: true),
                  Text(sub(s), style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                ],
              ),
          ],
        ),
      ],
    );
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row('Về nhiều nhất', hot.take(6).toList(), (s) => '${s.freq} lần'),
          const SizedBox(height: 14),
          row('Lâu chưa về', cold.take(6).toList(), (s) => '${s.gap} kỳ'),
        ],
      ),
    );
  }
}
