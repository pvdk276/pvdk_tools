import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/games.dart';
import '../data/wallet.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Ví vé: lưu các vé đã mua, tự dò khi có kết quả kỳ quay.
class WalletScreen extends StatelessWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final checks = {for (final t in s.wallet) t.id: s.check(t)};
    final pending = s.wallet.where((t) => checks[t.id]!.status == TicketStatus.pending).toList();
    final done = s.wallet.where((t) => checks[t.id]!.status != TicketStatus.pending).toList();
    final wins = done.where((t) => checks[t.id]!.result?.won ?? false).length;
    final fixedPrize = done.fold<int>(0, (acc, t) => acc + (checks[t.id]!.result?.amount ?? 0));
    final jackpots = done.where((t) {
      final r = checks[t.id]!.result;
      return r != null && r.won && r.amount == null;
    }).length;

    return RefreshIndicator(
      onRefresh: () => s.refresh(force: true),
      child: ListView(
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top, bottom: kTabBarSpace),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Ví vé', style: Theme.of(context).textTheme.headlineLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            child: Text(
              'Lưu vé đã mua — app tự dò khi có kết quả. Kéo xuống để cập nhật.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ),
          if (s.wallet.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 100, 32, 0),
              child: Column(
                children: [
                  Icon(Icons.confirmation_number_outlined, size: 56, color: cs.onSurfaceVariant),
                  const SizedBox(height: 12),
                  const Text('Chưa có vé nào', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17)),
                  const SizedBox(height: 6),
                  Text(
                    'Nhấn biểu tượng 🔖 ở bộ số gợi ý (tab Chọn số) hoặc chọn dãy của bạn ở tab Dò số rồi "Lưu vào ví".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            )
          else ...[
            const SizedBox(height: 16),
            SectionCard(
              child: Row(
                children: [
                  _Metric(label: 'Tổng vé', value: '${s.wallet.length}'),
                  _Metric(label: 'Chờ quay', value: '${pending.length}'),
                  _Metric(label: 'Trúng', value: '$wins', color: wins > 0 ? AppColors.good : null),
                  _Metric(
                    label: 'Thưởng cố định',
                    value: jackpots > 0 ? 'JACKPOT!' : fmtMoney(fixedPrize),
                    color: fixedPrize > 0 || jackpots > 0 ? AppColors.good : null,
                    flex: 2,
                  ),
                ],
              ),
            ),
            if (pending.isNotEmpty) ...[
              const SectionHeader('Chờ quay'),
              _TicketList(tickets: pending, checks: checks),
            ],
            if (done.isNotEmpty) ...[
              const SectionHeader('Đã có kết quả'),
              _TicketList(tickets: done, checks: checks),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                'Vuốt sang trái để xóa vé. Tiền thưởng là giải cố định trước thuế; Jackpot tùy giá trị từng kỳ.\n'
                '${!s.account.loggedIn ? 'Đăng nhập (tab Tử vi) để đồng bộ Ví vé và lịch sang máy khác.' : s.syncing ? 'Đang đồng bộ…' : s.syncError ?? (s.lastSyncAt == null ? 'Chưa đồng bộ.' : 'Đã đồng bộ ${fmtAgo(s.lastSyncAt!)}.')}',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.color, this.flex = 1});
  final String label;
  final String value;
  final Color? color;
  final int flex;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color)),
          ),
        ],
      ),
    );
  }
}

class _TicketList extends StatelessWidget {
  const _TicketList({required this.tickets, required this.checks});
  final List<SavedTicket> tickets;
  final Map<String, TicketCheck> checks;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, t) in tickets.indexed) ...[
            if (i > 0) const Divider(indent: 16),
            Dismissible(
              key: ValueKey(t.id),
              direction: DismissDirection.endToStart,
              background: Container(
                color: Theme.of(context).colorScheme.error,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 24),
                child: const Icon(Icons.delete_rounded, color: Colors.white),
              ),
              onDismissed: (_) {
                s.removeTicket(t);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text('Đã xóa vé'),
                      action: SnackBarAction(label: 'Hoàn tác', onPressed: () => s.restoreTicket(t)),
                    ),
                  );
              },
              child: _TicketTile(t: t, c: checks[t.id]!),
            ),
          ],
        ],
      ),
    );
  }
}

class _TicketTile extends StatelessWidget {
  const _TicketTile({required this.t, required this.c});
  final SavedTicket t;
  final TicketCheck c;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final g = Game.of(t.game);
    final r = c.result;
    final d = c.draw;

    final (String status, Color color) = switch (c.status) {
      TicketStatus.pending => ('Chờ kết quả', cs.onSurfaceVariant),
      TicketStatus.missing => ('Không tìm thấy kết quả kỳ này', AppColors.warning),
      TicketStatus.done when r!.won => (
        '🎉 ${r.name}${r.amount != null ? ' · ${fmtMoney(r.amount!)}' : ''} (trùng ${r.hits}${r.specialHit ? ' + ${g.specialLabel}' : ''})',
        AppColors.good,
      ),
      TicketStatus.done => (
        'Không trúng (trùng ${r!.hits} số${r.specialHit ? ' + ${g.specialLabel}' : ''})',
        cs.onSurfaceVariant,
      ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: g.color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text('${g.name} · Kỳ ${fmtDrawId(t.drawId)}', style: const TextStyle(fontWeight: FontWeight.w600)),
              const Spacer(),
              if (!t.seen && c.status == TicketStatus.done)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(10)),
                  child: const Text(
                    'MỚI',
                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                )
              else if (d != null)
                Text(fmtDate(d.date), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 8),
          // Đã có kết quả: số trùng tô đậm, số trượt hiển thị viền.
          BallRow(numbers: t.numbers, special: t.special, size: 34, highlight: d?.main.toSet()),
          if (d != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text('Kết quả: ', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                Expanded(
                  child: Text(
                    '${d.main.map(two).join(' ')}${d.special != null ? ' | ${g.specialLabel} ${two(d.special!)}' : ''}',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Text(status, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}
