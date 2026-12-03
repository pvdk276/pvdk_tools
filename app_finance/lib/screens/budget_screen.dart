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
      length: 3,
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
            preferredSize: const Size.fromHeight(104),
            child: Column(
              children: [
                const MonthSelector(),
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
                      tabs: [
                        _IconTab(Icons.north_east_rounded, 'Chi'),
                        _IconTab(Icons.south_west_rounded, 'Thu'),
                        _IconTab(Icons.savings_rounded, 'Còn lại'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: const TabBarView(children: [_BudgetTab('expense'), _BudgetTab('income'), _RemainingTab()]),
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
          if (_expense) await s.api.get(s.api.f('recurring-expenses'), query: q),
        ];
      },
      builder: (context, data, reload) {
        final lines = List.from(data[0]);
        final planned = lines.fold<double>(0, (a, l) => a + toNum(l['planned_amount']));
        final actual = lines.fold<double>(0, (a, l) => a + toNum(l['actual_amount']));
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
                  if (_expense) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.repeat_rounded),
                        label: const Text('Chi cố định'),
                        onPressed: () =>
                            Navigator.push(context, MaterialPageRoute(builder: (_) => const RecurringScreen())),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_expense) RecurringChecklist(data[1]),
            GroupHeader(_expense ? 'Theo danh mục' : 'Theo nguồn thu'),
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

  Widget _line(BuildContext context, dynamic l) {
    final p = toNum(l['planned_amount']);
    final a = toNum(l['actual_amount']);
    final rec = toNum(l['recurring_amount']);
    final over = _expense && a > p && (p > 0 || a > 0);
    final name = l['category_name'] as String;
    final c = colorFor(name);
    final cs = Theme.of(context).colorScheme;
    final diff = p - a;
    final paid = l['paid'] == true;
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
                      if (paid)
                        IconText(
                          Icons.check_circle_rounded,
                          'Đã thanh toán ${moneyShort(l['paid_amount'])}',
                          color: AppColors.income,
                        )
                      else if (p > 0 || a > 0)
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
                  if (_expense && !paid && toNum(l['outstanding']) > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: IconText(
                        Icons.pending_actions_rounded,
                        'Còn phải trả ${money(l['outstanding'])}',
                        size: 11,
                      ),
                    ),
                  if (rec > 0 || l['note'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 10,
                        children: [
                          if (rec > 0) IconText(Icons.repeat_rounded, '${moneyShort(rec)} cố định', size: 11),
                          if (l['note'] != null) IconText(Icons.notes_rounded, l['note'], size: 11),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_expense) PlanPaidCheckbox(l),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final rec = toNum(l['recurring_amount']);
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
              if (rec > 0) KV('Chi cố định', money(rec), icon: Icons.repeat_rounded),
              MoneyField(
                controller: amount,
                label: rec > 0 ? 'Kế hoạch thêm' : 'Kế hoạch',
                allowZero: true,
                icon: Icons.flag_rounded,
              ),
              TextFormField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
              ),
              const SizedBox(height: 8),
              KV('Thực tế', money(l['actual_amount']), icon: Icons.check_circle_rounded, bold: true),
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

/// Còn lại: người dùng tự nhập dự kiến/thực tế, không tự tính Thu - Chi.
class _RemainingTab extends StatelessWidget {
  const _RemainingTab();

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      load: () => s.api.get(s.api.f('remaining'), query: {'year': s.year, 'month': s.monthNo}),
      builder: (context, data, reload) {
        final items = List.from(data);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: InfoNote(
                'Do bạn tự nhập, lũy kế từ tháng trước — tháng chưa nhập sẽ lấy Còn lại cuối tháng trước.',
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
    final p = i['planned_amount'];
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
                    IconText(Icons.flag_rounded, p == null ? '—' : money(p), size: 12),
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
    final planned = TextEditingController(text: moneyInput(i['planned_amount']));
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
            MoneyField(controller: planned, label: 'Kế hoạch', required: false, icon: Icons.flag_rounded),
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
            ...changedMoney({
              'planned_amount': (i['planned_amount'], planned.text),
              'actual_amount': (i['actual_amount'], actual.text),
            }),
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        ],
      }),
    );
  }
}

/// Checkbox "Đã thanh toán" của dòng kế hoạch chi (mục 18.1).
class PlanPaidCheckbox extends StatelessWidget {
  const PlanPaidCheckbox(this.line, {super.key});

  final dynamic line;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Đã thanh toán',
    child: Checkbox(value: line['paid'] == true, onChanged: (_) => togglePlanPaid(context, line)),
  );
}

/// Tích: hỏi xác nhận trừ trực tiếp vào Còn lại thực tế (Đồng ý → trừ, còn phải trả = 0; Hủy → không đổi).
/// Bỏ tích: cộng trả lại số đã trừ.
Future<void> togglePlanPaid(BuildContext context, dynamic l) async {
  final s = context.read<AppState>();
  final q = {'year': s.year, 'month': s.monthNo, 'category_id': l['category_id']};
  final name = l['category_name'] as String;
  if (l['paid'] == true) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu đã thanh toán?',
      'Cộng trả lại ${money(l['paid_amount'])} vào Còn lại thực tế.',
      ok: 'Bỏ đánh dấu',
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('budgets/unpay'), q));
    return;
  }
  final p = toNum(l['planned_amount']);
  final amount = TextEditingController(text: moneyInput(p > 0 ? p : toNum(l['actual_amount'])));
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: IconBubble(categoryIcon(name), color: colorFor(name), size: 48),
      title: Text('Đã thanh toán: $name'),
      content: Form(
        key: key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Trừ số tiền này trực tiếp vào số tiền còn lại thực tế?'),
            const SizedBox(height: 8),
            MoneyField(controller: amount, label: 'Số tiền', allowZero: true, icon: Icons.payments_rounded),
            const SizedBox(height: 8),
            const InfoNote('Còn phải trả của khoản này chuyển về 0. Số dư tài khoản không thay đổi.'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
        FilledButton(
          onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
          child: const Text('Đồng ý'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await runAction(
    context,
    () => s.api.post(s.api.f('budgets/pay'), {...q, 'amount': parseMoney(amount.text) ?? 0}),
    success: 'Đã trừ vào Còn lại thực tế',
  );
}
