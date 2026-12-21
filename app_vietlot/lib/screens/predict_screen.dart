import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/format.dart';
import '../core/lunar.dart';
import '../core/theme.dart';
import '../data/games.dart';
import '../logic/analyzer.dart';
import '../state/account_state.dart';
import '../widgets/jackpot_widgets.dart';
import '../widgets/lunar_calendar.dart';
import '../widgets/common.dart';
import '../widgets/save_ticket.dart';

class PredictScreen extends StatelessWidget {
  const PredictScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return TabPage(
      title: 'Chọn số',
      builder: (context, a) {
        final s = AppScope.of(context);
        return [
          _NextDrawCard(a: a),
          const _TodayPlanCard(),
          const SectionHeader('Cách chọn'),
          const _PickControls(),
          SectionHeader(
            'Bộ số gợi ý',
            trailing: TextButton.icon(
              onPressed: s.reroll,
              icon: const Icon(Icons.casino_rounded, size: 18),
              label: const Text('Tạo bộ khác'),
            ),
          ),
          for (final (i, t) in s.tickets.indexed) _TicketCard(index: i, ticket: t, a: a),
          const Disclaimer(),
        ];
      },
    );
  }

}

class _NextDrawCard extends StatelessWidget {
  const _NextDrawCard({required this.a});
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final g = a.game;
    final last = a.history.last;
    final next = g.nextDraw(DateTime.now());
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kRadius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [g.color, Color.lerp(g.color, Colors.black, .35)!],
          ),
          boxShadow: [BoxShadow(color: g.color.withValues(alpha: .35), blurRadius: 20, offset: const Offset(0, 8))],
        ),
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Kỳ tiếp theo ${fmtDrawId(last.id + 1)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .22),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(fmtUntil(next), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(fmtDateTimeW(next), style: TextStyle(color: Colors.white.withValues(alpha: .85))),
              Builder(
                builder: (context) {
                  final info = DayInfo(next);
                  final p = AppScope.of(context).account.profile;
                  final rel = p == null ? null : info.relationTo(p.ageChi);
                  return Text(
                    'Âm lịch ${info.lunar.short} · ngày ${info.canChi} · ${info.hoangDao ? 'hoàng đạo' : 'hắc đạo'}'
                    '${info.badLunar != null ? ' · ${info.badLunar}' : ''}'
                    '${rel == null ? '' : rel == 'xung' ? ' · xung tuổi bạn' : ' · hợp tuổi bạn'}',
                    style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12),
                  );
                },
              ),
              const SizedBox(height: 12),
              JackpotBadge(game: g),
              const SizedBox(height: 14),
              Text(
                'Kỳ gần nhất ${fmtDrawId(last.id)} · ${fmtDateW(last.date)}',
                style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 13),
              ),
              const SizedBox(height: 8),
              BallRow(numbers: last.main, special: last.special, size: 34, color: Colors.white.withValues(alpha: .28)),
              const SizedBox(height: 10),
              Text(g.scheduleText, style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lần mua hôm nay / sắp tới theo lịch mua vé (tab Tử vi) → chọn số & lưu đúng kỳ.
class _TodayPlanCard extends StatelessWidget {
  const _TodayPlanCard();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final items = (s.account.profile?.schedule ?? const <ScheduleItem>[]).where((x) => x.drawAt.isAfter(now)).toList()
      ..sort((a, b) => a.drawAt.compareTo(b.drawAt));
    if (items.isEmpty) return const SizedBox.shrink();
    final it = items.first;
    final g = Game.byCode(it.game);
    if (g == null) return const SizedBox.shrink();
    final isToday = it.date.year == now.year && it.date.month == now.month && it.date.day == now.day;
    final info = DayInfo(it.date);
    final buyHour = int.parse(it.time.substring(0, 2));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(isToday ? Icons.today_rounded : Icons.event_rounded, color: g.color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isToday ? 'Hôm nay theo lịch mua vé' : 'Lần mua tới · ${fmtDateW(it.date)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (items.length > 1)
                    Text('+${items.length - 1} lần', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${g.name} · mua lúc ${it.time} (giờ ${hourChi(buyHour)}) · quay ${it.drawTime}'
                ' · ngày ${info.canChi}${info.hoangDao ? ', hoàng đạo' : ''}',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
              if (it.reason.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(it.reason, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35)),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.casino_rounded, size: 18),
                  label: const Text('Chọn số & lưu vé'),
                  onPressed: () => pickForScheduleItem(context, it),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickControls extends StatelessWidget {
  const _PickControls();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final lucky = s.lucky;
    final mode = s.pickMode;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<PickMode>(
              showSelectedIcon: false,
              segments: [
                for (final m in PickMode.values)
                  ButtonSegment(
                    value: m,
                    label: Text(m.label),
                    icon: Icon(m == PickMode.random ? Icons.shuffle_rounded : Icons.spa_rounded),
                  ),
              ],
              selected: {mode},
              onSelectionChanged: (v) => s.setPickMode(v.first),
            ),
          ),
          const SizedBox(height: 10),
          Text(mode.description, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35)),
          if (mode == PickMode.menh) ...[
            const SizedBox(height: 8),
            lucky == null
                ? Text(
                    'Cần đăng nhập và nhập ngày sinh ở tab Tử vi — đang tạm dùng chế độ Ít trùng.',
                    style: const TextStyle(fontSize: 13, color: AppColors.warning, fontWeight: FontWeight.w600),
                  )
                : Text(
                    lucky.explain,
                    style: const TextStyle(fontSize: 13, color: AppColors.good, fontWeight: FontWeight.w600),
                  ),
          ],
        ],
      ),
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({required this.index, required this.ticket, required this.a});
  final int index;
  final Ticket ticket;
  final Analysis a;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final g = a.game;
    final text = [
      ticket.numbers.map(two).join(' '),
      if (ticket.special != null) '| ${g.specialLabel} ${two(ticket.special!)}',
    ].join(' ');
    final rare = ticket.flags.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SectionCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Bộ ${index + 1}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  BallRow(numbers: ticket.numbers, special: ticket.special, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    [
                      'Tổng ${ticket.sum}',
                      '${ticket.odd} lẻ/${g.mainCount - ticket.odd} chẵn',
                      if (AppScope.of(context).effectivePickMode == PickMode.menh)
                        '${ticket.lucky}/${g.mainCount} số hợp mệnh',
                    ].join(' · '),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        rare ? Icons.verified_rounded : Icons.group_rounded,
                        size: 15,
                        color: rare ? AppColors.good : AppColors.warning,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          rare ? 'Ít người chọn' : 'Dễ trùng người khác: ${ticket.flags.join('; ')}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: rare ? AppColors.good : AppColors.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Column(
              children: [
                IconButton(
                  tooltip: 'Lưu vào Ví vé',
                  icon: const Icon(Icons.bookmark_add_outlined, size: 22),
                  onPressed: () => showSaveTicketSheet(context, g, ticket.numbers, ticket.special),
                ),
                IconButton(
                  tooltip: 'Sao chép',
                  icon: const Icon(Icons.copy_rounded, size: 20),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text('Đã sao chép: $text')));
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

