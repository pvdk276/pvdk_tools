import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/lunar.dart';
import '../data/games.dart';
import '../logic/buy_plan.dart';
import '../state/account_state.dart';
import 'common.dart';
import 'lunar_calendar.dart';

/// Bảng "Cài đặt lịch mua": lập lịch mua vé từ tuổi, mệnh, ngày tốt xấu và giờ hoàng đạo
/// (chạy trên máy, không cần AI), cho bỏ chọn từng lần rồi thêm vào lịch kèm nhắc trước 1 ngày.
Future<void> showBuyPlanSheet(BuildContext context, FortuneProfile p) async {
  final s = AppScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  var days = 14;
  var includeNormal = false;
  final games = <GameId>{s.gameId};
  var plan = <ScheduleItem>[];
  final skipped = <String>{};

  void rebuild() {
    plan = planBuys(ageChi: p.ageChi, menh: p.menh, days: days, games: games, includeNormal: includeNormal);
    skipped.removeWhere((id) => !plan.any((it) => ScheduleItemTile.eventId(it) == id));
  }

  rebuild();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final cs = Theme.of(ctx).colorScheme;
        final chosen = plan.where((it) => !skipped.contains(ScheduleItemTile.eventId(it))).toList();
        final existing = s.events.events.map((e) => e.id).toSet();
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: .85,
          maxChildSize: .95,
          builder: (ctx, scroll) => SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    children: [
                      Text('Cài đặt lịch mua vé', style: Theme.of(ctx).textTheme.titleLarge),
                      const SizedBox(height: 4),
                      Text(
                        'Theo tuổi ${p.canChi} · mệnh ${p.menh}: chỉ chọn kỳ quay vào ngày hoàng đạo, không xung tuổi, '
                        'tránh Tam nương / Nguyệt kỵ; giờ mua là giờ hoàng đạo trước giờ quay.',
                        style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, height: 1.4),
                      ),
                      const SizedBox(height: 14),
                      Text('Trong', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final d in const [7, 14, 30])
                            ChoiceChip(
                              label: Text('$d ngày'),
                              selected: days == d,
                              onSelected: (_) => set(() {
                                days = d;
                                rebuild();
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('Loại vé', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final g in Game.all)
                            FilterChip(
                              avatar: CircleAvatar(backgroundColor: g.color, radius: 5),
                              label: Text(g.name),
                              selected: games.contains(g.id),
                              onSelected: (v) => set(() {
                                if (v) {
                                  games.add(g.id);
                                } else if (games.length > 1) {
                                  games.remove(g.id);
                                }
                                rebuild();
                              }),
                            ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Gồm cả ngày bình thường'),
                        subtitle: const Text('Thêm ngày hợp tuổi hoặc hoàng đạo nhưng chưa trọn tốt'),
                        value: includeNormal,
                        onChanged: (v) => set(() {
                          includeNormal = v;
                          rebuild();
                        }),
                      ),
                      const Divider(),
                      if (plan.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'Không có kỳ quay nào rơi vào ngày tốt trong khoảng này — thử chọn dài hơn, thêm loại vé '
                            'hoặc gồm cả ngày bình thường.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                        )
                      else
                        for (final it in plan)
                          _PlanTile(
                            item: it,
                            ageChi: p.ageChi,
                            selected: !skipped.contains(ScheduleItemTile.eventId(it)),
                            already: existing.contains(ScheduleItemTile.eventId(it)),
                            onChanged: (v) => set(() {
                              final id = ScheduleItemTile.eventId(it);
                              v ? skipped.remove(id) : skipped.add(id);
                            }),
                          ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.event_available_rounded),
                      label: Text(
                        chosen.isEmpty
                            ? 'Chưa chọn lần mua nào'
                            : 'Đặt lịch ${chosen.length} lần · tối thiểu ${fmtMoney(chosen.length * 10000)}',
                      ),
                      onPressed: chosen.isEmpty
                          ? null
                          : () async {
                              Navigator.pop(ctx);
                              var granted = true;
                              for (final it in chosen) {
                                final g = Game.byCode(it.game);
                                if (g == null) continue;
                                granted &= await s.events.save(ScheduleItemTile.eventFor(it, g));
                              }
                              messenger
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      granted
                                          ? 'Đã đặt ${chosen.length} lần mua vào lịch, nhắc trước 1 ngày'
                                          : 'Đã đặt lịch, nhưng app chưa được phép gửi thông báo',
                                    ),
                                  ),
                                );
                            },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _PlanTile extends StatelessWidget {
  const _PlanTile({
    required this.item,
    required this.ageChi,
    required this.selected,
    required this.already,
    required this.onChanged,
  });

  final ScheduleItem item;
  final int ageChi;
  final bool selected;
  final bool already;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final g = Game.byCode(item.game);
    final rating = DayInfo(item.date).rating(ageChi);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      value: selected,
      onChanged: (v) => onChanged(v ?? false),
      secondary: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: g?.color ?? cs.outline, shape: BoxShape.circle),
      ),
      title: Text(
        '${fmtDateW(item.date)} · mua ${item.time}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        ['${g?.name ?? item.game} quay ${item.drawTime}', item.reason, if (already) 'đã có trong lịch'].join(' · '),
        style: TextStyle(fontSize: 12, color: rating == 2 ? cs.onSurfaceVariant : ratingColor(rating), height: 1.35),
      ),
    );
  }
}
