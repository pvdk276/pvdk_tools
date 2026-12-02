import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ngân sách'),
          actions: [
            IconButton(
              tooltip: 'Sao chép dự kiến từ tháng trước',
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

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = type == 'expense' ? AppColors.expense : AppColors.income;
    return AsyncView(
      load: () => s.api.get(s.api.f('budgets'), query: {'type': type, 'year': s.year, 'month': s.monthNo}),
      builder: (context, data, reload) {
        final lines = List.from(data);
        final planned = lines.fold<double>(0, (a, l) => a + toNum(l['planned_amount']));
        final actual = lines.fold<double>(0, (a, l) => a + toNum(l['actual_amount']));
        final ratio = planned > 0 ? actual / planned : 0.0;
        final over = type == 'expense' && planned > 0 && actual > planned;
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 92,
                        height: 92,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CircularProgressIndicator(
                              value: ratio.clamp(0, 1).toDouble(),
                              strokeWidth: 10,
                              strokeCap: StrokeCap.round,
                              color: over ? AppColors.expense : color,
                              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                            ),
                            Center(
                              child: Text(
                                planned > 0 ? '${(ratio * 100).round()}%' : '—',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: over ? AppColors.expense : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                money(actual),
                                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
                              ),
                            ),
                            const SizedBox(height: 6),
                            IconText(Icons.flag_rounded, money(planned), size: 13),
                            const SizedBox(height: 4),
                            IconText(
                              actual - planned > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                              money(actual - planned),
                              size: 13,
                              color: over ? AppColors.expense : null,
                            ),
                          ],
                        ),
                      ),
                      const HintButton(
                        'Ngân sách',
                        'Dự kiến do bạn nhập. Thực tế tổng hợp từ giao dịch đã xác nhận. Chạm vào từng dòng để nhập dự kiến.',
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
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

  Widget _line(BuildContext context, dynamic l) {
    final p = toNum(l['planned_amount']);
    final a = toNum(l['actual_amount']);
    final over = type == 'expense' && p > 0 && a > p;
    final name = l['category_name'] as String;
    final c = colorFor(name);
    return InkWell(
      onTap: () => _edit(context, l),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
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
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (over) const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.expense),
                      const SizedBox(width: 4),
                      Text(
                        money(a, symbol: false),
                        style: TextStyle(fontWeight: FontWeight.w800, color: over ? AppColors.expense : null),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: p > 0 ? (a / p).clamp(0, 1).toDouble() : 0,
                    color: over ? AppColors.expense : c,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      IconText(Icons.flag_rounded, p > 0 ? moneyShort(p) : '—', size: 11),
                      if (l['note'] != null) ...[
                        const SizedBox(width: 8),
                        Expanded(child: IconText(Icons.notes_rounded, l['note'], size: 11)),
                      ],
                    ],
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
    final amount = TextEditingController(text: moneyInput(l['planned_amount']));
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
              MoneyField(controller: amount, label: 'Dự kiến', allowZero: true, icon: Icons.flag_rounded),
              TextFormField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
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
              child: InfoNote('Do bạn tự nhập — không tự tính bằng Thu − Chi.'),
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
            MoneyField(controller: planned, label: 'Dự kiến', required: false, icon: Icons.flag_rounded),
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
            'planned_amount': parseMoney(planned.text),
            'actual_amount': parseMoney(actual.text),
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        ],
      }),
    );
  }
}
