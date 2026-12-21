import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/lunar.dart';
import '../core/theme.dart';
import '../data/events.dart';
import '../data/games.dart';
import '../state/app_state.dart';
import '../state/account_state.dart';
import 'common.dart';
import 'event_editor.dart';
import 'save_ticket.dart';

const _weekHeader = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Màu theo mức tốt / xấu của ngày.
Color ratingColor(int r) => switch (r) {
  2 => AppColors.good,
  1 => AppColors.warning,
  _ => AppColors.hot,
};

/// Lịch tháng: ngày dương + ngày âm, tô màu ngày tốt / xấu, chấm sự kiện và lịch mua vé.
/// Chạm một ngày để xem chi tiết và thêm sự kiện.
class LunarCalendarView extends StatefulWidget {
  const LunarCalendarView({super.key});

  @override
  State<LunarCalendarView> createState() => _LunarCalendarViewState();
}

class _LunarCalendarViewState extends State<LunarCalendarView> {
  late DateTime month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    month = DateTime(now.year, now.month);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final ageChi = s.account.profile?.ageChi;
    final schedule = s.account.profile?.schedule ?? const <ScheduleItem>[];
    final first = DateTime(month.year, month.month);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday - 1;
    final today = DateTime.now();
    final l1 = toLunar(first);
    final l2 = toLunar(DateTime(month.year, month.month, daysInMonth));

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => setState(() => month = DateTime(month.year, month.month - 1)),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => month = DateTime(today.year, today.month)),
                  child: Column(
                    children: [
                      Text(
                        'Tháng ${month.month}/${month.year}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                      ),
                      Text(
                        'Âm lịch: tháng ${l1.month}${l1.leap ? ' nhuận' : ''}'
                        '${l1.month != l2.month ? '–${l2.month}${l2.leap ? ' nhuận' : ''}' : ''}'
                        ' · năm ${yearCanChi(l2.year)}',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: () => setState(() => month = DateTime(month.year, month.month + 1)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (final (i, w) in _weekHeader.indexed)
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: i == 6 ? AppColors.hot : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: .78,
            children: [
              for (var i = 0; i < lead; i++) const SizedBox.shrink(),
              for (var d = 1; d <= daysInMonth; d++)
                _DayCell(
                  date: DateTime(month.year, month.month, d),
                  today: _sameDay(DateTime(month.year, month.month, d), today),
                  ageChi: ageChi,
                  hasEvent: s.events.on(DateTime(month.year, month.month, d)).isNotEmpty,
                  hasSchedule: schedule.any((x) => _sameDay(x.date, DateTime(month.year, month.month, d))),
                  onTap: () => showDaySheet(context, DateTime(month.year, month.month, d)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              _legend(cs, AppColors.good, 'Tốt'),
              _legend(cs, AppColors.warning, 'Trung bình'),
              _legend(cs, AppColors.hot, 'Xấu'),
              _legendIcon(cs, Icons.circle, cs.primary, 'Sự kiện'),
              _legendIcon(cs, Icons.confirmation_number_rounded, AppColors.warning, 'Lịch mua'),
            ],
          ),
          if (ageChi == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Nhập ngày sinh ở dưới để xem ngày hợp / xung tuổi của bạn.',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  Widget _legend(ColorScheme cs, Color c, String t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: c.withValues(alpha: .22), borderRadius: BorderRadius.circular(3)),
      ),
      const SizedBox(width: 4),
      Text(t, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
    ],
  );

  Widget _legendIcon(ColorScheme cs, IconData i, Color c, String t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(i, size: 9, color: c),
      const SizedBox(width: 4),
      Text(t, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
    ],
  );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.today,
    required this.ageChi,
    required this.hasEvent,
    required this.hasSchedule,
    required this.onTap,
  });

  final DateTime date;
  final bool today;
  final int? ageChi;
  final bool hasEvent;
  final bool hasSchedule;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final info = DayInfo(date);
    final c = ratingColor(info.rating(ageChi));
    final l = info.lunar;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: c.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            decoration: today
                ? BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: cs.primary, width: 2))
                : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${date.day}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: date.weekday == DateTime.sunday ? AppColors.hot : null,
                  ),
                ),
                Text(
                  l.day == 1 ? l.short : '${l.day}',
                  style: TextStyle(
                    fontSize: 10,
                    color: l.day == 1 ? AppColors.hot : cs.onSurfaceVariant,
                    fontWeight: l.day == 1 || l.day == 15 ? FontWeight.w700 : null,
                  ),
                ),
                SizedBox(
                  height: 10,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (hasEvent) Icon(Icons.circle, size: 6, color: cs.primary),
                      if (hasEvent && hasSchedule) const SizedBox(width: 2),
                      if (hasSchedule) const Icon(Icons.confirmation_number_rounded, size: 9, color: AppColors.warning),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bảng chi tiết một ngày: âm lịch, can chi, hoàng đạo, giờ tốt, hợp / xung tuổi,
/// kỳ quay Vietlott, lịch mua vé và sự kiện (thêm / sửa).
void showDaySheet(BuildContext context, DateTime date) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      maxChildSize: .95,
      builder: (ctx, scroll) => _DaySheet(date: date, scroll: scroll),
    ),
  );
}

