import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/draw.dart';
import '../data/games.dart';
import '../logic/analyzer.dart';
import '../widgets/common.dart';
import '../widgets/save_ticket.dart';

/// Dò một dãy số với toàn bộ lịch sử: đã từng trúng bao nhiêu lần, trúng mấy số.
class CheckScreen extends StatefulWidget {
  const CheckScreen({super.key});

  @override
  State<CheckScreen> createState() => _CheckScreenState();
}

class _CheckScreenState extends State<CheckScreen> {
  final picked = <int>{};
  int? special;
  GameId? _game;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (_game != s.gameId) {
      _game = s.gameId;
      picked.clear();
      special = null;
    }
    return TabPage(
      title: 'Dò số',
      builder: (context, a) {
        final g = a.game;
        final cs = Theme.of(context).colorScheme;
        final full = picked.length == g.mainCount;
        final canSave = full && (!g.playerPicksSpecial || special != null);
        return [
          if (a.history.isNotEmpty) ...[
            const SectionHeader('Kết quả gần nhất'),
            _LatestDraw(draw: a.history.last, picked: picked, special: special),
          ],
          SectionHeader(
            'Chọn ${g.mainCount} số (${picked.length}/${g.mainCount})',
            trailing: picked.isEmpty
                ? null
                : TextButton(
                    onPressed: () => setState(() {
                      picked.clear();
                      special = null;
                    }),
                    child: const Text('Xóa'),
                  ),
          ),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
            child: LayoutBuilder(
              builder: (context, c) {
                final cell = c.maxWidth / 7;
                return Wrap(
                  children: [
                    for (var n = 1; n <= g.maxNumber; n++)
                      SizedBox(
                        width: cell,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Center(
                            child: Ball(
                              n,
                              size: (cell - 8).clamp(28.0, 44.0),
                              outlined: !picked.contains(n),
                              color: picked.contains(n) ? cs.primary : cs.outline,
                              onTap: () => setState(() {
                                if (!picked.remove(n) && picked.length < g.mainCount) picked.add(n);
                              }),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          if (g.playerPicksSpecial) ...[
            SectionHeader('Chọn số ${g.specialLabel} (1–${g.specialMax})'),
            SectionCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var n = 1; n <= g.specialMax!; n++)
                    Ball(
                      n,
                      size: 38,
                      special: true,
                      outlined: special != n,
                      onTap: () => setState(() => special = special == n ? null : n),
                    ),
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('Bộ gợi ý 1'),
                    onPressed: s.tickets.isEmpty
                        ? null
                        : () => setState(() {
                            picked
                              ..clear()
                              ..addAll(s.tickets.first.numbers);
                            special = s.tickets.first.special;
                          }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.bookmark_add_rounded, size: 18),
                    label: const Text('Lưu vào ví'),
                    onPressed: canSave
                        ? () => showSaveTicketSheet(context, g, picked.toList()..sort(), special)
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (picked.isNotEmpty && !canSave)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                full ? 'Chọn thêm số ${g.specialLabel} để lưu vé.' : 'Chọn đủ ${g.mainCount} số để dò và lưu vé.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
          if (picked.isNotEmpty) ...[
            const SectionHeader('Từng số'),
            _PerNumber(a: a, numbers: (picked.toList()..sort())),
          ],
          if (full) ...[
            const SectionHeader('Nếu đã chơi dãy này ở mọi kỳ'),
            _Matches(a: a, numbers: picked),
          ],
          const Disclaimer(),
        ];
      },
    );
  }
}

/// Kỳ quay mới nhất; khi đã chọn số thì tô đậm các số trùng và đếm số trùng.
class _LatestDraw extends StatelessWidget {
  const _LatestDraw({required this.draw, required this.picked, required this.special});
  final Draw draw;
  final Set<int> picked;
  final int? special;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hits = draw.main.where(picked.contains).length;
    final specialHit = special != null && draw.special == special;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(fmtDrawId(draw.id), style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(fmtDateW(draw.date), style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 10),
          BallRow(
            numbers: draw.main,
            special: draw.special,
            size: 34,
            highlight: picked.isEmpty ? null : picked,
          ),
          if (picked.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Trùng $hits/${draw.main.length} số${specialHit ? ' + số đặc biệt' : ''}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: hits >= 3 || specialHit ? AppColors.good : cs.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PerNumber extends StatelessWidget {
  const _PerNumber({required this.a, required this.numbers});
  final Analysis a;
  final List<int> numbers;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          for (final n in numbers)
            InkWell(
              onTap: () => showNumberSheet(context, a, n),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Ball(n, size: 32, color: heatColor(a.stats[n - 1].score)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${a.stats[n - 1].freq} lần / ${a.window.length} kỳ · gan ${a.stats[n - 1].gap} kỳ',
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    Text(pct(a.stats[n - 1].score), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Matches extends StatelessWidget {
  const _Matches({required this.a, required this.numbers});
  final Analysis a;
  final Set<int> numbers;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final g = a.game;
    final byHits = <int, List<Draw>>{};
    for (final d in a.history) {
      final h = d.main.where(numbers.contains).length;
      if (h >= 3) (byHits[h] ??= []).add(d);
    }
    final best = byHits.keys.fold(0, (x, y) => x > y ? x : y);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Trong ${a.history.length} kỳ (${fmtDate(a.history.first.date)} → nay)',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          for (var h = g.mainCount; h >= 3; h--)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text('Trùng $h số')),
                  Text(
                    '${byHits[h]?.length ?? 0} kỳ',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: (byHits[h]?.isNotEmpty ?? false) && h >= 4 ? AppColors.good : null,
                    ),
                  ),
                ],
              ),
            ),
          if (best >= 3) ...[
            const Divider(height: 24),
            Text('Các kỳ trùng nhiều nhất ($best số)', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            for (final d in byHits[best]!.reversed.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${fmtDrawId(d.id)} · ${fmtDate(d.date)}', style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 4),
                    BallRow(numbers: d.main, special: d.special, size: 30, highlight: numbers),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
