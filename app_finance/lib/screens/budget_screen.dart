import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'planning_screens.dart';

class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Kế hoạch'),
          actions: [
            IconButton(
              tooltip: 'Sao chép kế hoạch từ tháng trước',
              icon: const Icon(Icons.content_copy_rounded),
              onPressed: () async {
                final r = await runAction(
                  context,
                  () => s.api.post(s.api.f('budgets/copy-previous'), {'year': s.year, 'month': s.monthNo}),
                );
                if (r != null && context.mounted) showOk(context, 'Đã sao chép ${r['copied']} dòng');
              },
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(138),
            child: Column(
              children: [
                const MonthSelector(),
                const _YearPlanBadge(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: const TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      tabs: [
                        _IconTab(Icons.north_east_rounded, 'Chi'),
                        _IconTab(Icons.south_west_rounded, 'Thu'),
                        _IconTab(Icons.credit_card_rounded, 'Thẻ'),
                        _IconTab(Icons.account_balance_rounded, 'Vay'),
                        _IconTab(Icons.diamond_rounded, 'Tích lũy'),
                        _IconTab(Icons.savings_rounded, 'Còn lại'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: const TabBarView(
          children: [
            _BudgetTab('expense'),
            _BudgetTab('income'),
            _ObligationTab('card'),
            _ObligationTab('loan'),
            _TargetTab('saving'),
            _RemainingTab(),
          ],
        ),
      ),
    );
  }
}

/// Badge kế hoạch cuối năm: Còn lại KH / Tổng tài sản KH (tháng 12 của năm đang chọn).
/// Tự tải lại khi kế hoạch thay đổi (revision) hoặc đổi năm.
class _YearPlanBadge extends StatefulWidget {
  const _YearPlanBadge();

  @override
  State<_YearPlanBadge> createState() => _YearPlanBadgeState();
}

class _YearPlanBadgeState extends State<_YearPlanBadge> {
  String? _key;
  Map? _data;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<AppState>();
    final key = '${s.revision}-${s.year}-${s.api.familyId}';
    if (key != _key) {
      _key = key;
      _load(s);
    }
  }

  Future<void> _load(AppState s) async {
    final year = s.year;
    setState(() => _loading = true);
    try {
      final d = await s.api.get(s.api.f('plan/year'), query: {'year': year});
      if (mounted && year == context.read<AppState>().year) setState(() => _data = d as Map);
    } catch (_) {
      // Badge chỉ để tham khảo; lỗi thì giữ số cũ.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final year = context.read<AppState>().year;
    final d = _data;
    Widget pill(IconData icon, String label, dynamic v, Color color) => Expanded(
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
        child: Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            const Spacer(),
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  v == null ? '…' : money(v, symbol: false),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          Tooltip(
            message: 'Kế hoạch cuối năm $year (tháng 12), tự cập nhật khi đổi kế hoạch',
            child: Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(20)),
              child: _loading && d == null
                  ? const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      'KH 12/$year',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                    ),
            ),
          ),
          const SizedBox(width: 6),
          pill(Icons.savings_rounded, 'Còn lại', d?['remaining_planned'], cs.primary),
          const SizedBox(width: 6),
          pill(Icons.account_balance_rounded, 'Tổng TS', d?['total_assets_planned'], AppColors.income),
        ],
      ),
    );
  }
}

class _IconTab extends StatelessWidget {
  const _IconTab(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Tab(
    height: 34,
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16), const SizedBox(width: 6), Text(text)]),
  );
}

class _BudgetTab extends StatelessWidget {
  const _BudgetTab(this.type);

  final String type;