class _DaySheet extends StatelessWidget {
  const _DaySheet({required this.date, required this.scroll});
  final DateTime date;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final info = DayInfo(date);
    final l = info.lunar;
    final profile = s.account.profile;
    final rel = profile == null ? null : info.relationTo(profile.ageChi);
    final rating = info.rating(profile?.ageChi);
    final events = s.events.on(date);
    final items = (profile?.schedule ?? const <ScheduleItem>[]).where((x) => _sameDay(x.date, date)).toList();

    Widget chip(String text, Color c, [IconData? icon]) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 15, color: c), const SizedBox(width: 4)],
          Text(text, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text(fmtDateW(date), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 2),
        Text(
          'Âm lịch ${l.day}/${l.month}${l.leap ? ' (nhuận)' : ''} năm ${yearCanChi(l.year)}',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
        Text(
          'Ngày ${info.canChi} · tháng ${monthCanChi(l.month, l.year)} · năm ${yearCanChi(l.year)}',
          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            chip(
              info.hoangDao ? 'Hoàng đạo · ${info.star.$1}' : 'Hắc đạo · ${info.star.$1}',
              info.hoangDao ? AppColors.good : AppColors.hot,
              info.hoangDao ? Icons.wb_sunny_rounded : Icons.nights_stay_rounded,
            ),
            if (info.badLunar != null) chip(info.badLunar!, AppColors.hot, Icons.warning_amber_rounded),
            if (profile != null)
              rel == 'xung'
                  ? chip('Xung tuổi ${profile.canChi}', AppColors.hot, Icons.do_not_disturb_on_rounded)
                  : rel != null
                  ? chip('Hợp tuổi ${profile.canChi} ($rel)', AppColors.good, Icons.favorite_rounded)
                  : chip('Bình hòa với tuổi ${profile.canChi}', cs.outline),
            chip(
              switch (rating) {
                2 => 'Ngày tốt',
                1 => 'Ngày trung bình',
                _ => 'Ngày xấu',
              },
              ratingColor(rating),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Giờ hoàng đạo', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (chi, from) in info.goodHours)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: cs.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
                child: Text('$chi ${two(from)}–${two((from + 2) % 24)}h', style: const TextStyle(fontSize: 13)),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Kỳ quay Vietlott', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
        const SizedBox(height: 4),
        ..._draws(s, date, cs),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Lịch mua vé (AI)', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          for (final it in items) ScheduleItemTile(item: it, compact: true),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('Sự kiện', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13))),
            TextButton.icon(
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Thêm sự kiện'),
              onPressed: () => showEventEditor(context, date: date),
            ),
          ],
        ),
        if (events.isEmpty)
          Text('Chưa có sự kiện', style: TextStyle(color: cs.onSurfaceVariant))
        else
          for (final e in events)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                e.remind ? Icons.notifications_active_rounded : Icons.event_rounded,
                color: cs.primary,
              ),
              title: Text(e.title),
              subtitle: Text(
                [
                  e.time == null ? 'Cả ngày' : '${two(e.time! ~/ 60)}:${two(e.time! % 60)}',
                  if (e.remind) 'nhắc trước 1 ngày',
                  if (e.note.isNotEmpty) e.note,
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showEventEditor(context, date: date, existing: e),
            ),
      ],
    );
  }

  List<Widget> _draws(AppState s, DateTime date, ColorScheme cs) {
    final out = <Widget>[];
    for (final g in Game.all) {
      for (final slot in g.slotsOn(date)) {
        final last = s.latest(g.id);
        final id = last == null ? null : g.drawIdAt(slot, last.id, last.date);
        out.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: g.color, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Expanded(child: Text('${g.name} · ${two(slot.hour)}:00')),
                Text(id == null ? '' : 'kỳ ${fmtDrawId(id)}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
              ],
            ),
          ),
        );
      }
    }
    return out;
  }
}

