import 'package:flutter/material.dart';

import '../core/format.dart';
import '../logic/analyzer.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Các widget chấm điểm số (tham khảo) dùng ở tab Thống kê.

class ScoreControls extends StatelessWidget {
  const ScoreControls({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<Strategy>(
              showSelectedIcon: false,
              segments: [for (final st in Strategy.values) ButtonSegment(value: st, label: Text(st.label))],
              selected: {s.strategy},
              onSelectionChanged: (v) => s.setStrategy(v.first),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${s.strategy.description} Chỉ để tham khảo: các kỳ quay độc lập, điểm cao không làm số dễ về hơn.',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 14),
          Text('Số kỳ gần nhất đưa vào phân tích', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final w in windowOptions)
                ChoiceChip(
                  label: Text(w == 0 ? 'Tất cả' : '$w kỳ'),
                  selected: s.window == w,
                  onSelected: (_) => s.setWindow(w),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class TopNumbers extends StatelessWidget {
  const TopNumbers({super.key, required this.a});
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final top = a.ranked.take(a.game.mainCount * 2).toList();
    final sp = a.game.playerPicksSpecial ? a.rankedSpecial.take(3).toList() : const <NumberStat>[];
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final st in top)
                Column(
                  children: [
                    Ball(st.n, size: 42, color: heatColor(st.score), onTap: () => showNumberSheet(context, a, st.n)),
                    const SizedBox(height: 3),
                    Text(pct(st.score), style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                  ],
                ),
            ],
          ),
          if (sp.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Số ${a.game.specialLabel} điểm cao', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              children: [
                for (final st in sp)
                  Column(
                    children: [
                      Ball(st.n, size: 38, special: true),
                      const SizedBox(height: 3),
                      Text('${st.freq} lần', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// So sánh các chiến lược chấm điểm với chọn ngẫu nhiên trên các kỳ gần nhất.
class BacktestCard extends StatelessWidget {
  const BacktestCard({super.key, required this.bts, required this.a});
  final Map<Strategy, Backtest>? bts;
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final m = bts;
    if (m == null || m.isEmpty) {
      return const SectionCard(child: Text('Cần ít nhất 60 kỳ dữ liệu để kiểm chứng.'));
    }
    final k = a.game.mainCount;
    final any = m.values.first;
    final rows = [
      for (final e in m.entries) (e.key.label, e.value.avgHits, cs.primary),
      ('Ngẫu nhiên', any.expected, cs.outline),
    ];
    final maxV = rows.map((r) => r.$2).reduce((x, y) => x > y ? x : y);
    final best = m.values.map((b) => b.lift).reduce((x, y) => x > y ? x : y);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Thử lại trên ${any.tests} kỳ gần nhất: ở mỗi kỳ, mỗi chiến lược chỉ dùng dữ liệu trước kỳ đó để chọn $k số '
            'điểm cao nhất. Số trúng trung bình mỗi kỳ:',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 12),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(width: 92, child: Text(r.$1, style: const TextStyle(fontSize: 14))),
                  Expanded(child: Bar(value: maxV == 0 ? 0 : r.$2 / maxV, color: r.$3, height: 10)),
                  SizedBox(
                    width: 52,
                    child: Text(
                      r.$2.toStringAsFixed(2),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            best >= 1.05
                ? 'Có chiến lược nhỉnh hơn ngẫu nhiên ${pct(best - 1)} trong mẫu này, nhưng chênh lệch nhỏ như vậy '
                      'thường do may rủi và không lặp lại ở các giai đoạn khác.'
                : 'Không chiến lược nào tốt hơn chọn ngẫu nhiên — đúng như lý thuyết: các kỳ quay độc lập với nhau. '
                      'Vì vậy chế độ Ít trùng là lựa chọn hợp lý nhất.',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35),
          ),
        ],
      ),
    );
  }
}