  bool get _expense => type == 'expense';

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = _expense ? AppColors.expense : AppColors.income;
    return AsyncView(
      load: () async {
        final q = {'year': s.year, 'month': s.monthNo};
        return [
          await s.api.get(s.api.f('budgets'), query: {...q, 'type': type}),
          await s.api.get(s.api.f('recurring-expenses'), query: {...q, 'kind': type}),
        ];
      },
      builder: (context, data, reload) {
        final lines = List.from(data[0]);
        final planned = lines.fold<double>(0, (a, l) => a + toNum(l['planned_amount']));
        final actual = lines.fold<double>(0, (a, l) => a + toNum(l['actual_amount']));
        final extraPlanned = lines.fold<double>(0, (a, l) => a + toNum(l['extra_planned']));
        final extraActual = lines.fold<double>(0, (a, l) => a + toNum(l['extra_actual']));
        final label = _expense ? 'Chi' : 'Thu';
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            _summary(context, planned, actual, color),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.edit_calendar_rounded),
                      label: const Text('Lập kế hoạch'),
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => PlanScreen(type: type))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.repeat_rounded),
                      label: Text('$label cố định'),
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => RecurringScreen(kind: type))),
                    ),
                  ),
                ],
              ),
            ),
            // Phía trên: cố định hàng tháng. Phía dưới: phát sinh thêm theo danh mục.
            RecurringChecklist(data[1]),
            GroupHeader(
              '$label phát sinh thêm',
              trailing: Text(
                '${moneyShort(extraActual)} / ${moneyShort(extraPlanned)}',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: color),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: Column(
                  children: [
                    for (var i = 0; i < lines.length; i++) ...[
                      if (i > 0) const Divider(indent: 68),
                      _line(context, lines[i]),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Thẻ tổng: Kế hoạch – Thực tế – Còn lại/Vượt.
  Widget _summary(BuildContext context, double planned, double actual, Color color) {
    final diff = planned - actual;
    final over = _expense ? actual > planned && planned > 0 : false;
    final ratio = planned > 0 ? actual / planned : 0.0;
    final cs = Theme.of(context).colorScheme;
    Widget col(String label, String value, IconData icon, Color? c) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconText(icon, label, color: c ?? cs.onSurfaceVariant),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  col('Kế hoạch', money(planned, symbol: false), Icons.flag_rounded, null),
                  col('Thực tế', money(actual, symbol: false), Icons.check_circle_rounded, color),
                  col(
                    _expense ? (over ? 'Vượt' : 'Còn lại') : (actual >= planned ? 'Vượt kế hoạch' : 'Còn thiếu'),
                    money(diff.abs(), symbol: false),
                    _expense ? (over ? Icons.warning_amber_rounded : Icons.savings_rounded) : Icons.trending_up_rounded,
                    over ? AppColors.expense : AppColors.income,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: ratio.clamp(0, 1).toDouble(),
                      minHeight: 10,
                      color: over ? AppColors.expense : color,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    planned > 0 ? '${(ratio * 100).round()}%' : '—',
                    style: TextStyle(fontWeight: FontWeight.w800, color: over ? AppColors.expense : null),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Dòng phát sinh thêm theo danh mục (không gồm khoản cố định).
  Widget _line(BuildContext context, dynamic l) {
    final p = toNum(l['extra_planned']);
    final a = toNum(l['extra_actual'] ?? l['actual_amount']);
    final over = _expense && a > p && (p > 0 || a > 0);
    final name = l['category_name'] as String;
    final c = colorFor(name);
    final cs = Theme.of(context).colorScheme;
    final diff = p - a;
    final pending = toNum(l['pending_amount']);
    return InkWell(
      onTap: () => _edit(context, l),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(categoryIcon(name, type: type), color: c, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (p > 0 || a > 0)
                        Text(
                          over
                              ? 'Vượt ${moneyShort(-diff)}'
                              : (_expense ? (diff == 0 ? 'Đủ ✓' : 'Còn ${moneyShort(diff)}') : ''),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: over ? AppColors.expense : AppColors.income,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: p > 0 ? (a / p).clamp(0, 1).toDouble() : (a > 0 ? 1 : 0),
                    color: over ? AppColors.expense : c,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'Kế hoạch ',
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                              TextSpan(
                                text: money(p, symbol: false),
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Thực tế ',
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                            TextSpan(
                              text: money(a, symbol: false),
                              style: TextStyle(fontWeight: FontWeight.w800, color: over ? AppColors.expense : null),
                            ),
                          ],
                        ),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                  if (_expense && pending > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: IconText(
                        Icons.pending_actions_rounded,
                        'Đã nhập, chưa thanh toán ${money(pending)}',
                        size: 11,
                        color: AppColors.warning,
                      ),
                    ),
                  if (l['note'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: IconText(Icons.notes_rounded, l['note'], size: 11),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final amount = TextEditingController(text: moneyInput(l['extra_planned'] ?? l['planned_amount']));
    final note = TextEditingController(text: l['note'] ?? '');
    final key = GlobalKey<FormState>();
    final name = l['category_name'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: IconBubble(categoryIcon(name, type: type), color: colorFor(name), size: 48),
        title: Text(name),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyField(
                controller: amount,
                label: 'Kế hoạch phát sinh thêm',
                allowZero: true,
                icon: Icons.flag_rounded,
              ),
              TextFormField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
              ),
              const SizedBox(height: 8),
              KV(
                'Thực tế phát sinh thêm',
                money(l['extra_actual'] ?? l['actual_amount']),
                icon: Icons.check_circle_rounded,
                bold: true,
              ),
              if (toNum(l['recurring_amount']) > 0 || toNum(l['recurring_actual']) > 0)
                KV(
                  _expense ? 'Chi cố định (KH / TT)' : 'Thu cố định (KH / TT)',
                  '${moneyShort(l['recurring_amount'])} / ${moneyShort(l['recurring_actual'])}',
                  icon: Icons.repeat_rounded,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.put(s.api.f('budgets'), {
        'year': s.year,
        'month': s.monthNo,
        'items': [
          {
            'category_id': l['category_id'],
            'planned_amount': parseMoney(amount.text) ?? 0,
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        ],
      }),
    );
  }
}

/// Thẻ / Vay: kế hoạch tự tính.
///  - Thẻ: chi tiêu thực tế của kỳ sao kê đến hạn thanh toán trong tháng.
///  - Vay: gốc + lãi các kỳ đến hạn trong tháng theo lịch trả nợ.
/// Tích "Đã thanh toán" ghi thanh toán thật và trừ vào Còn lại.
class _ObligationTab extends StatelessWidget {
  const _ObligationTab(this.kind);

  final String kind; // card | loan

  bool get _card => kind == 'card';

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = _card ? const Color(0xFFF59E0B) : const Color(0xFFEF4444);
    return AsyncView(
      load: () => s.api.get(s.api.f(_card ? 'plan/cards' : 'plan/loans'), query: {'year': s.year, 'month': s.monthNo}),
      builder: (context, data, reload) {
        final cs = Theme.of(context).colorScheme;
        final items = List.from(data['items']);
        final extra = data['extra'];
        final extraItems = List.from(extra['items']);
        final planned = toNum(data['planned_total']);
        final actual = toNum(data['paid_total']) + toNum(extra['total']);
        final diff = actual - planned;
        Widget col(String k, String v, Color? c) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(k, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  v,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c),
                ),
              ),
            ],
          ),
        );
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      col('Kế hoạch', money(planned, symbol: false), null),
                      col('Thực tế', money(actual, symbol: false), color),
                      col(
                        'Chênh lệch',
                        '${diff > 0 ? '+' : ''}${money(diff, symbol: false)}',
                        diff == 0 ? null : (diff > 0 ? AppColors.expense : AppColors.income),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: InfoNote(
                _card
                    ? 'Kế hoạch = chi tiêu thực tế trên thẻ của kỳ sao kê đến hạn trả trong tháng (chi tháng này, trả tháng sau). '
                          'Chi bằng thẻ không trừ Còn lại lúc mua — chỉ trừ khi tích "Đã thanh toán" ở đây.'
                    : 'Kế hoạch = gốc + lãi các kỳ đến hạn trong tháng theo lịch trả nợ. Tích "Đã thanh toán" ghi trả kỳ vay và trừ Còn lại.',
              ),
            ),
            SectionCard(
              title: _card ? 'Thanh toán thẻ' : 'Trả vay',
              icon: _card ? Icons.credit_card_rounded : Icons.account_balance_rounded,
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
              trailing: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '${data['paid_count']}/${items.length}',
                  style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary),
                ),
              ),
              child: items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 8),
                      child: Text(
                        _card
                            ? 'Không có kỳ thẻ nào đến hạn thanh toán trong tháng.'
                            : 'Không có kỳ vay nào đến hạn trong tháng.',
                        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                      ),
                    )
                  : Column(children: [for (final i in items) _item(context, i, color)]),
            ),
            GroupHeader(
              _card ? 'Thanh toán thẻ thêm' : 'Trả vay thêm',
              trailing: Text(
                money(extra['total'], symbol: false),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: color),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: extraItems.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Không có khoản nào ngoài kế hoạch trong tháng.',
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                        ),
                      )
                    : Column(
                        children: [
                          for (final e in extraItems)
                            ListTile(
                              dense: true,
                              leading: IconBubble(kindIcon(kind), color: color, size: 34),
                              title: Text(e['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(dateVn(e['transaction_date'])),
                              trailing: Text(
                                money(e['amount'], symbol: false),
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _item(BuildContext context, dynamic i, Color color) {
    final cs = Theme.of(context).colorScheme;
    final paid = i['paid'] == true;
    final outside = i['paid_outside'] == true;
    final overdue = !paid && DateTime.parse(i['due_date']).isBefore(DateUtils.dateOnly(DateTime.now()));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: outside ? null : () => _toggle(context, i),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(value: paid, onChanged: outside ? null : (_) => _toggle(context, i)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _card ? i['name'] : '${i['name']} · kỳ ${i['period_no']}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: paid ? TextDecoration.lineThrough : null,
                        color: paid ? cs.onSurfaceVariant : null,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        IconText(
                          overdue ? Icons.error_rounded : Icons.event_rounded,
                          'Hạn ${dateVn(i['due_date'])}',
                          size: 11,
                          color: overdue ? AppColors.expense : null,
                        ),
                        if (_card)
                          IconText(
                            Icons.date_range_rounded,
                            'Chi ${dateVn(i['period_start']).substring(0, 5)}–${dateVn(i['statement_date']).substring(0, 5)}'
                            '${i['estimated'] == true ? ' (tạm tính)' : ''}',
                            size: 11,
                          ),
                        if (!_card)
                          IconText(
                            Icons.pie_chart_rounded,
                            'Gốc ${moneyShort(i['principal'])} · Lãi ${moneyShort(i['interest'])}'
                            '${toNum(i['fee']) > 0 ? ' · Phí ${moneyShort(i['fee'])}' : ''}',
                            size: 11,
                          ),
                        if (outside) const IconText(Icons.check_rounded, 'Đã trả ngoài kế hoạch', size: 11),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: Text(
                money(i['payment']?['amount'] ?? i['amount'], symbol: false),
                style: TextStyle(fontWeight: FontWeight.w800, color: paid ? AppColors.income : null),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _path(dynamic i, String action) => _card
      ? 'plan/cards/${i['credit_card_id']}/$action'
      : 'plan/loans/${i['liability_id']}/schedules/${i['schedule_id']}/$action';

  Future<void> _toggle(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    final period = {'year': s.year, 'month': s.monthNo};
    if (i['paid'] == true) {
      final ok = await confirm(
        context,
        'Bỏ đánh dấu đã thanh toán?',
        'Khoản ${_card ? 'thanh toán thẻ' : 'trả vay'} "${i['name']}" sẽ bị hủy, tài khoản và Còn lại được hoàn lại.',
        ok: 'Bỏ đánh dấu',
      );
      if (!ok || !context.mounted) return;
      await runAction(context, () => s.api.post(s.api.f(_path(i, 'unpay')), period));
      return;
    }
    List accounts = [];
    try {
      accounts = List.from(await s.api.get(s.api.f('accounts')));
    } catch (_) {}
    if (!context.mounted) return;
    int? accountId = accounts.isNotEmpty ? accounts.first['id'] : null;
    final amount = TextEditingController(text: moneyInput(i['amount']));
    var date = DateTime.parse(i['due_date']);
    final now = DateUtils.dateOnly(DateTime.now());
    if (date.isAfter(now)) date = now;
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          icon: Icon(kindIcon(kind)),
          title: Text('Đã thanh toán ${i['name']}?'),
          content: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_card)
                    KV(
                      'Gốc + lãi',
                      '${money(i['principal'])} + ${money(toNum(i['interest']) + toNum(i['fee']))}',
                      icon: Icons.pie_chart_rounded,
                    ),
                  MoneyField(controller: amount, label: 'Số tiền thanh toán', icon: Icons.payments_rounded),
                  DateField(label: 'Ngày thanh toán', value: date, onChanged: (d) => set(() => date = d)),
                  DropdownButtonFormField<int>(
                    initialValue: accountId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Trả từ tài khoản',
                      prefixIcon: Icon(Icons.account_balance_wallet_rounded),
                    ),
                    items: [for (final a in accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name']))],
                    onChanged: (v) => set(() => accountId = v),
                    validator: (v) => v == null ? 'Chọn tài khoản' : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
              child: const Text('Đã thanh toán'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f(_path(i, 'pay')), {
        ...period,
        'amount': parseMoney(amount.text),
        'transaction_date': dateIso(date),
        'financial_account_id': accountId,
      }),
      success: 'Đã thanh toán ${i['name']}',
    );
  }
}

/// Tích lũy: phía trên là khoản cố định hàng tháng (tích ✓ ghi giao dịch thật),
/// phía dưới là các khoản thực hiện thêm trong tháng.
class _TargetTab extends StatelessWidget {
  const _TargetTab(this.kind);

  final String kind; // card | loan | saving

  static const _colors = {'card': Color(0xFFF59E0B), 'loan': Color(0xFFEF4444), 'saving': Color(0xFF8B5CF6)};

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = _colors[kind]!;
    final label = recurringKindLabels[kind]!;
    final extraTitle = switch (kind) {
      'card' => 'Thanh toán thẻ thêm',
      'loan' => 'Trả vay thêm',
      _ => 'Gửi tích lũy thêm',
    };
    return AsyncView(
      load: () {
        final q = {'year': s.year, 'month': s.monthNo};
        return Future.wait([
          s.api.get(s.api.f('recurring-expenses'), query: {...q, 'kind': kind}),
          if (kind == 'saving') s.api.get(s.api.f('accumulation'), query: q),
        ]);
      },
      builder: (context, all, reload) {
        final data = all[0];
        final acc = kind == 'saving' ? all[1] : null;
        final extra = data['extra'] ?? {'items': [], 'total': 0};
        final planned = toNum(data['planned_total']);
        final actual = toNum(data['paid_total']) + toNum(extra['total']);
        final diff = actual - planned;
        final cs = Theme.of(context).colorScheme;
        Widget col(String k, String v, Color? c) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(k, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  v,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c),
                ),
              ),
            ],
          ),
        );
        final items = List.from(extra['items']);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            if (acc != null) _AccumulationCard(acc, color: color),
            if (acc != null)
              GroupHeader(
                'Gửi tích lũy trong tháng',
                trailing: Text(
                  '${money(actual, symbol: false)} / ${money(planned, symbol: false)}',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: color),
                ),
              ),
            if (acc == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            col('Kế hoạch', money(planned, symbol: false), null),
                            col('Thực tế', money(actual, symbol: false), color),
                            col(
                              'Chênh lệch',
                              '${diff > 0 ? '+' : ''}${money(diff, symbol: false)}',
                              diff == 0 ? null : (diff > 0 ? AppColors.income : AppColors.expense),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        LinearProgressIndicator(
                          value: planned > 0 ? (actual / planned).clamp(0, 1).toDouble() : 0,
                          minHeight: 10,
                          color: color,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.repeat_rounded),
                label: Text('Quản lý ${label.toLowerCase()} cố định'),
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => RecurringScreen(kind: kind))),
              ),
            ),
            RecurringChecklist(data),
            GroupHeader(
              extraTitle,
              trailing: Text(
                money(extra['total'], symbol: false),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: color),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Không có khoản nào ngoài kế hoạch cố định trong tháng.',
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                        ),
                      )
                    : Column(
                        children: [
                          for (final e in items)
                            ListTile(
                              dense: true,
                              leading: IconBubble(kindIcon(kind), color: color, size: 34),
                              title: Text(e['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(dateVn(e['transaction_date'])),
                              trailing: Text(
                                money(e['amount'], symbol: false),
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Tích lũy cuối tháng dạng bảng: Đầu tháng + Gửi thêm (± thay đổi giá trị) = Cuối tháng, theo Kế hoạch / Thực tế.
class _AccumulationCard extends StatelessWidget {
  const _AccumulationCard(this.a, {required this.color});

  final dynamic a;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final diff = toNum(a['difference']);
    final muted = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    TableRow row(String label, dynamic kh, dynamic tt, {bool bold = false, String? hint}) => TableRow(
      decoration: bold
          ? BoxDecoration(
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            )
          : null,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
              if (hint != null) Text(hint, style: const TextStyle(fontSize: 10)),
            ],
          ),
        ),
        for (final (v, c) in [(kh, null), (tt, color)])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              v == null ? '—' : money(v, symbol: false),
              textAlign: TextAlign.right,
              style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: bold ? c : null),
            ),
          ),
      ],
    );
    return SectionCard(
      title: 'Tích lũy cuối tháng',
      icon: Icons.diamond_rounded,
      trailing: IconButton(
        tooltip: 'Sửa kế hoạch / thực tế',
        icon: const Icon(Icons.edit_rounded, size: 20),
        onPressed: () => editAccumulation(context, a),
      ),
      child: Column(
        children: [
          Table(
            columnWidths: const {0: FlexColumnWidth(1.6), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1)},
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  const SizedBox(),
                  Text('Kế hoạch', textAlign: TextAlign.right, style: muted),
                  Text('Thực tế', textAlign: TextAlign.right, style: muted),
                ],
              ),
              row(
                'Đầu tháng',
                a['opening_planned'],
                a['opening_actual'],
                hint: switch (a['opening_source']) {
                  'planned_input' => 'KH: theo KH tháng trước đã sửa',
                  'actual' => 'KH: theo thực tế tháng trước',
                  _ => 'KH: theo KH tháng trước',
                },
              ),
              row('+ Gửi thêm', a['saving_planned'], a['contributed_actual'], hint: 'KH: gửi tích lũy cố định'),
              row('± Biến động giá trị', null, a['value_change_actual'], hint: 'Lãi/lỗ, định giá lại, bán…'),
              row(
                a['planned_input'] != null ? '= Cuối tháng (KH sửa tay)' : '= Cuối tháng',
                a['planned'],
                a['actual'],
                bold: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (a['planned_input'] != null)
                Expanded(child: IconText(Icons.calculate_rounded, 'Tự tính ${money(a['computed'])}', size: 11))
              else
                const Spacer(),
              Text('Chênh lệch ', style: muted),
              Text(
                '${diff > 0 ? '+' : ''}${money(diff, symbol: false)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: diff == 0 ? null : (diff > 0 ? AppColors.income : AppColors.expense),
                ),
              ),
            ],
          ),
          if (a['actual_input'] != null)
            Align(
              alignment: Alignment.centerLeft,
              child: IconText(
                Icons.edit_note_rounded,
                'Thực tế nhập tay (tài sản: ${money(a['assets_total'])})',
                size: 11,
              ),
            ),
        ],
      ),
    );
  }
}