/// Một lần mua trong lịch AI lập, kèm nút "Nhắc tôi" (thêm sự kiện nhắc trước 1 ngày) và
/// "Chọn số" (bộ số Ít trùng cho đúng kỳ đó → lưu Ví vé).
class ScheduleItemTile extends StatelessWidget {
  const ScheduleItemTile({super.key, required this.item, this.compact = false});
  final ScheduleItem item;
  final bool compact;

  static String eventId(ScheduleItem it) =>
      'sch:${it.date.year}-${it.date.month}-${it.date.day}|${it.game}|${it.drawTime}';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final g = Game.byCode(item.game);
    final info = DayInfo(item.date);
    final rating = info.rating(s.account.profile?.ageChi);
    final added = s.events.events.any((e) => e.id == eventId(item));
    final past = item.drawAt.isBefore(DateTime.now());

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: g?.color ?? cs.outline, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  compact
                      ? '${g?.name ?? item.game} · mua lúc ${item.time}'
                      : '${fmtDateW(item.date)} · ${item.time}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: ratingColor(rating).withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  info.hoangDao ? 'Hoàng đạo' : 'Hắc đạo',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: ratingColor(rating)),
                ),
              ),
            ],
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.only(left: 16, top: 2),
              child: Text(
                '${g?.name ?? item.game} quay ${item.drawTime} · âm ${info.lunar.short} · ngày ${info.canChi}',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
          if (item.reason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 16, top: 4),
              child: Text(item.reason, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.35)),
            ),
          if (!past && g != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    icon: Icon(added ? Icons.notifications_active_rounded : Icons.notification_add_outlined, size: 18),
                    label: Text(added ? 'Đã đặt nhắc' : 'Nhắc tôi'),
                    onPressed: added
                        ? () => showEventEditor(
                            context,
                            date: item.date,
                            existing: s.events.events.firstWhere((e) => e.id == eventId(item)),
                          )
                        : () async {
                            final granted = await s.events.save(eventFor(item, g));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    granted
                                        ? 'Đã thêm vào lịch, sẽ nhắc trước 1 ngày'
                                        : 'Đã thêm vào lịch, nhưng app chưa được phép gửi thông báo',
                                  ),
                                ),
                              );
                          },
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.casino_rounded, size: 18),
                    label: const Text('Chọn số'),
                    onPressed: () => pickForScheduleItem(context, item),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Sự kiện lịch ứng với một lần mua trong lịch AI (nhắc trước 1 ngày).
  static CalendarEvent eventFor(ScheduleItem it, Game g) => CalendarEvent(
    id: eventId(it),
    date: it.date,
    title: 'Mua vé ${g.name}',
    time: it.buyMinutes,
    note: 'Quay ${it.drawTime}${it.reason.isNotEmpty ? ' · ${it.reason}' : ''}',
  );
}

/// Sinh bộ số Ít trùng cho loại vé của [item] và mở bảng lưu vé đúng kỳ quay đó.
Future<void> pickForScheduleItem(BuildContext context, ScheduleItem item) async {
  final s = AppScope.read(context);
  final g = Game.byCode(item.game);
  if (g == null) return;
  final t = await s.quickPick(g.id);
  final last = s.latest(g.id);
  if (!context.mounted) return;
  if (t == null || last == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Chưa tải được dữ liệu kỳ quay')));
    return;
  }
  await showSaveTicketSheet(context, g, t.numbers, t.special, drawId: g.drawIdAt(item.drawAt, last.id, last.date));
}
