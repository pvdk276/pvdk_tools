import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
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
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'copy') {
                  final r = await runAction(
                    context,
                    () => s.api.post(s.api.f('budgets/copy-previous'), {'year': s.year, 'month': s.monthNo}),
                  );
                  if (r != null && context.mounted) showOk(context, 'Đã sao chép ${r['copied']} dòng dự kiến');
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'copy', child: Text('Sao chép dự kiến từ tháng trước'))],
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(92),
            child: Column(
              children: [
                MonthSelector(),
                TabBar(
                  tabs: [
                    Tab(text: 'Chi'),
                    Tab(text: 'Thu'),
                    Tab(text: 'Còn lại'),
                  ],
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

class _BudgetTab extends StatelessWidget {
  const _BudgetTab(this.type);

  final String type;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      load: () => s.api.get(s.api.f('budgets'), query: {'type': type, 'year': s.year, 'month': s.monthNo}),
      builder: (context, data, reload) {
        final lines = List.from(data);
        final planned = lines.fold<double>(0, (a, l) => a + toNum(l['planned_amount']));
        final actual = lines.fold<double>(0, (a, l) => a + toNum(l['actual_amount']));
        return ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            SectionCard(
              child: Column(
                children: [
                  KV('Tổng dự kiến', money(planned)),
                  KV('Tổng thực tế', money(actual), bold: true),
                  KV(
                    'Chênh lệch',
                    money(actual - planned),
                    color: type == 'expense' && actual > planned ? Theme.of(context).colorScheme.error : null,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Thực tế tổng hợp từ giao dịch đã xác nhận. Chạm vào dòng để nhập dự kiến.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            for (final l in lines) _line(context, l),
          ],
        );
      },
    );
  }

  Widget _line(BuildContext context, dynamic l) {
    final p = toNum(l['planned_amount']);
    final a = toNum(l['actual_amount']);
    final over = type == 'expense' && p > 0 && a > p;
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(l['category_name']),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          if (p > 0)
            LinearProgressIndicator(
              value: (a / p).clamp(0, 1).toDouble(),
              color: over ? cs.error : (type == 'income' ? const Color(0xFF2E7D32) : cs.primary),
              minHeight: 5,
              borderRadius: BorderRadius.circular(3),
            ),
          const SizedBox(height: 4),
          Text('Dự kiến ${money(p)}${l['note'] != null ? ' · ${l['note']}' : ''}'),
        ],
      ),
      trailing: Text(
        money(a),
        style: TextStyle(fontWeight: FontWeight.w600, color: over ? cs.error : null),
      ),
      onTap: () => _edit(context, l),
    );
  }

  Future<void> _edit(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final amount = TextEditingController(text: moneyInput(l['planned_amount']));
    final note = TextEditingController(text: l['note'] ?? '');
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Dự kiến: ${l['category_name']}'),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyField(controller: amount, label: 'Số tiền dự kiến', allowZero: true),
              TextFormField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Ghi chú'),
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
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: InfoNote(
                'Các mục "Còn lại" do bạn tự nhập, hệ thống không tự tính bằng Thu − Chi. '
                'Số tham khảo Thu − Chi xem ở Tổng quan.',
              ),
            ),
            for (final i in items)
              ListTile(
                title: Text(i['name']),
                subtitle: Text(
                  'Dự kiến: ${i['planned_amount'] == null ? '—' : money(i['planned_amount'])}'
                  '${i['note'] != null ? ' · ${i['note']}' : ''}',
                ),
                trailing: Text(
                  i['actual_amount'] == null ? '—' : money(i['actual_amount']),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () => _edit(context, i),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Thêm mục còn lại'),
                onPressed: () async {
                  final ctrl = TextEditingController();
                  final name = await showDialog<String>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Mục mới'),
                      content: TextField(
                        controller: ctrl,
                        autofocus: true,
                        decoration: const InputDecoration(labelText: 'Tên mục'),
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
            ),
          ],
        );
      },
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
        title: Text(i['name']),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyField(controller: planned, label: 'Dự kiến', required: false),
            MoneyField(controller: actual, label: 'Thực tế', required: false),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Ghi chú'),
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
