import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/style_mark.dart';
import 'account_detail_screen.dart';
import 'asset_screens.dart';
import 'card_detail_screen.dart';
import 'card_form_screen.dart';
import 'loan_detail_screen.dart';
import 'loan_form_screen.dart';

/// Ví & Nợ. Màn hình lớn: cột 1 danh sách (4 tab), cột 2 chi tiết mục đang chọn — không phải bấm vào màn mới.
class WalletsScreen extends StatefulWidget {
  const WalletsScreen({super.key});

  @override
  State<WalletsScreen> createState() => _WalletsScreenState();
}

class _WalletsScreenState extends State<WalletsScreen> with SingleTickerProviderStateMixin {
  /// Nhóm chọn chi tiết theo thứ tự tab.
  static const _groups = ['account', 'card', 'loan', 'asset'];

  late final TabController _tab = TabController(length: _groups.length, vsync: this)
    ..addListener(() {
      if (!_tab.indexIsChanging) setState(() {});
    });

  /// Mục đang chọn của từng tab: key + màn chi tiết.
  Map<String, (String, WidgetBuilder)> _selected = {};

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  void _select(String group, String key, WidgetBuilder builder, {bool ifEmpty = false}) {
    if (!mounted || (ifEmpty && _selected[group] != null)) return;
    setState(() => _selected = {..._selected, group: (key, builder)});
  }

  void _clear(String group) => setState(() => _selected = {..._selected}..remove(group));

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    // Thành viên: sửa được ví/thẻ do mình tạo; Vay, Tài sản chỉ xem.
    return LayoutBuilder(
      builder: (context, c) {
        final split = SplitView.isSplit(c);
        final tabs = TabBarView(
          controller: _tab,
          children: [_AccountsTab(s), _CardsTab(s), _LoansTab(s), const AssetsTab()],
        );
        final list = Scaffold(
          appBar: AppBar(
            title: const Text('Ví & Nợ'),
            // Lọc theo người tạo: áp dụng cho cả 4 tab ví, thẻ, vay, tích lũy.
            actions: const [MemberFilterButton()],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(30),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: TabBar(
                    controller: _tab,
                    tabs: const [
                      Tab(icon: Icon(Icons.account_balance_wallet_rounded, size: 20), height: 36),
                      Tab(icon: Icon(Icons.credit_card_rounded, size: 20), height: 36),
                      Tab(icon: Icon(Icons.house_rounded, size: 20), height: 36),
                      Tab(icon: Icon(Icons.diamond_rounded, size: 20), height: 36),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: split ? tabs : ContentWidth(child: tabs),
        );
        final sel = _selected[_groups[_tab.index]];
        return DetailPane(
          split: split,
          selected: {for (final e in _selected.entries) e.key: e.value.$1},
          onSelect: _select,
          onClear: _clear,
          child: !split
              ? list
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 2, child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      flex: 3,
                      child: sel == null
                          ? const Scaffold(
                              body: EmptyState('Chọn một mục để xem chi tiết', icon: Icons.touch_app_rounded),
                            )
                          : KeyedSubtree(key: ValueKey(sel.$1), child: sel.$2(context)),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

/// Thẻ tổng màu nhấn ở đầu mỗi tab.
class _TotalHeader extends StatelessWidget {
  const _TotalHeader({required this.icon, required this.label, required this.value, required this.color, this.note});

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Card(
        color: color.withValues(alpha: .1),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              IconBubble(icon, color: color, size: 48, filled: true),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5),
                      ),
                    ),
                    if (note != null)
                      Text(
                        note!,
                        style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountsTab extends StatelessWidget {
  const _AccountsTab(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    return AsyncView(
      watchMonth: false,
      load: () async {
        // Tổng số dư = Còn lại thực tế (lũy kế) của tháng tài chính hiện tại, khớp với màn Kế hoạch → Còn lại.
        final p = s.currentPeriod;
        final r = await Future.wait([
          s.api.get(s.api.f('accounts'), query: {'include_inactive': 1}),
          if (!s.isMember) s.api.get(s.api.f('remaining/plan'), query: {'year': p.year, 'month': p.month}),
        ]);
        return {'accounts': r[0], 'remaining': r.length > 1 ? r[1] : null, 'period': p};
      },
      builder: (context, data, reload) {
        final scoped = context.select<AppState, int?>((s) => s.memberFilter) != null;
        final list = List.from(data['accounts']).where(s.matchesMember).toList();
        final DateTime p = data['period'];
        final remaining = toNum(data['remaining']?['actual']?['actual']);
        if (list.isNotEmpty) {
          DetailPane.selectDefault(
            context,
            'account',
            '${list.first['id']}',
            (_) => AccountDetailScreen(id: list.first['id']),
          );
        }
        // Cùng tập ví với Còn lại thực tế: mọi tài khoản chưa xóa, kể cả ngừng dùng.
        final ledger = list.fold<double>(0, (t, a) => t + toNum(a['current_balance']));
        return ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            if (scoped)
              _TotalHeader(
                icon: Icons.account_balance_wallet_rounded,
                label: 'Tổng số dư tài khoản',
                value: money(ledger),
                color: Theme.of(context).colorScheme.primary,
              )
            else if (!s.isMember)
              _TotalHeader(
                icon: Icons.account_balance_wallet_rounded,
                label: 'Tổng số dư · Còn lại tháng ${p.month}/${p.year}',
                value: money(remaining),
                color: Theme.of(context).colorScheme.primary,
                note: (ledger - remaining).abs() >= 1 ? 'Tổng số dư các tài khoản: ${money(ledger)}' : null,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(indent: 68),
                      _accountTile(context, list[i]),
                    ],
                  ],
                ),
              ),
            ),
            AddButton('Tài khoản', onPressed: () => showAccountForm(context)),
          ],
        );
      },
    );
  }

  Widget _accountTile(BuildContext context, dynamic a) {
    final inactive = a['status'] != 'active';
    return ListTile(
      selected: DetailPane.isSelected(context, 'account', '${a['id']}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: WithAssignee(
        a['user_id'],
        child: markBubbleFor(
          a,
          accountTypeIcons[a['type']] ?? Icons.wallet,
          fallbackKey: a['name'],
          size: 42,
          override: inactive ? Theme.of(context).colorScheme.outline : null,
        ),
      ),
      title: Text(a['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: inactive
          ? const IconText(Icons.pause_circle_rounded, 'Ngừng dùng')
          : (a['can_edit'] == false ? const IconText(Icons.lock_outline_rounded, 'Chỉ xem') : null),
      trailing: Text(
        money(a['current_balance']),
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: toNum(a['current_balance']) < 0 ? AppColors.expense : null,
        ),
      ),
      onTap: () => DetailPane.open(context, 'account', '${a['id']}', (_) => AccountDetailScreen(id: a['id'])),
    );
  }
}

class _CardsTab extends StatelessWidget {
  const _CardsTab(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('credit-cards'), query: {'include_inactive': 1}),
      builder: (context, data, reload) {
        final scoped = context.select<AppState, int?>((s) => s.memberFilter) != null;
        final list = List.from(data).where(s.matchesMember).toList();
        final debt = list.fold<double>(0, (t, c) => t + toNum(c['current_debt']));
        if (list.isNotEmpty) {
          DetailPane.selectDefault(
            context,
            'card',
            '${list.first['id']}',
            (_) => CardDetailScreen(id: list.first['id']),
          );
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            if (list.isNotEmpty && (!s.isMember || scoped))
              _TotalHeader(
                icon: Icons.credit_score_rounded,
                label: 'Tổng dư nợ thẻ',
                value: money(debt),
                color: AppColors.expense,
              ),
            for (final c in list) CreditCardVisual(c),
            if (list.isEmpty) const EmptyState('Chưa có thẻ', icon: Icons.credit_card_off_rounded),
            AddButton(
              'Thẻ tín dụng',
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CardFormScreen())),
            ),
          ],
        );
      },
    );
  }
}

