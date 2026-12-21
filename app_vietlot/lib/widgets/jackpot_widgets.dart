import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/games.dart';
import '../data/jackpot.dart';
import '../logic/ticket_value.dart';
import 'common.dart';

/// Ngưỡng báo Jackpot của loại hình: người dùng đặt, mặc định là ngưỡng hòa vốn.
int jackpotThreshold(BuildContext context, Game g) {
  final s = AppScope.of(context);
  return s.jackpotAlerts[g.id] ?? breakevenJackpot(g, jackpot2: s.jackpotOf(g.id)?.estimateNext2());
}

/// Dòng Jackpot trên thẻ "Kỳ tiếp theo" (chữ trắng trên nền màu).
class JackpotBadge extends StatelessWidget {
  const JackpotBadge({super.key, required this.game});
  final Game game;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final series = s.jackpotOf(game.id);
    final est = series?.estimateNext(game.id);
    if (series == null || series.latest == null) {
      return Text(
        'Jackpot: đang tải từ vietlott.vn…',
        style: TextStyle(color: Colors.white.withValues(alpha: .75), fontSize: 12),
      );
    }
    final l = series.latest!;
    final jp2 = series.estimateNext2();
    final threshold = jackpotThreshold(context, game);
    final over = est != null && est >= threshold;
    final ev = est == null ? null : expectedValue(game, jackpot: est, jackpot2: jp2);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.diamond_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  est == null
                      ? 'Jackpot kỳ tới: về mức khởi điểm'
                      : 'Jackpot kỳ tới ${l.rolling ? '≥ ' : '~'}${fmtBillion(est)}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              if (over)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    s.jackpotAlerts[game.id] == null ? 'Đáng mua' : 'Vượt ngưỡng',
                    style: TextStyle(color: game.color, fontWeight: FontWeight.w800, fontSize: 11),
                  ),
                ),
            ],
          ),
          if (jp2 != null)
            Text('Jackpot 2 ≥ ${fmtBillion(jp2)}', style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 12)),
          const SizedBox(height: 4),
          Text(
            [
              if (!l.rolling) 'Kỳ ${fmtDrawId(l.drawId)} đã có người trúng',
              if (ev != null) 'Mỗi vé 10.000đ ≈ ${fmtMoney(ev.round())} giá trị kỳ vọng',
              'Hòa vốn khi ≥ ${fmtBillion(breakevenJackpot(game, jackpot2: jp2))}',
            ].join(' · '),
            style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Theo dõi Jackpot (tab Thống kê): biểu đồ lịch sử, giá trị kỳ vọng, ngưỡng báo.
class JackpotSection extends StatelessWidget {
  const JackpotSection({super.key, required this.game});
  final Game game;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final series = s.jackpotOf(game.id);
    final hist = series?.history ?? const <JackpotPoint>[];
    if (hist.isEmpty) {
      return SectionCard(
        child: Text(
          'Chưa có dữ liệu Jackpot (lấy từ vietlott.vn qua máy chủ). Kéo xuống để tải lại.',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }
    final threshold = jackpotThreshold(context, game);
    final custom = s.jackpotAlerts[game.id] != null;
    final maxV = hist.map((h) => h.jackpot).fold(threshold, (a, b) => a > b ? a : b).toDouble();
    final peak = hist.reduce((a, b) => a.jackpot >= b.jackpot ? a : b);
    final wins = hist.where((h) => (h.winners ?? 0) > 0).length;

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${hist.length} kỳ gần nhất · cao nhất ${fmtBillion(peak.jackpot)} (${fmtDrawId(peak.drawId)}) · $wins lần có người trúng',
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 140,
            child: CustomPaint(
              size: Size.infinite,
              painter: _JackpotChart(
                values: [for (final h in hist) h.jackpot / maxV],
                won: [for (final h in hist) (h.winners ?? 0) > 0],
                threshold: threshold / maxV,
                bar: game.color,
                win: AppColors.good,
                line: cs.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(fmtDate(hist.first.date), style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              const Spacer(),
              Text(fmtDate(hist.last.date), style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _legend(game.color, 'Tích lũy'),
              _legend(AppColors.good, 'Có người trúng'),
              _legend(cs.onSurfaceVariant, custom ? 'Ngưỡng bạn đặt' : 'Ngưỡng hòa vốn'),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Ngưỡng báo: ${fmtBillion(threshold)}${custom ? '' : ' (hòa vốn)'}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(onPressed: () => _editThreshold(context, threshold), child: const Text('Đổi')),
            ],
          ),
          Text(
            'Khi Jackpot kỳ tới vượt ngưỡng, thẻ "Kỳ tiếp theo" ở tab Chọn số sẽ đánh dấu, và AI ưu tiên loại vé đó '
            'khi lập lịch mua. Giá trị kỳ vọng tính sau thuế TNCN, chưa tính khả năng phải chia giải.',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 4),
      Text(t, style: const TextStyle(fontSize: 11)),
    ],
  );

  Future<void> _editThreshold(BuildContext context, int current) async {
    final s = AppScope.read(context);
    final ctrl = TextEditingController(text: (current / 1e9).toStringAsFixed(0));
    final res = await showDialog<int?>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ngưỡng báo Jackpot ${game.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: 'tỷ đồng'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, -1), child: const Text('Dùng ngưỡng hòa vốn')),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(ctrl.text.replaceAll(',', '.'));
              Navigator.pop(ctx, v == null || v <= 0 ? null : (v * 1e9).round());
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (res == null) return;
    await s.setJackpotAlert(game.id, res < 0 ? null : res);
  }
}

class _JackpotChart extends CustomPainter {
  _JackpotChart({
    required this.values,
    required this.won,
    required this.threshold,
    required this.bar,
    required this.win,
    required this.line,
  });

  final List<double> values;
  final List<bool> won;
  final double threshold;
  final Color bar;
  final Color win;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final w = size.width / values.length;
    for (var i = 0; i < values.length; i++) {
      final h = (values[i] * size.height).clamp(2.0, size.height);
      final r = RRect.fromRectAndCorners(
        Rect.fromLTWH(i * w + w * .15, size.height - h, w * .7, h),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      canvas.drawRRect(r, Paint()..color = won[i] ? win : bar.withValues(alpha: i == values.length - 1 ? 1 : .7));
    }
    // Đường ngưỡng (nét đứt).
    final y = size.height - threshold * size.height;
    final p = Paint()
      ..color = line
      ..strokeWidth = 1.2;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(x + 4, y), p);
    }
  }

  @override
  bool shouldRepaint(_JackpotChart old) =>
      old.values != values || old.threshold != threshold || old.bar != bar || old.won != won;
}