/// Còn lại: kế hoạch tự tính (đầu tháng + Thu KH − Chi KH); thực tế người dùng nhập.
class _RemainingTab extends StatelessWidget {
  const _RemainingTab();

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      load: () async {
        final q = {'year': s.year, 'month': s.monthNo};
        return [await s.api.get(s.api.f('remaining'), query: q), await s.api.get(s.api.f('remaining/plan'), query: q)];
      },
      builder: (context, data, reload) {
        final items = List.from(data[0]);
        final plan = data[1];
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            SectionCard(
              title: plan['planned_input'] != null ? 'Kế hoạch (đã sửa tay)' : 'Kế hoạch (tự tính)',
              icon: Icons.flag_rounded,
              trailing: IconButton(
                tooltip: 'Sửa kế hoạch cuối tháng',
                icon: const Icon(Icons.edit_rounded, size: 20),
                onPressed: () => editRemainingPlan(context, plan),
              ),
              child: Column(
                children: [
                  KV(
                    switch (plan['opening_source']) {
                      'actual' => 'Đầu tháng (thực tế tháng trước)',
                      'planned_input' => 'Đầu tháng (KH tháng trước đã sửa)',
                      _ => 'Đầu tháng (KH tháng trước)',
                    },
                    money(plan['opening']),
                    icon: Icons.redo_rounded,
                  ),
                  KV('+ Thu kế hoạch', money(plan['income_planned']), color: AppColors.income),
                  KV('− Chi kế hoạch', money(plan['expense_planned']), color: AppColors.expense),
                  if (toNum(plan['expense_by_card']) > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: IconText(
                        Icons.credit_card_rounded,
                        'Không gồm ${money(plan['expense_by_card'])} chi bằng thẻ (trừ khi thanh toán thẻ)',
                        size: 11,
                      ),
                    ),
                  if (toNum(plan['card_planned']) > 0)
                    KV('− Thanh toán thẻ', money(plan['card_planned']), color: AppColors.expense),
                  if (toNum(plan['loan_planned']) > 0)
                    KV('− Trả vay', money(plan['loan_planned']), color: AppColors.expense),
                  if (toNum(plan['saving_planned']) > 0)
                    KV('− Gửi tích lũy', money(plan['saving_planned']), color: AppColors.expense),
                  const Divider(height: 16),
                  if (plan['planned_input'] != null) ...[
                    KV('Tự tính', money(plan['computed'])),
                    KV('Còn lại kế hoạch (sửa tay)', money(plan['planned']), bold: true),
                  ] else
                    KV('Còn lại kế hoạch', money(plan['planned']), bold: true),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: InfoNote(
                'Thực tế do bạn nhập, lũy kế từ tháng trước — tháng chưa nhập sẽ lấy Còn lại cuối tháng trước.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  for (final i in items) ...[_item(context, i), const SizedBox(height: 10)],
                ],
              ),
            ),
            AddButton(
              'Thêm mục',
              onPressed: () async {
                final ctrl = TextEditingController();
                final name = await showDialog<String>(
                  context: context,
                  builder: (c) => AlertDialog(
                    icon: const Icon(Icons.savings_rounded),
                    title: const Text('Mục mới'),
                    content: TextField(
                      controller: ctrl,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'Tên'),
                    ),
                    actions: [
                      FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Thêm')),
                    ],
                  ),
                );
                if (name == null || name.isEmpty || !context.mounted) return;
                await runAction(context, () => s.api.post(s.api.f('remaining-items'), {'name': name}));
              },
            ),
          ],
        );
      },
    );
  }

  Widget _item(BuildContext context, dynamic i) {
    final a = i['actual_amount'];
    final color = colorFor(i['name']);
    return Card(
      child: InkWell(
        onTap: () => _edit(context, i),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              IconBubble(Icons.savings_rounded, color: color, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    if (i['actual_carried'] == true)
                      const IconText(Icons.redo_rounded, 'Chuyển từ tháng trước', size: 11),
                    if (toNum(i['paid_deducted']) > 0)
                      IconText(
                        Icons.check_circle_rounded,
                        'Đã trừ ${moneyShort(i['paid_deducted'])} đã thanh toán',
                        size: 11,
                        color: AppColors.income,
                      ),
                    if (i['note'] != null) IconText(Icons.notes_rounded, i['note'], size: 12),
                  ],
                ),
              ),
              Text(
                a == null ? '—' : money(a),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: a == null ? null : color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    final actual = TextEditingController(text: moneyInput(i['actual_amount']));
    final note = TextEditingController(text: i['note'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: IconBubble(Icons.savings_rounded, color: colorFor(i['name']), size: 48),
        title: Text(i['name']),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyField(controller: actual, label: 'Thực tế', required: false, icon: Icons.check_circle_outline_rounded),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.put(s.api.f('remaining'), {
        'year': s.year,
        'month': s.monthNo,
        'items': [
          {
            'remaining_item_id': i['remaining_item_id'],
            ...changedMoney({'actual_amount': (i['actual_amount'], actual.text)}),
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        ],
      }),
    );
  }
}