/// Thẻ tín dụng hiển thị như thẻ thật.
class CreditCardVisual extends StatelessWidget {
  const CreditCardVisual(this.c, {super.key});

  final dynamic c;

  static const _gradients = {
    'visa': [Color(0xFF1E3A8A), Color(0xFF3B82F6)],
    'mastercard': [Color(0xFF7C2D12), Color(0xFFF97316)],
    'jcb': [Color(0xFF065F46), Color(0xFF10B981)],
    'amex': [Color(0xFF374151), Color(0xFF9CA3AF)],
    'napas': [Color(0xFF831843), Color(0xFFEC4899)],
  };

  static const _defaultGradient = [Color(0xFF4C1D95), Color(0xFF8B5CF6)];

  /// Màu mặc định theo mạng lưới thẻ (khi chưa chọn màu riêng).
  static Color baseColor(dynamic c) => (_gradients[c['network']] ?? _defaultGradient)[1];

  @override
  Widget build(BuildContext context) {
    final inactive = c['status'] != 'active';
    final custom = hexColor(c['color']);
    final colors = inactive
        ? [Colors.grey.shade700, Colors.grey.shade500]
        : custom != null
        ? [Color.lerp(custom, Colors.black, .35)!, Color.lerp(custom, Colors.white, .12)!]
        : (_gradients[c['network']] ?? _defaultGradient);
    final limit = toNum(c['credit_limit']);
    final debt = toNum(c['current_debt']);
    final latest = c['latest_statement'];
    final due = latest != null && toNum(latest['remaining_amount']) > 0;
    const w70 = Color(0xB3FFFFFF);
    final selected = DetailPane.isSelected(context, 'card', '${c['id']}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Material(
        borderRadius: BorderRadius.circular(22),
        // Màn hình lớn: thẻ đang mở chi tiết ở cột 2.
        shape: selected
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 3),
              )
            : null,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: InkWell(
            onTap: () => DetailPane.open(context, 'card', '${c['id']}', (_) => CardDetailScreen(id: c['id'])),
            child: CustomPaint(
              painter: PatternPainter(c['pattern'], Colors.white.withValues(alpha: .12), unit: 16),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c['bank_name'],
                            style: const TextStyle(color: w70, fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                        // Thành viên sở hữu thẻ (người tạo).
                        if (c['user_id'] != null)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: AssigneeAvatar(c['user_id'], size: 22, border: true),
                          ),
                        Text(
                          (c['network'] ?? '').toString().toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      c['card_name'],
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              money(debt),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.5,
                              ),
                            ),
                          ),
                        ),
                        if (c['last_four_digits'] != null)
                          Text(
                            '•••• ${c['last_four_digits']}',
                            style: const TextStyle(color: w70, fontWeight: FontWeight.w700, letterSpacing: 1.5),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: limit > 0 ? (debt / limit).clamp(0, 1).toDouble() : 0,
                        color: Colors.white,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        IconText(Icons.speed_rounded, moneyShort(c['available_limit']), color: Colors.white, size: 12),
                        const Spacer(),
                        if (due)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                            child: IconText(
                              Icons.schedule_rounded,
                              '${moneyShort(latest['remaining_amount'])} · ${dateVn(latest['due_date']).substring(0, 5)}',
                              color: AppColors.expense,
                              size: 11,
                            ),
                          )
                        else
                          IconText(
                            Icons.event_repeat_rounded,
                            [
                              'Chốt ${dateVn(c['next_statement_date']).substring(0, 5)}',
                              if (c['next_payment_date'] != null)
                                'Trả ${dateVn(c['next_payment_date']).substring(0, 5)}',
                            ].join(' · '),
                            color: w70,
                            size: 12,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoansTab extends StatelessWidget {
  const _LoansTab(this.s);

  final AppState s;

  @override
  Widget build(BuildContext context) {
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('loans')),
      builder: (context, data, reload) {
        context.select<AppState, int?>((s) => s.memberFilter);
        final list = List.from(data).where((l) => s.matchesMember(l, field: 'assignee_id')).toList();
        final total = list.fold<double>(0, (t, l) => t + toNum(l['outstanding_principal']));
        if (list.isNotEmpty) {
          DetailPane.selectDefault(
            context,
            'loan',
            '${list.first['id']}',
            (_) => LoanDetailScreen(id: list.first['id']),
          );
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            if (list.isNotEmpty)
              _TotalHeader(
                icon: Icons.house_rounded,
                label: 'Tổng dư nợ vay',
                value: money(total),
                color: const Color(0xFF7C3AED),
              ),
            for (final l in list) _loanCard(context, l),
            if (list.isEmpty) const EmptyState('Chưa có khoản vay', icon: Icons.house_outlined),
            if (!s.isMember)
              AddButton(
                'Khoản vay',
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoanFormScreen())),
              ),
          ],
        );
      },
    );
  }

  Widget _loanCard(BuildContext context, dynamic l) {
    final original = toNum(l['tracking_principal'] ?? l['original_principal']);
    final out = toNum(l['outstanding_principal']);
    final paid = original > 0 ? 1 - out / original : 0.0;
    final active = l['status'] == 'active';
    final color = active ? const Color(0xFF7C3AED) : Theme.of(context).colorScheme.outline;
    final next = l['next_due'];
    final selected = DetailPane.isSelected(context, 'loan', '${l['id']}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Card(
        shape: selected
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2),
              )
            : null,
        child: InkWell(
          onTap: () => DetailPane.open(context, 'loan', '${l['id']}', (_) => LoanDetailScreen(id: l['id'])),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    WithAssignee(
                      l['assignee_id'],
                      child: IconBubble(
                        active ? loanIcon(l['name']) : Icons.check_circle_rounded,
                        color: color,
                        size: 42,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l['name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          IconText(Icons.account_balance_rounded, l['lender']),
                        ],
                      ),
                    ),
                    Chip(
                      label: Text('${toNum(l['current_rate'] ?? l['annual_interest_rate'])}%'.replaceAll('.', ',')),
                      avatar: const Icon(Icons.percent_rounded, size: 14),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(money(out), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -.4)),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: paid.clamp(0, 1).toDouble(), color: color),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconText(Icons.done_all_rounded, '${(paid * 100).toStringAsFixed(0)}%'),
                    const SizedBox(width: 12),
                    if (l['projected_end_date'] != null)
                      IconText(Icons.flag_rounded, 'Đáo hạn ${dateVn(l['projected_end_date'])}'),
                    const Spacer(),
                    if (next != null)
                      IconText(
                        Icons.schedule_rounded,
                        '${moneyShort(next['remaining_due'])} · ${dateVn(next['due_date']).substring(0, 5)}',
                        color: AppColors.warning,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
