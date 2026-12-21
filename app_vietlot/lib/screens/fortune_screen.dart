import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/lunar.dart';
import '../core/theme.dart';
import '../data/games.dart';
import '../state/account_state.dart';
import '../widgets/account_forms.dart';
import '../widgets/buy_plan_sheet.dart';
import '../widgets/common.dart';
import '../widgets/lunar_calendar.dart';

/// Tab Tử vi: lịch âm + ngày tốt xấu + sự kiện; đăng nhập để xem bói (AI) và lập lịch mua vé.
class FortuneScreen extends StatelessWidget {
  const FortuneScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final acc = s.account;
    final cs = Theme.of(context).colorScheme;
    final p = acc.profile;

    return RefreshIndicator(
      onRefresh: () async {
        if (acc.loggedIn) await acc.loadProfile();
      },
      child: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: kTabBarSpace),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                Expanded(child: Text('Tử vi', style: Theme.of(context).textTheme.headlineLarge)),
                if (acc.loggedIn)
                  PopupMenuButton<String>(
                    icon: CircleAvatar(
                      radius: 16,
                      backgroundColor: cs.primary.withValues(alpha: .15),
                      child: Text(
                        acc.userName.isEmpty ? '?' : acc.userName.characters.first.toUpperCase(),
                        style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700),
                      ),
                    ),
                    onSelected: (v) {
                      if (v == 'profile') showProfileSheet(context, p);
                      if (v == 'logout') acc.logout();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(enabled: false, child: Text(acc.userName)),
                      if (p != null) const PopupMenuItem(value: 'profile', child: Text('Sửa hồ sơ tử vi')),
                      const PopupMenuItem(value: 'logout', child: Text('Đăng xuất')),
                    ],
                  ),
              ],
            ),
          ),
          const _TodayCard(),
          const SectionHeader('Lịch âm · ngày tốt xấu'),
          const LunarCalendarView(),
          if (!acc.loggedIn) ...[
            const SectionHeader('Xem bói & lịch mua vé'),
            const LoginCard(),
          ] else if (!acc.profileLoaded && acc.busy == 'profile') ...[
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          ] else if (acc.error != null && !acc.profileLoaded) ...[
            const SectionHeader('Xem bói & lịch mua vé'),
            SectionCard(
              child: Column(
                children: [
                  Text(acc.error!, style: TextStyle(color: cs.error)),
                  TextButton(onPressed: acc.loadProfile, child: const Text('Thử lại')),
                ],
              ),
            ),
          ] else if (p == null) ...[
            const SectionHeader('Hồ sơ tử vi'),
            const SectionCard(child: ProfileForm()),
          ] else ...[
            const SectionHeader('Hồ sơ'),
            _ProfileCard(p: p),
            if (!acc.aiOnline)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Card(
                  color: AppColors.warning.withValues(alpha: .12),
                  child: ListTile(
                    leading: const Icon(Icons.cloud_off_rounded, color: AppColors.warning),
                    title: const Text('Máy chủ AI (Ollama) đang tắt', style: TextStyle(fontSize: 14)),
                    subtitle: const Text('Vẫn có thể tự viết lời bói; AI sẽ dùng được khi máy chủ chạy lại.'),
                    trailing: IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: acc.loadProfile),
                  ),
                ),
              ),
            const SectionHeader('Lời bói'),
            _FortuneCard(p: p),
            const SectionHeader('Lịch mua vé'),
            _ScheduleSection(p: p),
          ],
          if (acc.error != null && acc.profileLoaded)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(acc.error!, style: TextStyle(color: cs.error, fontSize: 13)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Text(
              'Lời bói, ngày tốt xấu và lịch mua vé mang tính giải trí, dựa theo quan niệm dân gian. '
              'Kết quả xổ số là ngẫu nhiên; hãy chơi vừa phải.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = DateTime.now();
    final info = DayInfo(now);
    final p = s.account.profile;
    final rating = info.rating(p?.ageChi);
    final rel = p == null ? null : info.relationTo(p.ageChi);
    final c = ratingColor(rating);
    final nowHour = info.goodHours.where((h) {
      final from = h.$2;
      final hr = now.hour;
      return from == 23 ? (hr == 23 || hr == 0) : (hr >= from && hr < from + 2);
    }).isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: InkWell(
        borderRadius: BorderRadius.circular(kRadius),
        onTap: () => showDaySheet(context, now),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c, Color.lerp(c, Colors.black, .35)!],
            ),
          ),
          child: DefaultTextStyle(
            style: const TextStyle(color: Colors.white),
            child: Row(
              children: [
                Column(
                  children: [
                    Text('${info.lunar.day}', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1)),
                    Text(
                      'tháng ${info.lunar.month}${info.lunar.leap ? 'N' : ''}',
                      style: TextStyle(color: Colors.white.withValues(alpha: .85), fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hôm nay · ${fmtDateW(now)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        'Ngày ${info.canChi} · ${info.hoangDao ? 'hoàng đạo' : 'hắc đạo'} (${info.star.$1})'
                        '${info.badLunar != null ? ' · ${info.badLunar}' : ''}'
                        '${rel == null ? '' : rel == 'xung' ? ' · xung tuổi' : ' · hợp tuổi'}',
                        style: TextStyle(color: Colors.white.withValues(alpha: .9), fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Giờ tốt: ${info.goodHours.map((h) => h.$1).join(', ')}'
                        '${nowHour ? ' · bây giờ là giờ hoàng đạo' : ''}',
                        style: TextStyle(color: Colors.white.withValues(alpha: .8), fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.p});
  final FortuneProfile p;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final acc = AppScope.of(context).account;
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(acc.userName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text(
                  [
                    'Sinh ${fmtDate(p.birthDate)}',
                    if (p.birthTime != null) '${p.birthTime} (giờ ${hourChi(int.parse(p.birthTime!.substring(0, 2)))})',
                    p.genderLabel,
                  ].join(' · '),
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                ),
                Text(
                  'Tuổi ${p.canChi} · mệnh ${p.menh}',
                  style: TextStyle(fontSize: 13, color: cs.primary, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.edit_rounded), onPressed: () => showProfileSheet(context, p)),
        ],
      ),
    );
  }
}

class _FortuneCard extends StatelessWidget {
  const _FortuneCard({required this.p});
  final FortuneProfile p;

  @override
  Widget build(BuildContext context) {
    final acc = AppScope.of(context).account;
    final cs = Theme.of(context).colorScheme;
    final text = p.fortuneText;
    final busy = acc.busy == 'fortune';
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (text == null || text.isEmpty)
            Text(
              'Để AI xem bói theo tuổi, mệnh và ngày tốt xấu sắp tới, hoặc tự viết đoạn lời bói của bạn.',
              style: TextStyle(color: cs.onSurfaceVariant),
            )
          else ...[
            Row(
              children: [
                Icon(
                  p.fortuneCustom ? Icons.edit_note_rounded : Icons.auto_awesome_rounded,
                  size: 16,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  p.fortuneCustom ? 'Đoạn bạn tự viết' : 'AI viết',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(text, style: const TextStyle(height: 1.5)),
          ],
          if (busy) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(),
            const SizedBox(height: 6),
            Text('Thầy đang gieo quẻ… (model chạy cục bộ, có thể mất 1–2 phút)', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: Text(text == null ? 'Tự viết' : 'Sửa / thay'),
                  onPressed: acc.busy != null ? null : () => _editFortune(context, text ?? ''),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: Text(text == null ? 'Xem bói' : 'Bói lại'),
                  onPressed: acc.busy != null || !acc.aiOnline ? null : acc.generateFortune,
                ),
              ),
            ],
          ),
          if (text != null && text.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.edit_calendar_rounded, size: 18),
                label: const Text('Cài đặt lịch mua'),
                onPressed: busy ? null : () => showBuyPlanSheet(context, p),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _editFortune(BuildContext context, String current) {
    final ctrl = TextEditingController(text: current);
    final acc = AppScope.read(context).account;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Đoạn lời bói', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Sửa hoặc thay bằng đoạn của riêng bạn. AI sẽ viết tiếp từ đoạn này khi lập lịch mua vé.',
                  style: TextStyle(fontSize: 13, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  maxLines: 12,
                  minLines: 6,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    filled: true,
                    hintText: 'Vd: Tuần này sao Thái Bạch chiếu mệnh, nên mua vé vào buổi sáng ngày hoàng đạo…',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () async {
                    final t = ctrl.text.trim();
                    if (t.length < 10) return;
                    try {
                      await acc.saveFortune(t);
                      if (ctx.mounted) Navigator.pop(ctx);
                    } catch (e) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
                      }
                    }
                  },
                  child: const Text('Lưu đoạn lời bói'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScheduleSection extends StatefulWidget {
  const _ScheduleSection({required this.p});
  final FortuneProfile p;

  @override
  State<_ScheduleSection> createState() => _ScheduleSectionState();
}

class _ScheduleSectionState extends State<_ScheduleSection> {
  int days = 14;
  late Set<String> games = {AppScope.read(context).gameId.name};

  @override
  Widget build(BuildContext context) {
    final acc = AppScope.of(context).account;
    final cs = Theme.of(context).colorScheme;
    final p = widget.p;
    final items = p.schedule.where((x) => !x.drawAt.isBefore(DateTime.now())).toList();
    final busy = acc.busy == 'schedule';
    final hasFortune = (p.fortuneText ?? '').isNotEmpty;
    final s = AppScope.of(context);

    return Column(
      children: [
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Trong', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final d in const [7, 14, 30])
                    ChoiceChip(label: Text('$d ngày'), selected: days == d, onSelected: (_) => setState(() => days = d)),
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
                      selected: games.contains(g.id.name),
                      onSelected: (v) => setState(() {
                        if (v) {
                          games.add(g.id.name);
                        } else if (games.length > 1) {
                          games.remove(g.id.name);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.event_available_rounded),
                  label: Text(p.schedule.isEmpty ? 'Lập lịch mua vé' : 'Lập lại lịch mua vé'),
                  onPressed: acc.busy != null || !acc.aiOnline || !hasFortune
                      ? null
                      : () => acc.generateSchedule(days: days, games: games.toList()),
                ),
              ),
              if (!hasFortune)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Cần có đoạn lời bói trước (AI viết hoặc tự viết).',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              if (busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
                const SizedBox(height: 6),
                Text('AI đang viết tiếp và chọn ngày giờ…', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ],
          ),
        ),
        if ((p.scheduleText ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          SectionCard(
            child: Text(
              p.scheduleText!,
              style: TextStyle(height: 1.5, fontStyle: FontStyle.italic, color: cs.onSurface),
            ),
          ),
        ],
        if (items.isNotEmpty) ...[
          SectionHeader(
            '${items.length} lần mua · tối thiểu ${fmtMoney(items.length * 10000)}',
            trailing: TextButton(
              onPressed: () => _addAll(context, items),
              child: const Text('Nhắc tất cả'),
            ),
          ),
          SectionCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: Column(
              children: [
                for (final (i, it) in items.indexed) ...[
                  if (i > 0) const Divider(),
                  ScheduleItemTile(item: it),
                ],
              ],
            ),
          ),
        ] else if (p.schedule.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text('Các lần mua trong lịch cũ đã qua — hãy lập lịch mới.', style: TextStyle(color: cs.onSurfaceVariant)),
          ),
        if (s.events.events.isNotEmpty) ...[
          const SectionHeader('Sự kiện sắp tới'),
          _UpcomingEvents(),
        ],
      ],
    );
  }

  Future<void> _addAll(BuildContext context, List<ScheduleItem> items) async {
    final s = AppScope.read(context);
    var granted = true;
    for (final it in items) {
      final g = Game.byCode(it.game);
      if (g == null || s.events.events.any((e) => e.id == ScheduleItemTile.eventId(it))) continue;
      granted &= await s.events.save(ScheduleItemTile.eventFor(it, g));
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            granted ? 'Đã thêm lịch mua vé vào lịch, nhắc trước 1 ngày' : 'Đã thêm, nhưng app chưa được phép gửi thông báo',
          ),
        ),
      );
  }
}

class _UpcomingEvents extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final upcoming = s.events.events.where((e) => !e.at.isBefore(DateTime(now.year, now.month, now.day))).take(8).toList();
    if (upcoming.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          for (final e in upcoming)
            ListTile(
              leading: Icon(
                e.remind ? Icons.notifications_active_rounded : Icons.event_rounded,
                color: cs.primary,
              ),
              title: Text(e.title),
              subtitle: Text(
                '${fmtDateW(e.date)}${e.time == null ? '' : ' · ${two(e.time! ~/ 60)}:${two(e.time! % 60)}'}'
                ' · âm ${toLunar(e.date).short}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showDaySheet(context, e.date),
            ),
        ],
      ),
    );
  }
}
