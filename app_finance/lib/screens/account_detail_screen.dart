import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/style_mark.dart';

const _flowLabels = {
  'income': 'Thu',
  'expense': 'Chi',
  'transfer_in': 'Chuyển đến',
  'transfer_out': 'Chuyển đi',
  'card_payment': 'Thanh toán thẻ',
  'loan_payment': 'Trả nợ vay',
  'loan_disbursement': 'Giải ngân khoản vay',
  'adjustment': 'Điều chỉnh',
};

Future<void> showAccountForm(BuildContext context, {dynamic existing}) async {
  final s = context.read<AppState>();
  final name = TextEditingController(text: existing?['name'] ?? '');
  final opening = TextEditingController(text: moneyInput(existing?['opening_balance']));
  var type = existing?['type'] ?? 'bank';
  var active = (existing?['status'] ?? 'active') == 'active';
  String? color = existing?['color'];
  String pattern = existing?['pattern'] ?? 'none';
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        title: Text(existing == null ? 'Tài khoản tiền mới' : 'Sửa tài khoản'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Tên tài khoản'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                  onChanged: (_) => set(() {}),
                ),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Loại'),
                  items: [
                    for (final e in accountTypeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => set(() => type = v!),
                ),
                MoneyField(
                  controller: opening,
                  label: 'Số dư đầu kỳ',
                  required: false,
                  helper: existing != null ? 'Chỉ sửa được khi tài khoản chưa có phát sinh' : null,
                ),
                if (existing != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Đang sử dụng'),
                    value: active,
                    onChanged: (v) => set(() => active = v),
                  ),
                MarkPicker(
                  color: color,
                  pattern: pattern,
                  icon: accountTypeIcons[type] ?? Icons.wallet,
                  autoColor: colorFor(name.text.trim()),
                  onChanged: (c2, p2) => set(() {
                    color = c2;
                    pattern = p2;
                  }),
                ),
              ],
            ),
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
    ),
  );
  if (ok != true || !context.mounted) return;
  final body = {
    'name': name.text.trim(),
    'type': type,
    'opening_balance': parseMoney(opening.text) ?? 0,
    'color': color,
    'pattern': pattern,
    if (existing != null) 'status': active ? 'active' : 'inactive',
  };
  await runAction(
    context,
    () => existing == null
        ? s.api.post(s.api.f('accounts'), body)
        : s.api.put(s.api.f('accounts/${existing['id']}'), body),
  );
}

class AccountDetailScreen extends StatelessWidget {
  const AccountDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Tài khoản tiền')),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () async => [
            await s.api.get(s.api.f('accounts/$id')),
            await s.api.get(s.api.f('accounts/$id/entries'), query: {'per_page': 200}),
          ],
          builder: (context, d, reload) {
            final a = d[0];
            final entries = List.from(d[1]['data']);
            return ListView(
              children: [
                SectionCard(
                  title: a['name'],
                  // Thành viên chỉ sửa ví do mình tạo.
                  trailing: a['can_edit'] == false
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.edit),
                          onPressed: () => showAccountForm(context, existing: a),
                        ),
                  child: Column(
                    children: [
                      KV('Loại', accountTypeLabels[a['type']] ?? ''),
                      KV('Số dư đầu kỳ', money(a['opening_balance'])),
                      KV('Số dư hiện tại', money(a['current_balance']), bold: true),
                      Text(
                        'Số dư = số dư đầu kỳ + các phát sinh trong sổ cái.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                SectionCard(
                  title: 'Lịch sử dòng tiền',
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                  child: Column(
                    children: [
                      if (entries.isEmpty) const EmptyState('Chưa có phát sinh.'),
                      for (final e in entries)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            e['description'] ?? _flowLabels[e['flow_type']] ?? '',
                            style: e['voided_at'] != null
                                ? const TextStyle(decoration: TextDecoration.lineThrough)
                                : null,
                          ),
                          subtitle: Text(
                            '${dateVn(e['entry_date'])} · ${_flowLabels[e['flow_type']] ?? e['flow_type']}'
                            '${e['voided_at'] != null ? ' · Đã hủy' : ''}',
                          ),
                          trailing: Text(
                            '${toNum(e['amount']) > 0 ? '+' : ''}${money(e['amount'])}',
                            style: TextStyle(
                              color: e['voided_at'] != null
                                  ? Theme.of(context).colorScheme.outline
                                  : moneyColor(context, toNum(e['amount'])),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
